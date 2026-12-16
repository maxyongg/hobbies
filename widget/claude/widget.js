// Cinema: the newest films listed at Filmhouse, Shaw and the Asian Film Archive (Singapore).
// Data: github.com/maxyongg/hobbies, published by its GitHub Action about twice a day as data/live.json on the
// cinema site (films listed now and new ones from the last 30 days, with their ratings). Replaces the old Scriptable widget.
// Look: a printed programme on cobalt. Each film leads with its cinema tag; the tags of the newest day's films are yellow.
// Taps: a film opens its page at the cinema; the rest of the widget opens the cinema site (not the Claude app).
const SITE = "https://maxyongg.github.io/hobbies/";
const DATA = SITE + "data/live.json";
const CINEMAS = { filmhouse: "Filmhouse", shaw: "Shaw", afa: "AFA" };   // the cinemas that send alerts
const SHORT = { filmhouse: "FH", shaw: "Shaw", afa: "AFA" };
const STATUS = { now: "Showing", sale: "On sale", soon: "Soon" };
const WINDOW = 14, LEAST = 6, KEEP = 30;   // the films of the last 2 weeks: at least the 6 newest, at most 30

// from start.js, as they are
const FULL = { maxWidth: "infinity", maxHeight: "infinity" };
const system = ({ ground = { light: "#FFFFFF", dark: "#1F1F1F" }, well = { light: "#F4F4F4", dark: "#2C2C2C" }, ink = { light: "#1A1A1A", dark: "#EFEFEF" }, gray = { light: "#1A1A1AB3", dark: "#EFEFEFB3" }, accent = ink, muted = { light: "#1A1A1A9E", dark: "#EFEFEF8C" } } = {}) => {
  const t = (s, font, weight, o = {}) => Text(String(s), { font, weight, color: ink, lineLimit: 1, ...o }), pill = (label, color, { icon, font = 15, ...o }) => HStack({ spacing: 6, clip: "capsule", ...o }, icon ? Icon(icon, { font: 17, weight: "semibold", color }) : null, t(label, font, "semibold", { color, padding: { trailing: icon ? 4 : 0 } }));
  return { ground, well, ink, gray, accent, muted, t, second: (s, font = 15, o = {}) => t(s, font, "regular", { color: gray, ...o }),
    main: (label, action, args, o = {}) => Button({ action, args }, pill(label, ground, { height: 40, padding: { horizontal: 16 }, background: ink, ...o })),
    quiet: (label, action, args, o = {}) => Button({ action, args }, pill(label, ink, { height: 32, padding: { horizontal: 12 }, border: { color: { color: ink, opacity: 0.2 }, width: 1 }, ...o })),
    round: (icon, label, action, args, o = {}) => Button({ action, args }, Icon(icon, { label, font: 17, color: gray, width: 32, height: 32, ...o })),
    tile: (name, o = {}) => Icon(name, { font: 20, color: accent, width: 36, height: 36, background: well, cornerRadius: 12, ...o }),
    hero: (label, value, font = 34, o = {}) => VStack({ align: "leading", spacing: 2 }, t(label, 15, "regular", { color: gray }), t(value, font, "bold", { contentTransition: "numericText", accentable: true, ...o })),
    pair: (title, line, font = 15, o = {}) => VStack({ align: "leading", spacing: font > 13 ? 6 : 4, maxWidth: "infinity", frameAlign: "leading" }, t(title, font, "semibold", o), line ? t(line, font, "regular", { color: gray, ...o }) : null),
    chip: (value, font = 15, o = {}) => t(value, font, "bold", { color: ground, background: accent, cornerRadius: 10, height: 36, padding: { horizontal: 8 }, ...o }),
    box: (o, ...kids) => VStack({ align: "leading", spacing: 6, padding: 12, background: well, cornerRadius: 16, ...o }, kids),
    root: { containerBackground: { linear: [ground, ground] }, tint: accent, color: ink, lineGap: 3, padding: 4, ...FULL } }; };
