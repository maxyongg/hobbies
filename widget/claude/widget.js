// Cinema: the newest films at Filmhouse, Shaw and the Asian Film Archive (AFA), the cinemas that send
// alerts, from the hobbies scraper's data/live.json on GitHub Pages (films listed now and new ones from
// the last 30 days, with runtime and ratings). A film opens its page at the cinema; the count opens the web app.
const SITE = "https://maxyongg.github.io/hobbies/", DATA = SITE + "data/live.json";
const CINEMAS = { filmhouse: { code: "FH", name: "Filmhouse", fill: "#F08A5D" }, shaw: { code: "Shaw", name: "Shaw", fill: "#6AA5EC" }, afa: { code: "AFA", name: "AFA", fill: "#C9A8F2" } };
const STUB_INK = "#1A0B26", WEEK = 7, MAX = 30;
const BRACKETS = /\s*[[(][^\])]*[\])]/g;   // [M], (Re-Issue), (2021, Riho Kudo): as the web app's cleanTitle()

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
const { ground, well, gray, accent, t, second, tile, round, root } = system({ ground: { light: "#6B2AA0", dark: "#451B69" }, well: { light: "#571F84", dark: "#331150" }, ink: "#FFFFFF", gray: { light: "#FFFFFFC7", dark: "#FFFFFFB8" }, accent: "#FFC9E1", muted: { light: "#FFFFFFBF", dark: "#FFFFFF9E" } });
const LEFT = { textAlign: "leading", maxWidth: "infinity", frameAlign: "leading" };
const need = (n, w, s) => Math.ceil(n * s * 0.52 / (w * 0.88)), room = (h, s) => Math.floor((h + 3) / (s * 1.2 + 3));
const fit = (n, w, h, sizes, strict) => sizes.find(s => need(n, w, s) <= room(h, s)) || (strict ? 0 : sizes[sizes.length - 1]);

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
const partsOf = day => { const d = new Date(day * DAY); return { year: d.getUTCFullYear(), month: d.getUTCMonth() + 1, n: d.getUTCDate(), weekday: d.getUTCDay() }; };
const midnights = (now, n = 3) => Array.from({ length: n }, (_, i) => { const d = new Date(now); return { at: new Date(d.getFullYear(), d.getMonth(), d.getDate() + i + 1).getTime() + 1000, state: {} }; });

const clean = s => s.replace(BRACKETS, "").replace(/\s+\+\s+.*$/, "").replace(/\s+/g, " ").replace(/[\s:–-]+$/, "").trim() || s;
const duration = m => [m >= 60 ? Math.floor(m / 60) + "h" : "", m % 60 ? (m % 60) + "m" : ""].filter(Boolean).join(" ");

function look(ctx) {
  const today = dayOf(ctx.now, ctx.timeZone), films = ctx.state.films || [];
  const ago = x => Math.max(0, today - dayOf(x.seen, ctx.timeZone));
  const week = films.filter(x => ago(x) < WEEK);
  const by = Object.keys(CINEMAS).map(k => ({ k, n: week.filter(x => x.source === k).length }));
  return { films, week, by, ago, age: x => (ago(x) === 0 ? "Today" : ago(x) + "d") };
}

