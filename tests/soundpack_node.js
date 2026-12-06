// Runs the converter page's sound pack builder (CORE section, copied verbatim from the HTML)
// on a SavedVariables file and writes the zip it would download.
// usage: node tests/soundpack_node.js <ForeverArcade.lua> <out.zip>
const fs = require('fs'), path = require('path');
const html = fs.readFileSync(path.join(__dirname, '..', 'ForeverArcade ROM Converter.html'), 'utf8');
const core = html.slice(html.indexOf('// BEGIN CORE'), html.indexOf('// END CORE'));
const api = new Function(core + '\nreturn { faParseLua, faSoundPacks, faZip, FAVorbis };')();
const [svPath, out] = process.argv.slice(2);
const t0 = Date.now();
const sv = api.faParseLua(fs.readFileSync(svPath, 'utf8'));
(async () => {
const packs = await api.faSoundPacks(sv);
const files = [];
for (const p of packs) {
  files.push(...p.files);
  let bytes = 0; for (const f of p.files) bytes += f.data.length;
  console.log(p.folder, 'notes', p.notes, 'sounds', p.rendered, 'samples', p.samples, (bytes / 1024).toFixed(0) + ' KB');
}
fs.writeFileSync(out, api.faZip(files));
console.log('zip', out, files.length, 'files', ((Date.now() - t0) / 1000).toFixed(1) + ' s');
})();
