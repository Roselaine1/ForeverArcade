// Runs the converter's CORE section (copied verbatim from the HTML) on .nes/.sfc/.smc files -> zip.
const fs = require('fs');
const html = fs.readFileSync(__dirname + '/../ForeverArcade ROM Converter.html', 'utf8');
const core = html.split('// BEGIN CORE')[1].split('\n').slice(1).join('\n').split('// END CORE')[0];
eval(core + '\nglobalThis.faParse=faParse;globalThis.faGameFiles=faGameFiles;globalThis.faZip=faZip;globalThis.faTitleFromFile=faTitleFromFile;');
const out = process.argv[2], files = [], used = new Set();
for (const p of process.argv.slice(3)) {
  const bytes = new Uint8Array(fs.readFileSync(p));
  const info = faParse(bytes);
  console.log(p.split('/').pop());
  const shown = Object.assign({}, info); delete shown.data;
  console.log('   ', JSON.stringify(shown));
  if (!info.error && info.supported) files.push(...faGameFiles(info.data, faTitleFromFile(p.split('/').pop()), used, info.system));
}
fs.writeFileSync(out, faZip(files));
console.log('zip', out, fs.statSync(out).size);