widget = {
  layout: 2,
  initialState: { films: [], at: 0 },
  refreshMinutes: 60,
  async load(ctx) {
    const r = await fetch(DATA);
    if (!r.ok) throw new Error("HTTP " + r.status + " for live.json: " + (await r.text()).slice(0, 200));
    const data = await r.json();
    if (!Array.isArray(data.items)) throw new Error("live.json has no items");
    const rated = data.ratings || {};
    ctx.state.films = data.items
      .filter(i => CINEMAS[i.source] && (i.alert === "sent" || i.alert === "pending") && i.first_seen && i.title)
      .sort((a, b) => String(b.first_seen).localeCompare(String(a.first_seen)))
      .slice(0, MAX)
      .map(i => {
        const f = (rated.films || {})[(rated.items || {})[i.source + ":" + i.id]] || {};
        const meta = [f.runtime > 0 && duration(f.runtime), f.imdb > 0 && "IMDb " + f.imdb.toFixed(1), f.letterboxd > 0 && "LB " + f.letterboxd.toFixed(1)].filter(Boolean).join(" · ");
        return { title: clean(String(i.title)), url: /^https:\/\/[^\/?#]/.test(i.url || "") ? i.url : SITE, source: i.source, seen: i.first_seen,
          meta: i.listed === false ? "No longer listed" : meta || CINEMAS[i.source].name };
      });
    ctx.state.at = ctx.now;
  },
  timeline(ctx) { return midnights(ctx.now); },
  actions: { async refresh(ctx) { await widget.load(ctx); } },
  leftOut: { small: ["refresh"] },
  render(ctx) {
    const f = ctx.family, W = ctx.width, H = ctx.height, w = W - 40, { films, week, by, age } = look(ctx);
    const base = { ...root, spacing: 0, align: "leading" }, headed = { ...base, padding: { horizontal: 4, bottom: 4 } };
    const tall = f === "large" || f === "extraLarge", wide = f === "extraWide";
    if (!films.length) return Link(SITE, VStack(base, tile("ticket", tall || wide ? { font: 40, style: "duotone", fill: accent, width: 72, height: 72, cornerRadius: 16 } : { style: "duotone", fill: accent }), Spacer(),
      t(ctx.loadError ? "No films now" : "New films", tall ? 28 : f === "small" ? 17 : 20, "semibold", { lineLimit: 2, ...LEFT }), second(ctx.loadError ? "Again soon" : "One moment", 15, { padding: { top: 4 } })));
    // The motif: a ticket stub in the cinema's own color with its name. How long ago it was listed follows the title.
    const stub = (x, size = 13) => ZStack({ width: 48, height: 32 }, RoundedRectangle({ radius: 8, fill: CINEMAS[x.source].fill }), t(CINEMAS[x.source].code, size, "bold", { color: STUB_INK }));
    const tw = (wide ? (w - 32) / 2 : w) - 60 - 40;
    const row = (x, rh, size) => { const two = need(x.title.length, tw, size) > 1, fits = rh >= (two ? 3 : 2) * (size * 1.2 + 3) + 4;
      return Link(x.url, HStack({ spacing: 12, height: rh, maxWidth: "infinity" }, stub(x, size),
        VStack({ align: "leading", spacing: 4, maxWidth: "infinity" }, HStack({ align: "top", spacing: 8 }, t(x.title, size, "semibold", { lineLimit: two ? 2 : 1, ...LEFT }), second(age(x), size, { fixedSize: true })),
          fits || !two ? second(x.meta, size, LEFT) : null))); };
    const again = round("arrow-clockwise", "Refresh", "refresh", {}, { frameAlign: "trailing" });
    const label = week.length ? week.length + " new this week" : "Latest films";
    const list = (rh, size, head) => ZStack({ align: "topTrailing" }, List({ id: "films", spacing: 0 }, Header({ height: 32, padding: { trailing: 32 } }, t(head, 17, "semibold", { minScale: 0.8, ...LEFT })),
      films.map(x => row(x, rh, size))), again);
    if (f === "small") { const h = H - 68;
      return VStack(headed, List({ id: "films", spacing: 0 }, Header({ height: 32 }, t(week.length ? week.length + " new" : "Latest", 15, "semibold", LEFT)),
        films.map(x => { const size = fit(x.title.length, w, h - 40, [15, 13]);
          return VStack({ align: "leading", spacing: 8, height: h, maxWidth: "infinity" }, HStack({ spacing: 8 }, Link(x.url, stub(x)), second(age(x), 13)), t(x.title, size, "semibold", { lineLimit: room(h - 40, size), ...LEFT })); }))); }
    if (f === "medium") return VStack(headed, list((H - 68) / 2, 13, label));
    // Large and up: the count of new films this week, then the films. Extra large adds the week by cinema.
    const hero = Link(SITE, HStack({ spacing: 12, height: 61, maxWidth: "infinity" }, VStack({ align: "leading", spacing: 2, maxWidth: "infinity" }, t("New films this week", 15, "regular", { color: gray }),
      t(String(week.length), 34, "bold", { color: accent, contentTransition: "numericText", accentable: true })), Icon("ticket", { font: 40, style: "duotone", color: "#FFFFFF", fill: accent, label: "Cinema" })));
    const split = h => HStack({ spacing: 8, height: h }, by.map(({ k, n }) => ZStack({ maxWidth: "infinity", height: h }, RoundedRectangle({ radius: 12, fill: CINEMAS[k].fill }),
      VStack({ spacing: 6 }, t(CINEMAS[k].name, 13, "bold", { color: STUB_INK }), t(n + " new", 13, "regular", { color: STUB_INK })))));
    // Whole rows of 48 or more fill the List. Room that would let iOS squeeze in 1 more row goes to the part above it.
    const fill = room => { let n = Math.max(1, Math.floor(room / 48)); while (n > 1 && Math.min(room, (n + 1) * 42 - 1) / n < 48) n--;
      const used = Math.min(room, (n + 1) * 42 - 1); return { rh: used / n, extra: room - used }; };
    const top = { ...base, padding: { horizontal: 4, top: 4 } }, HERO = 61;
    if (f === "large") { const { rh, extra } = fill(H - 36 - HERO - 16 - 32); return VStack({ ...top, spacing: 16 + extra }, hero, list(rh, 13, "Latest")); }
    if (f === "extraLarge") { const { rh, extra } = fill(H - 36 - HERO - 16 - 56 - 16 - 32); return VStack({ ...top, spacing: 16 }, hero, split(56 + extra), list(rh, 13, "Latest")); }
    const { rh, extra } = fill(H - 36 - 32);
    return HStack({ ...top, spacing: 32, align: "top" }, VStack({ align: "leading", spacing: 16, width: (w - 32) / 2 }, hero, split(56), Spacer()),
      VStack({ align: "leading", width: (w - 32) / 2, padding: { top: extra } }, list(rh, 13, "Latest")));
  },
  extraWide: ctx => widget.render(ctx),
  lockScreen: {
    circular: ctx => { const { week } = look(ctx); return VStack({ spacing: 0 }, Icon("ticket", { font: 17, style: "fill" }), Text(String(week.length), { font: 20, weight: "bold", lineLimit: 1, minScale: 0.6 }), Text("new", { font: 13, color: "secondary" })); },
    rectangular: ctx => { const { films, week } = look(ctx);
      return VStack({ align: "leading", spacing: 0, maxWidth: "infinity", frameAlign: "leading" }, Text("Cinema · " + week.length + " new", { font: 15, weight: "semibold", lineLimit: 1, minScale: 0.6 }),
        Text(films[0] ? films[0].title : "No new films yet", { font: 15, lineLimit: 1, minScale: 0.6 }), Text(films[0] ? CINEMAS[films[0].source].name : "This week", { font: 15, color: "secondary", lineLimit: 1 })); },
    inline: ctx => Text(look(ctx).week.length + " new films this week"),
  },
};
