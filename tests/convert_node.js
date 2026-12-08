// Runs the converter's CORE (copied verbatim from the HTML) on game files -> a zip of letter packs.
// usage: node tests/convert_node.js [--single] out.zip <game>[::Title][::cover.tga] ...
//   --single makes the old one-folder-per-game layout (to test upgrades from it).
const fs = require('fs');
const C = require('./node_core.js');
let args = process.argv.slice(2), single = false;
if (args[0] === '--single') { single = true; args = args.slice(1); }
const out = args[0], games = [], used = new Set(), files = [];
for (const spec of args.slice(1)) {
  const [p, title, cover] = spec.split('::');
  const bytes = new Uint8Array(fs.readFileSync(p));
  const info = C.faParse(bytes);
  const name = p.split('/').pop();
  const shown = Object.assign({}, info); delete shown.data;
  console.log(name, JSON.stringify(shown));
  if (info.error || !info.supported) continue;
  const t = title || C.faDisplayTitle(C.faTitleFromFile(name));
  if (single) files.push(...C.faGameFiles(info.data, t, used, info.system));
  else games.push({ file: name, title: t, system: info.system, data: info.data, cover: cover ? new Uint8Array(fs.readFileSync(cover)) : undefined });
}
if (!single) { const r = C.faBuildPacks(games); files.push(...r.files); console.log('packs', JSON.stringify(r.packs), 'skipped', JSON.stringify(r.skipped)); }
fs.writeFileSync(out, C.faZip(files));
console.log('zip', out, fs.statSync(out).size);
