// Cinema: the newest films listed at Filmhouse, Shaw and the Asian Film Archive (Singapore).
// Data: github.com/maxyongg/hobbies (data/items.json, data/ratings.json), refreshed by its GitHub
// Action about twice a day. Replaces the old Scriptable widget (site/widget.js).
const RAW = "https://raw.githubusercontent.com/maxyongg/hobbies/main/data/";
const SITE = "https://maxyongg.github.io/hobbies/";
const CINEMAS = { filmhouse: "Filmhouse", shaw: "Shaw", afa: "AFA" };   // the cinemas that send alerts
const STATUS = { now: "Now showing", sale: "On sale", soon: "Coming soon" };
const KEEP = 30;   // about 3 weeks of new films; the iPhone takes 400 nodes over all pages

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
// A dark letter board in both modes: warm white letters, amber bulbs.
const { well, ink, gray, muted, accent, t, round, root } = system({ ground: "#141416", well: "#26262B", ink: "#F4F1EA", gray: "#F4F1EAB3", muted: "#F4F1EA8C", accent: "#F5B83D" });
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
const sayDay = (day, locale, options = { weekday: "short", month: "short", day: "numeric" }) => formatOf(locale, { ...options, timeZone: "UTC" }).format(new Date(day * DAY));
const count = (n, one, many = one + "s") => n + " " + (+n === 1 ? one : many);
const midnights = (now, n = 3) => Array.from({ length: n }, (_, i) => { const d = new Date(now); return { at: new Date(d.getFullYear(), d.getMonth(), d.getDate() + i + 1).getTime() + 1000, state: {} }; });

const key = s => s.toLowerCase().replace(/[^a-z0-9]+/g, "");
const hm = m => [Math.floor(m / 60) ? Math.floor(m / 60) + "h" : "", m % 60 ? (m % 60) + "m" : ""].filter(Boolean).join(" ");   // "1h 52m"
const one = (v, locale) => new Intl.NumberFormat(locale, { minimumFractionDigits: 1, maximumFractionDigits: 1 }).format(v);

// New films on each of the last 7 days (the last is today), in all and by cinema.
const week = ctx => {
  const today = dayOf(ctx.now, ctx.timeZone), days = Array(7).fill(0), by = { filmhouse: 0, shaw: 0, afa: 0 };
  for (const r of ctx.state.recent || []) { const i = 6 - (today - dayOf(r.at, ctx.timeZone)); if (i >= 0 && i < 7) { days[i]++; by[r.cinema] = (by[r.cinema] || 0) + 1; } }
  return { days, by, total: days.reduce((a, b) => a + b, 0), today };
};

// The motif: a marquee's row of bulbs, 1 for each of the last 7 days, lit on days with new films.
const bulbs = (ctx, wk, w) => { const d = Math.floor(w / 10), most = Math.max(1, ...wk.days);
  return HStack({ spacing: d / 2, align: "top" }, wk.days.map((n, i) => { const day = wk.today - 6 + i;
    return VStack({ spacing: 4, width: d },
      Circle({ fill: n ? accent : ink, opacity: n ? 0.5 + 0.5 * n / most : 0.15, width: d, height: d, accentable: n > 0, label: count(n, "new film") + ", " + sayDay(day, ctx.locale, { weekday: "long" }) }),
      t(sayDay(day, ctx.locale, { weekday: "narrow" }), 13, i === 6 ? "semibold" : "regular", { color: i === 6 ? ink : muted })); })); };

const status = f => t(STATUS[f.status], 13, f.status === "sale" ? "semibold" : "regular", { color: f.status === "sale" ? accent : f.status === "now" ? ink : gray });
const marks = (f, locale) => [f.imdb && "IMDb " + one(f.imdb, locale), f.lb && "LB " + one(f.lb, locale)].filter(Boolean).join(" · ");   // "IMDb 8.4 · LB 4.4"
const ticket = f => Icon("ticket", { font: 17, style: "fill", color: accent, hidden: f.status === "soon", label: f.status === "sale" ? "Tickets on sale" : "Now showing" });

// Rows: small 1 film a page, medium 2 (cinema and state), large and up 4 to 6 (with runtime and ratings).
const smallRow = (f, h) => { const lines = s => Math.floor((h - 31) / (s * 1.2 + 1)), size = [17, 15, 13].find(s => need(f.title.length, 122, s) <= lines(s)) || 13;
  return VStack({ align: "leading", spacing: 0, height: h, maxWidth: "infinity" },
    t(f.title, size, "semibold", { lineLimit: lines(size), lineGap: 1, ...LEFT }), Spacer({ minLength: 0 }),
    Link(f.url, HStack({ spacing: 6, height: 32 }, t(CINEMAS[f.cinema], 13, "regular", { color: gray }), ticket(f)))); };
const midRow = (f, h, size) => Link(f.url, HStack({ spacing: 12, height: h, maxWidth: "infinity" },
  t(f.title, size, "semibold", { lineLimit: 2, ...LEFT }),
  VStack({ align: "trailing", spacing: 6, width: 92 }, t(CINEMAS[f.cinema], 13, "regular", { color: gray }), status(f))));
