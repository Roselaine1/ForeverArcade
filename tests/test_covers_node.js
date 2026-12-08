// Cover art: TGA encoding, fitting, name matching and libretro lookups (converter CORE).
// Run: node tests/test_covers_node.js   (no network; the game list here is made up)
const assert = require('assert');
const C = require('./node_core.js');

// fitting into 192x256 (3:4 portrait)
assert.deepStrictEqual(C.faCoverFit(600, 800), { w: 192, h: 256 });
assert.deepStrictEqual(C.faCoverFit(800, 600), { w: 192, h: 144 });
assert.deepStrictEqual(C.faCoverFit(100, 400), { w: 64, h: 256 });

// TGA: 256x256, 24-bit, top-left origin; picture in the top-left, background elsewhere
const rgba = new Uint8Array([255, 0, 0, 255, 255, 0, 0, 255]); // 2x1 red
const t = C.faCoverTga(rgba, 2, 1);
assert.strictEqual(t.length, 18 + 256 * 256 * 3);
assert.deepStrictEqual(Array.from(t.subarray(0, 18)), [0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 24, 0x20]);
assert.deepStrictEqual(Array.from(t.subarray(18, 24)), [0, 0, 255, 0, 0, 255]);      // BGR red, red
assert.deepStrictEqual(Array.from(t.subarray(24, 27)), [20, 16, 16]);               // background (16,16,20) as BGR
assert.deepStrictEqual(Array.from(t.subarray(18 + 256 * 3, 18 + 256 * 3 + 3)), [20, 16, 16]); // row 2

// name keys and matching pictures to game files
assert.strictEqual(C.faNameKey('Q*bert (USA).nes'), 'q_bert (usa)');
assert.strictEqual(C.faNameKey('Metal  Gear (USA).PNG'), 'metal gear (usa)');
const pics = [{ name: 'metal gear (usa).PNG' }, { name: 'Q_bert (USA).png' }, { name: 'Contra.jpg' }, { name: 'notes.txt' }];
assert.strictEqual(C.faMatchCover('Metal Gear (USA).nes', pics).name, 'metal gear (usa).PNG');
assert.strictEqual(C.faMatchCover('Q*bert (USA).nes', pics).name, 'Q_bert (USA).png');
assert.strictEqual(C.faMatchCover('Contra (USA) (Rev 1).nes', pics).name, 'Contra.jpg');   // by title, tags removed
assert.strictEqual(C.faMatchCover('Zelda.nes', pics), null);
assert.strictEqual(C.faMatchCover('notes.nes', pics), null);                              // not a picture
assert(C.faIsPicture('a.webp') && C.faIsPicture('a.JPEG') && !C.faIsPicture('a.nes'));

// libretro game list (made-up entries in the real format)
const dat = `clrmamepro (\n\tname "Test"\n)\n\ngame (\n\tname "Moon Game (USA)"\n\tregion "USA"\n` +
  `\trom ( name "Moon Game (USA).nes" size 24592 crc 0A0B0C0D md5 00 sha1 00 )\n)\n` +
  `game (\n\tname "Moon Game (USA)"\n\trom ( name "Moon Game (USA).unh" size 24576 crc 1A2B3C4D md5 00 sha1 00 )\n)\n` +
  `game (\n\tname "Sun Game (Europe)"\n\trom ( name "Sun Game (Europe).sfc" size 131072 crc DEADBEEF )\n)\n`;
const m = C.faParseDat(dat);
assert.strictEqual(m.get('0A0B0C0D'), 'Moon Game (USA)');
assert.strictEqual(m.get('DEADBEEF'), 'Sun Game (Europe)');
// lookup by whole-file CRC, then (NES) by the CRC without the 16-byte header
const rom = new Uint8Array(40); rom.set([0x4E, 0x45, 0x53, 0x1A]);
const whole = C.faCrc32(rom).toString(16).toUpperCase().padStart(8, '0');
const bare = C.faCrc32(rom.subarray(16)).toString(16).toUpperCase().padStart(8, '0');
assert.strictEqual(C.faLibretroLookup(new Map([[whole, 'A (USA)']]), rom, 'NES'), 'A (USA)');
assert.strictEqual(C.faLibretroLookup(new Map([[bare, 'B (USA)']]), rom, 'NES'), 'B (USA)');
assert.strictEqual(C.faLibretroLookup(new Map([[bare, 'B (USA)']]), rom, 'SNES'), null);
assert.strictEqual(C.faLibretroLookup(new Map(), rom, 'NES'), null);

// thumbnail names and URLs
assert.strictEqual(C.faThumbEscape("Q*bert's Qubes"), "Q_bert's Qubes");
assert.strictEqual(C.faThumbEscape('A&B: C/D <E>?|"`\\'), 'A_B_ C_D _E______');
assert.strictEqual(C.faThumbUrl('NES', 'Q*bert (USA)'),
  'https://raw.githubusercontent.com/libretro-thumbnails/Nintendo_-_Nintendo_Entertainment_System/master/Named_Boxarts/Q_bert%20(USA).png');
assert(C.faThumbUrl('SNES', 'X').includes('/Nintendo_-_Super_Nintendo_Entertainment_System/master/Named_Boxarts/X.png'));
assert(C.FA_LIBRETRO.NES.dat.endsWith('/metadat/no-intro/Nintendo%20-%20Nintendo%20Entertainment%20System.dat'));
assert(C.FA_LIBRETRO.SNES.dat.endsWith('/metadat/no-intro/Nintendo%20-%20Super%20Nintendo%20Entertainment%20System.dat'));
// fallback by title, with a region preference
const names = ['Game (Europe)', 'Game (USA)', 'Game 2 (Japan)', 'Other (World)'];
assert.strictEqual(C.faPickThumb('Game', names), 'Game (USA)');
assert.strictEqual(C.faPickThumb('game 2', names), 'Game 2 (Japan)');
assert.strictEqual(C.faPickThumb('Other', names), 'Other (World)');
assert.strictEqual(C.faPickThumb('Nope', names), null);
// title from a libretro name
assert.strictEqual(C.faTitleFromName('Legend of Zelda, The (USA) (Rev 1)'), 'The Legend of Zelda');
console.log('COVERS OK');
