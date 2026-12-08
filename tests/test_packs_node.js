// Letter packs: titles, letters, pack folders and TOC lines (converter CORE). Run: node tests/test_packs_node.js
const assert = require('assert');
const C = require('./node_core.js');
const dec = new TextDecoder();

function nes(seed) { // a made-up NROM image: iNES header + 16 KB PRG + 8 KB CHR
  const b = new Uint8Array(16 + 16384 + 8192);
  b.set([0x4E, 0x45, 0x53, 0x1A, 1, 1, 0, 0]);
  for (let i = 16; i < b.length; i++) b[i] = (i * 7 + seed) & 255;
  return b;
}
function snes(seed) { // a made-up LoROM image with a valid-looking header
  const d = new Uint8Array(0x20000);
  for (let i = 0; i < d.length; i++) d[i] = (i * 13 + seed) & 255;
  const h = 0x7FC0;
  for (let i = 0; i < 21; i++) d[h + i] = 65 + (i % 26);
  d[h + 0x15] = 0x20; d[h + 0x16] = 0; d[h + 0x18] = 0; d[h + 0x19] = 1;
  d[h + 0x1C] = 0xFF; d[h + 0x1D] = 0xFF; d[h + 0x1E] = 0; d[h + 0x1F] = 0;
  d[h + 0x3C] = 0x00; d[h + 0x3D] = 0x80; d[0] = 0x78;
  return d;
}
const file = (files, p) => { const f = files.find(x => x.path === p); assert(f, 'missing ' + p + ' in ' + files.map(x => x.path)); return dec.decode(f.data); };

// titles and letters
assert.strictEqual(C.faDisplayTitle('Legend of Zelda, The'), 'The Legend of Zelda');
assert.strictEqual(C.faDisplayTitle('Boy and His Blob, A'), 'A Boy and His Blob');
assert.strictEqual(C.faDisplayTitle('Metal Gear'), 'Metal Gear');
assert.strictEqual(C.faSortKey('The Legend of Zelda'), 'legend of zelda');
assert.strictEqual(C.faSortKey('A Boy and His Blob'), 'boy and his blob');
assert.strictEqual(C.faLetter('The Legend of Zelda'), 'L');
assert.strictEqual(C.faLetter('metal gear'), 'M');
assert.strictEqual(C.faLetter('1942'), '0');
assert.strictEqual(C.faLetter('ßeta'), '0');
assert.strictEqual(C.faLetter('!!!'), '0');
assert.strictEqual(C.faPackFolder('NES', 'M'), 'ForeverArcade_Games_M');
assert.strictEqual(C.faPackFolder('SNES', '0'), 'ForeverArcade_SNES_0');

// two NES games in one pack, one with a cover; a duplicate; a SNES game with the same letter
const a = nes(1), b = nes(2), s = snes(3);
const ida = C.faCrc32(a).toString(16).padStart(8, '0'), idb = C.faCrc32(b).toString(16).padStart(8, '0');
const ids = C.faCrc32(s).toString(16).padStart(8, '0');
const cover = new Uint8Array(196626);
const r = C.faBuildPacks([
  { file: 'Moon Game.nes', title: 'Moon Game', system: 'NES', data: a, cover },
  { file: 'Mars Game.nes', title: 'Mars Game', system: 'NES', data: b },
  { file: 'Moon Game copy.nes', title: 'Moon Game again', system: 'NES', data: a },
  { file: 'Mega Snes.sfc', title: 'Mega Snes', system: 'SNES', data: s },
]);
assert.deepStrictEqual(r.packs.map(p => p.folder + ':' + p.count).sort(), ['ForeverArcade_Games_M:2', 'ForeverArcade_SNES_M:1']);
assert.deepStrictEqual(r.skipped, [{ file: 'Moon Game copy.nes', reason: 'same game as Moon Game.nes' }]);
const toc = file(r.files, 'ForeverArcade_Games_M/ForeverArcade_Games_M.toc');
assert(toc.includes('## LoadOnDemand: 1'));
assert(toc.includes('## Dependencies: ForeverArcade'));
assert(toc.includes('## X-FA-Pack: 1'));
assert(toc.includes('## X-FA-Count: 2'));
assert(toc.includes('## X-FA-G1: ' + idb + '|NES|0|Mars Game'), toc);  // sorted: Mars before Moon
assert(toc.includes('## X-FA-G2: ' + ida + '|NES|1|Moon Game'), toc);
assert(toc.includes('\r\n' + idb + '.lua\r\n') && toc.includes('\r\n' + ida + '.lua\r\n'), toc);
assert(file(r.files, 'ForeverArcade_Games_M/' + ida + '.lua').includes('ForeverArcade_ROMS["' + ida + '"] = { title = "Moon Game", system = "NES", size = ' + a.length));
assert.strictEqual(r.files.find(f => f.path === 'ForeverArcade_Games_M/Covers/' + ida + '.tga').data, cover);
assert(!r.files.some(f => f.path === 'ForeverArcade_Games_M/Covers/' + idb + '.tga'));
assert(file(r.files, 'ForeverArcade_SNES_M/ForeverArcade_SNES_M.toc').includes('## X-FA-G1: ' + ids + '|SNES|0|Mega Snes'));

// zip as blob parts == zip as one array
const parts = C.faZipBlobParts(r.files), whole = C.faZip(r.files);
let n = 0; for (const p of parts) n += p.length;
const joined = new Uint8Array(n); let o = 0; for (const p of parts) { joined.set(p, o); o += p.length; }
assert.deepStrictEqual(Buffer.from(joined), Buffer.from(whole));

// sound packs for games in a letter pack are named from the title
if (C.faSoundFolder) {
  assert.strictEqual(C.faSoundFolder({ addon: 'ForeverArcade_SNES_M', title: 'Mega Snes' }, 'abc'), 'ForeverArcade_MegaSnes_Sound');
  assert.strictEqual(C.faSoundFolder({ addon: 'ForeverArcade_MegaSnes', title: 'Mega Snes' }, 'abc'), 'ForeverArcade_MegaSnes_Sound');
  assert.strictEqual(C.faSoundFolder({}, 'abc'), 'ForeverArcade_abc_Sound');
} else throw new Error('faSoundFolder missing');
console.log('PACKS OK');
