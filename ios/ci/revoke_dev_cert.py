"""Revokes the Apple Development certificate that Xcode made on this Mac during the run.

Xcode's cloud signing makes a new development certificate on every fresh Mac (GitHub's Macs
are new each run), and Apple caps how many a team may have: once full, archiving fails with
"Your account has reached the maximum number of certificates" (seen 2026-12-19, run 21).
TestFlight builds are signed with the cloud-managed distribution certificate, which this
leaves alone. Run by ios.yml after the upload:

    python3 ci/revoke_dev_cert.py <AuthKey.p8>    (ASC_KEY_ID and ASC_ISSUER_ID in the environment)

Prints only certificate names and serial numbers, never the key or the token.
"""

from __future__ import annotations

import base64
import json
import os
import re
import subprocess
import sys
import time

API = "https://api.appstoreconnect.apple.com/v1"


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(sig: bytes) -> bytes:
    """openssl's ECDSA signature (DER: SEQUENCE {r INTEGER, s INTEGER}) as JWT wants it: r || s."""
    def integer(i: int) -> tuple[int, int]:
        if sig[i] != 0x02:
            raise ValueError("not an ECDSA signature")
        n = sig[i + 1]
        return int.from_bytes(sig[i + 2:i + 2 + n], "big"), i + 2 + n
    if sig[0] != 0x30:
        raise ValueError("not an ECDSA signature")
    start = 2 if sig[1] < 0x80 else 2 + (sig[1] & 0x7F)
    r, i = integer(start)
    s, _ = integer(i)
    return r.to_bytes(32, "big") + s.to_bytes(32, "big")


def token(key_path: str, key_id: str, issuer: str, now: int | None = None) -> str:
    """An App Store Connect API token (ES256 JWT, 10 minutes)."""
    now = int(time.time()) if now is None else now
    header = b64(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    claims = b64(json.dumps({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}).encode())
    signed = f"{header}.{claims}".encode()
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_path],
                         input=signed, capture_output=True, check=True).stdout
    return f"{header}.{claims}.{b64(der_to_raw(der))}"


def serial(value: str) -> str:
    return value.upper().replace(":", "").lstrip("0")


def local_serials() -> set[str]:
    """Serial numbers of the Apple Development certificates in this Mac's keychains."""
    found = subprocess.run(["security", "find-certificate", "-a", "-c", "Apple Development", "-p"],
                           capture_output=True, text=True).stdout
    serials = set()
    for pem in re.findall(r"-----BEGIN CERTIFICATE-----.+?-----END CERTIFICATE-----", found, re.S):
        out = subprocess.run(["openssl", "x509", "-noout", "-serial"], input=pem, capture_output=True, text=True).stdout
        if m := re.search(r"serial=([0-9A-Fa-f:]+)", out):
            serials.add(serial(m.group(1)))
    return serials


def call(method: str, path: str, auth: str) -> dict | None:
    # curl rather than urllib: it uses the Mac's own trusted certificates. --globoff: the API's
    # filter[...] parameters aren't curl ranges (without it: "bad range in URL", run 22).
    out = subprocess.run(["curl", "-sS", "--globoff", "--fail-with-body", "-X", method, "-H", f"Authorization: Bearer {auth}",
                          API + path], capture_output=True, text=True)
    if out.returncode:
        raise RuntimeError(f"{method} {path}: {out.stdout.strip() or out.stderr.strip()}")
    return json.loads(out.stdout) if out.stdout.strip() else None


def main(key_path: str) -> int:
    mine = local_serials()
    if not mine:
        print("No Apple Development certificate on this Mac: nothing to revoke.")
        return 0
    auth = token(key_path, os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"])
    listed = call("GET", "/certificates?filter[certificateType]=DEVELOPMENT,IOS_DEVELOPMENT&limit=200"
                         "&fields[certificates]=name,serialNumber,certificateType", auth)
    revoked = 0
    for cert in listed.get("data", []):
        attrs = cert.get("attributes", {})
        if serial(attrs.get("serialNumber", "")) in mine:
            call("DELETE", f"/certificates/{cert['id']}", auth)
            print(f"Revoked this run's development certificate: {attrs.get('name')} ({attrs.get('serialNumber')})")
            revoked += 1
    if not revoked:
        print(f"This Mac's development certificate isn't in the account's list ({len(listed.get('data', []))} listed).")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1]))
