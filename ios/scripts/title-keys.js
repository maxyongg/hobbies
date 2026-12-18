// Writes CinemaTests/title-keys.json: real titles run through the web app's cleanTitle, filmKey
// and variants (site/app.js), so the app's tests check it merges films the same way.
// Run from the repo root after changing those functions: node ios/scripts/title-keys.js
const fs = require("fs");
const src = fs.readFileSync("site/app.js", "utf8");
const start = src.indexOf("const BRACKETS"), end = src.indexOf("function groupFilms");
eval(src.slice(start, end).replace(/^const /gm, "var "));
const items = JSON.parse(fs.readFileSync("data/items.json", "utf8")).items;
const titles = [...new Set(items.map(i => i.title))];
const tricky = titles.filter(t => /[\[(]|[^\x00-\x7f]|&|'|’|marvel|disney|dreamworks|:|–|-$/i.test(t));
const extra = ["Amélie", "The Violinist 沧海琴声", "Marvel Studios' Thunderbolts*", "Disney's Zootopia 2",
  "Spirited Away (Japanese) [PG]", "Hamlet –", "Tom & Jerry", "  Spaced   Out  ", "[M18]", "Ｆｕｌｌ Ｗｉｄｔｈ"];
const out = [...extra, ...tricky].map(t => ({ title: t, clean: cleanTitle(t), key: filmKey(t), variants: variants(t) }));
fs.writeFileSync("ios/CinemaTests/title-keys.json", JSON.stringify(out) + "\n");
console.log(`${out.length} titles`);