const { ink, gray, muted, accent, t, round, root } = system({ ground: { light: "#1942C3", dark: "#15318F" }, well: { light: "#1639A7", dark: "#102670" }, ink: "#FFFFFF", gray: "#FFFFFFB3", accent: "#FFD84D", muted: { light: "#FFFFFFB0", dark: "#FFFFFF91" } });
const LEFT = { textAlign: "leading", maxWidth: "infinity", frameAlign: "leading" };
const need = (n, w, s) => Math.ceil(n * s * 0.52 / (w * 0.88));
const DAY = 86400000;
const dayAt = (year, month, day) => Date.UTC(year, month - 1, day) / DAY;
const FORMATS = new Map(), formatOf = (locale, options) => { const key = locale + JSON.stringify(options); if (!FORMATS.has(key)) FORMATS.set(key, new Intl.DateTimeFormat(locale, options)); return FORMATS.get(key); };
const dayOf = (when, zone) => {
  if (typeof when === "string" && /^\d{4}-\d{2}-\d{2}([T ][\d:.]+)?$/.test(when)) return dayAt(+when.slice(0, 4), +when.slice(5, 7), +when.slice(8, 10));
  if (typeof when === "number" && Math.abs(when) < 1e7) return when;
  const date = new Date(typeof when === "number" && when >= 1e9 && when < 4e9 ? when * 1000 : when ?? NaN), p = {};
  if (isNaN(date)) return NaN;
  for (const { type, value } of formatOf("en-US", { timeZone: zone, year: "numeric", month: "numeric", day: "numeric" }).formatToParts(date)) p[type] = +value;
  return dayAt(p.year, p.month, p.day);
};
const sayDay = (day, locale, options = { weekday: "short", month: "short", day: "numeric" }) => formatOf(locale, { ...options, timeZone: "UTC" }).format(new Date(day * DAY));
const count = (n, one, many = one + "s") => n + " " + (+n === 1 ? one : many);
const midnights = (now, n = 3) => Array.from({ length: n }, (_, i) => { const d = new Date(now); return { at: new Date(d.getFullYear(), d.getMonth(), d.getDate() + i + 1).getTime() + 1000, state: {} }; });