// large and up: the title, then cinema and runtime, a ticket when it can be booked, the ratings at the right.
const bigRow = (f, h, locale) => { const r = marks(f, locale);
  return Link(f.url, VStack({ align: "leading", spacing: 4, height: h, maxWidth: "infinity", frameAlign: "leading" },
    t(f.title, 13, "semibold", { lineLimit: 2, lineGap: 0, ...LEFT }),
    HStack({ spacing: 6 }, t(CINEMAS[f.cinema] + (f.runtime ? " · " + hm(f.runtime) : ""), 13, "regular", { color: gray }), ticket(f), Spacer({ minLength: 8 }),
      t(r || "IMDb", 13, "semibold", { hidden: !r })))); };

widget = {
  layout: 2,
  initialState: { films: [], recent: [] },
  refreshMinutes: 60,
  async load(ctx) {
    const get = async name => { const r = await fetch(RAW + name); if (!r.ok) throw new Error("HTTP " + r.status + " for " + name + ": " + (await r.text()).slice(0, 200)); return r.json(); };
    const [data, ratings] = await Promise.all([get("items.json"), get("ratings.json").catch(() => ({}))]);
    if (!Array.isArray(data?.items)) throw new Error("items.json has no items list");
    const seen = new Set(), films = [];
    const listed = data.items.filter(i => CINEMAS[i.source] && (i.alert === "sent" || i.alert === "pending") && i.listed !== false && i.title && !isNaN(Date.parse(i.first_seen)));
    for (const i of listed.sort((a, b) => Date.parse(b.first_seen) - Date.parse(a.first_seen))) {
      const k = key(String(i.title)); if (seen.has(k)) continue; seen.add(k);   // Shaw lists some films twice
      const r = ratings?.films?.[ratings?.items?.[i.source + ":" + i.id]] || {};
      films.push({ title: String(i.title), cinema: i.source, url: /^https:\/\/[^\/?#]/.test(i.url || "") ? i.url : SITE, at: Date.parse(i.first_seen),
        status: i.showing === "soon" ? (i.on_sale ? "sale" : "soon") : "now", runtime: r.runtime > 0 ? r.runtime : null, imdb: r.imdb > 0 ? r.imdb : null, lb: r.letterboxd > 0 ? r.letterboxd : null });
    }
    ctx.state.films = films.slice(0, KEEP);
    ctx.state.recent = films.filter(f => f.at > ctx.now - 8 * DAY).slice(0, 200).map(f => ({ at: f.at, cinema: f.cinema }));
  },
  timeline(ctx) { return midnights(ctx.now); },
  leftOut: { small: ["refresh"] },
  actions: { async refresh(ctx) { await widget.load(ctx); } },
  render(ctx) {
    const f = ctx.family, H = ctx.height, W = ctx.width, films = ctx.state.films || [], wk = week(ctx);
    const base = { ...root, design: "rounded", spacing: 0, align: "leading" }, headed = { ...base, padding: { horizontal: 4, bottom: 4 } };
    if (!films.length) return VStack(base, Icon("film-slate", { font: 40, style: "duotone", color: ink, fill: accent, label: "Cinema" }), Spacer(),
      t(ctx.loadError ? "No films now" : "Loading films", f === "small" ? 17 : 20, "semibold", { lineLimit: 2, ...LEFT }), t("Filmhouse, Shaw and AFA", 13, "regular", { color: gray, lineLimit: 2, padding: { top: 4 }, ...LEFT }));
    const again = round("arrow-clockwise", "Refresh", "refresh", {}, { frameAlign: "trailing" });
    if (f === "small") return VStack({ ...base, padding: { horizontal: 4 } }, List({ id: "films", spacing: 0 },
      Header({ height: 32 }, t(wk.total ? wk.total + " new" : "Latest", 15, "semibold", LEFT)), films.map(x => smallRow(x, H - 64))));
    if (f === "medium") { const h = (H - 68) / 2, size = fit(Math.max(...films.map(x => x.title.length)), W - 144, h, [15, 13]);
      return ZStack({ ...headed, align: "topTrailing" }, List({ id: "films", spacing: 0 },
        Header({ height: 32, padding: { trailing: 32 } }, t(wk.total ? wk.total + " new this week" : "Latest films", 15, "semibold", { minScale: 0.8, ...LEFT })),
        films.map(x => midRow(x, h, size))), again); }
    // large and extraLarge: the week on top (count, bulbs, refresh), extraLarge adds the count by cinema, then the films.
    const xl = f === "extraLarge", rest = H - 40 - 54 - 8 - 24 - (xl ? 80 : 0), n = Math.max(1, Math.floor(rest / 56)), h = Math.floor(rest / n);
    const plates = HStack({ spacing: 8, margin: { horizontal: -4 }, padding: { top: 16 } }, Object.keys(CINEMAS).map(c =>
      VStack({ align: "leading", spacing: 4, padding: 12, background: well, cornerRadius: 16, maxWidth: "infinity", frameAlign: "leading" },
        t(CINEMAS[c], 13, "regular", { color: gray }), t(wk.by[c] + " new", 15, "semibold", { contentTransition: "numericText" }))));
    return VStack(base,
      HStack({ align: "top", spacing: 8, height: 54 },
        VStack({ align: "leading", spacing: 2, ...LEFT }, t("New this week", 15, "regular", { color: gray }),
          t(count(wk.total, "film"), 28, "bold", { contentTransition: "numericText", accentable: true })),
        VStack({ padding: { top: 4 } }, bulbs(ctx, wk, 112)), round("arrow-clockwise", "Refresh", "refresh", {}, { frameAlign: "topTrailing" })),
      xl ? plates : null,
      VStack({ padding: { top: 8 }, ...FULL }, List({ id: "films", spacing: 0 }, films.map(x => bigRow(x, h, ctx.locale)))));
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