const key = s => s.toLowerCase().replace(/[^a-z0-9]+/g, "");
const hm = m => [Math.floor(m / 60) ? Math.floor(m / 60) + "h" : "", m % 60 ? (m % 60) + "m" : ""].filter(Boolean).join(" ");   // "1h 52m"
const one = (v, locale) => new Intl.NumberFormat(locale, { minimumFractionDigits: 1, maximumFractionDigits: 1 }).format(v);
const plain = s => s.split(/\s+[(\[]/)[0].trim() || s;   // "The Cockpit (2015)" -> "The Cockpit": small and medium, large shows it all
const marks = (f, locale) => [f.imdb && "IMDb " + one(f.imdb, locale), f.lb && "LB " + one(f.lb, locale)].filter(Boolean).join(" · ");   // "IMDb 8.4 · LB 4.4"
const site = (...kids) => Link(SITE, ...kids);   // what is not a film opens the cinema site

// The days: new films on each of the last 7 days (the last is today), by cinema, and the newest day that had any.
const week = ctx => {
  const today = dayOf(ctx.now, ctx.timeZone), days = Array(7).fill(0), by = { filmhouse: 0, shaw: 0, afa: 0 };
  for (const r of ctx.state.recent || []) { const i = 6 - (today - dayOf(r.at, ctx.timeZone)); if (i >= 0 && i < 7) { days[i]++; by[r.cinema] = (by[r.cinema] || 0) + 1; } }
  let head = -1; for (let i = 6; i >= 0; i--) if (days[i]) { head = i; break; }
  return { days, by, total: days.reduce((a, b) => a + b, 0), today, head };
};
const headWord = (ctx, wk) => wk.head === 6 ? "today" : wk.head === 5 ? "yesterday" : "on " + sayDay(wk.today - 6 + wk.head, ctx.locale, { weekday: "short" });
const fresh = (ctx, wk, f) => wk.head >= 0 && dayOf(f.at, ctx.timeZone) === wk.today - 6 + wk.head;   // came in on the newest day

// The motif: the cinema tag that leads each film, yellow for the newest day's films. The state as a word, by weight.
const tag = (f, on, o = {}) => t(SHORT[f.cinema], 13, "bold", { color: on ? accent : ink, accentable: on, fixedSize: true, ...o });
const state = f => t(STATUS[f.status], 13, f.status === "sale" ? "semibold" : "regular", { color: f.status === "sale" ? ink : f.status === "now" ? gray : muted, fixedSize: true });
// 7 bars, 1 for each day of the week, as tall as its new films: the newest day's in yellow, a day with none a dot.
const bars = (ctx, wk, w, h) => { const most = Math.max(1, ...wk.days), bw = 12, gap = (w - 7 * bw) / 6;
  return ZStack({ label: "New films a day, " + wk.days.map((n, k) => sayDay(wk.today - 6 + k, ctx.locale, { weekday: "long" }) + " " + n).join(", ") },
    HStack({ spacing: gap, align: "bottom" }, wk.days.map((n, k) => VStack({ spacing: 4, width: bw },
      ZStack({ align: "bottom", width: bw, height: h }, Capsule({ fill: k === wk.head ? accent : ink, opacity: k === wk.head ? 1 : n ? 0.45 : 0.2, width: bw, height: Math.max(bw, n / most * h), accentable: k === wk.head })),
      t(sayDay(wk.today - 6 + k, ctx.locale, { weekday: "narrow" }), 13, k === 6 ? "semibold" : "regular", { color: k === 6 ? ink : muted, fixedSize: true }))))); };

// Rows. small: 1 film a page, its title, then tag and state. medium: 3 a page, 1 line each. large and up: the whole title, then tag, state, runtime and ratings.
const smallRow = (ctx, wk, f, h) => { const name = plain(f.title), lines = s => Math.floor((h - 18) / (s * 1.2)), size = [17, 15, 13].find(s => need(name.length, 122, s) <= lines(s)) || 13;
  return Link(f.url, VStack({ align: "leading", spacing: 0, height: h, maxWidth: "infinity" },
    t(name, size, "semibold", { lineLimit: lines(size), lineGap: 0, ...LEFT }), Spacer({ minLength: 2 }),
    HStack({ spacing: 6, height: 16 }, tag(f, fresh(ctx, wk, f)), state(f)))); };
const midRow = (ctx, wk, f, h) => Link(f.url, HStack({ spacing: 7, height: h, maxWidth: "infinity" },
  tag(f, fresh(ctx, wk, f), { width: 42, textAlign: "leading", frameAlign: "leading" }), t(plain(f.title), 13, "semibold", LEFT), state(f)));
const bigRow = (ctx, wk, f, h) => { const r = marks(f, ctx.locale), on = fresh(ctx, wk, f), d = dayOf(ctx.now, ctx.timeZone) - dayOf(f.at, ctx.timeZone);
  return Link(f.url, VStack({ align: "leading", spacing: 4, height: h, maxWidth: "infinity", frameAlign: "leading" },
    t(f.title, 13, "semibold", { lineLimit: 2, lineGap: 0, ...LEFT }),
    HStack({ spacing: 5 }, tag(f, on), on ? null : t(d < 1 ? "today" : d + "d", 13, "regular", { color: muted, fixedSize: true }), state(f),
      f.runtime ? t(hm(f.runtime), 13, "regular", { color: gray, fixedSize: true }) : null, Spacer({ minLength: 4 }), t(r || "IMDb", 13, "semibold", { hidden: !r, fixedSize: true })))); };

widget = {
  layout: 2,
  initialState: { films: [], recent: [] },
  refreshMinutes: 60,
  async load(ctx) {
    const r = await fetch(DATA);
    if (!r.ok) throw new Error("HTTP " + r.status + " for live.json: " + (await r.text()).slice(0, 200));
    const data = await r.json(), ratings = data?.ratings || {};
    if (!Array.isArray(data?.items)) throw new Error("live.json has no items list");
    const seen = new Set(), films = [];
    const listed = data.items.filter(i => CINEMAS[i.source] && (i.alert === "sent" || i.alert === "pending") && i.listed !== false && i.title && !isNaN(Date.parse(i.first_seen)));
    for (const i of listed.sort((a, b) => Date.parse(b.first_seen) - Date.parse(a.first_seen))) {
      const k = key(String(i.title)); if (seen.has(k)) continue; seen.add(k);   // Shaw lists some films twice
      const r = ratings?.films?.[ratings?.items?.[i.source + ":" + i.id]] || {};
      films.push({ title: String(i.title), cinema: i.source, url: /^https:\/\/[^\/?#]/.test(i.url || "") ? i.url : SITE, at: Date.parse(i.first_seen),
        status: i.showing === "soon" ? (i.on_sale ? "sale" : "soon") : "now", runtime: r.runtime > 0 ? r.runtime : null, imdb: r.imdb > 0 ? r.imdb : null, lb: r.letterboxd > 0 ? r.letterboxd : null });
    }
    const recent = films.filter(f => f.at > ctx.now - WINDOW * DAY);
    ctx.state.films = (recent.length >= LEAST ? recent : films.slice(0, LEAST)).slice(0, KEEP);
    ctx.state.recent = films.filter(f => f.at > ctx.now - 8 * DAY).slice(0, 200).map(f => ({ at: f.at, cinema: f.cinema }));
  },
  timeline(ctx) { return midnights(ctx.now); },
  leftOut: { small: ["refresh"] },
  actions: { async refresh(ctx) { await widget.load(ctx); } },
  render(ctx) {
    const f = ctx.family, H = ctx.height, films = ctx.state.films || [], wk = week(ctx);
    const base = { ...root, spacing: 0, align: "leading" };
    if (!films.length) return VStack(base, site(VStack({ align: "leading", spacing: 0, ...FULL }, Icon("film-slate", { font: 40, style: "duotone", color: ink, fill: accent, label: "Cinema" }), Spacer(),
      t(ctx.loadError ? "No films now" : "Loading films", f === "small" ? 17 : 20, "semibold", { lineLimit: 2, ...LEFT }), t("Filmhouse, Shaw and AFA", 13, "regular", { color: gray, lineLimit: 2, padding: { top: 4 }, ...LEFT }))));
    const n = wk.head < 0 ? 0 : wk.days[wk.head];
    if (f === "small") return VStack({ ...base, padding: { horizontal: 4 } }, List({ id: "films", spacing: 0 },
      Header({ height: 32 }, site(t(n ? n + (wk.head === 6 ? " today" : " new") : "Latest", 15, "semibold", { height: 32, ...LEFT }))), films.map(x => smallRow(ctx, wk, x, H - 64))));
    if (f === "medium") return ZStack({ ...base, padding: { horizontal: 4 }, align: "topTrailing" }, List({ id: "films", spacing: 0 },
      Header({ height: 32, padding: { trailing: 32 } }, site(t(n ? n + " new " + headWord(ctx, wk) : "Latest films", 15, "semibold", { minScale: 0.8, height: 32, ...LEFT }))),
      films.map(x => midRow(ctx, wk, x, (H - 64) / 3))), round("arrow-clockwise", "Refresh", "refresh", {}, { frameAlign: "trailing" }));
    // large and extraLarge: the newest day's count beside the week's 7 bars, extraLarge adds the week by cinema, then the films.
    const xl = f === "extraLarge", rest = H - 40 - 54 - 12 - 24 - (xl ? 54 : 0), rows = Math.max(1, Math.floor(rest / (xl ? 70 : 56))), h = Math.floor(rest / rows);
    const tally = site(HStack({ spacing: 8, padding: { top: 16 } }, [["This week", count(wk.total, "film")], ...Object.keys(CINEMAS).map(c => [CINEMAS[c], wk.by[c] + " new"])].map(([label, value]) =>
      VStack({ align: "leading", spacing: 4, maxWidth: "infinity", frameAlign: "leading" }, t(label, 13, "regular", { color: gray }), t(value, 15, "semibold", { contentTransition: "numericText" })))));
    return VStack(base,
      HStack({ align: "top", spacing: 12, height: 54 },
        site(HStack({ align: "top", spacing: 12, maxWidth: "infinity" }, VStack({ align: "leading", spacing: 2, ...LEFT }, t(n ? "New " + headWord(ctx, wk) : "This week", 15, "regular", { color: gray }),
          t(count(n, "film"), 28, "bold", { contentTransition: "numericText", accentable: true })),
          bars(ctx, wk, 130, 30))), round("arrow-clockwise", "Refresh", "refresh", {}, { frameAlign: "topTrailing" })),
      xl ? tally : null,
      VStack({ padding: { top: 12 }, ...FULL }, List({ id: "films", spacing: 0 }, films.map(x => bigRow(ctx, wk, x, h)))));
  },
  lockScreen: {
    circular: ctx => VStack({ spacing: 0 }, Icon("film-slate", { font: 17, label: "New films this week" }), Text(String(week(ctx).total), { font: 20, weight: "semibold", lineLimit: 1, minScale: 0.6 })),
    rectangular: ctx => { const x = (ctx.state.films || [])[0];
      return VStack({ align: "leading", spacing: 0, maxWidth: "infinity", frameAlign: "leading" },
        Text(x ? "New at " + CINEMAS[x.cinema] : "Cinema", { font: 15, weight: "semibold", lineLimit: 1, minScale: 0.6 }),
        Text(x ? x.title : "No new films", { font: 15, lineLimit: 2, minScale: 0.6 })); },
    inline: ctx => { const n = week(ctx).total; return Text(n ? count(n, "new film") + " this week" : "No new films this week"); },
  },
};
