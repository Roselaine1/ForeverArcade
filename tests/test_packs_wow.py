# Forever Arcade reads letter packs: the game list comes from pack TOCs without loading game data,
# old single-game folders that duplicate a pack are listed as old, and starting a game loads only its pack.
# Games are public test ROMs (christopherpow/nes-test-roms next to the repo). Run: python3 tests/test_packs_wow.py
import os, sys, subprocess, tempfile, zipfile, zlib, shutil
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fa_env
TR = os.path.abspath(os.path.join(HERE, '..', '..', 'nes-test-roms'))
work = tempfile.mkdtemp(prefix='fa_packs_')
data = os.path.join(work, 'AddOns')
ny, dmc, tri = (os.path.join(TR, p) for p in ('ny2011/ny2011.nes', 'apu_mixer/dmc.nes', 'apu_mixer/triangle.nes'))
cover = os.path.join(work, 'c.tga')
open(cover, 'wb').write(bytes([0, 0, 2] + [0] * 9 + [0, 1, 0, 1, 24, 0x20]) + bytes(256 * 256 * 3))
gid = lambda p: '%08x' % (zlib.crc32(open(p, 'rb').read()) & 0xFFFFFFFF)


def run(*a):
    subprocess.run(['node', os.path.join(HERE, 'convert_node.js')] + list(a), check=True, capture_output=True)


run(os.path.join(work, 'p.zip'), ny + '::Night Owl', dmc + '::The Moon Game::' + cover, tri + '::Mars Game')
run('--single', os.path.join(work, 's.zip'), ny + '::Night Owl Old')          # old folder, same game as a pack one
for z in ('p.zip', 's.zip'):
    zipfile.ZipFile(os.path.join(work, z)).extractall(data)
print('AddOns:', sorted(os.listdir(data)))

L, G, FA, titles = fa_env.load(data=data)
games, legacy = FA.ScanGames()
got = [(g.title, g.addon, g.system, g.cover) for g in games.values()]
print('games:', got)
print('old folders:', list(legacy.values()))
assert [t for t, *_ in got] == ['Mars Game', 'The Moon Game', 'Night Owl'], got      # "The" ignored when sorting
assert got[1][1] == 'ForeverArcade_Games_M' and got[2][1] == 'ForeverArcade_Games_N', got
assert got[1][3] == 'Interface\\AddOns\\ForeverArcade_Games_M\\Covers\\' + gid(dmc), got[1]
assert got[0][3] is None and got[2][3] is None
assert list(legacy.values()) == ['ForeverArcade_NightOwlOld'], list(legacy.values())
assert [g.letter for g in games.values()] == ['M', 'M', 'N']
loaded = lambda: sorted(a.name for a in G.MOCK.addons.values() if a.loaded)
assert loaded() == [], 'listing games must not load any game data'

# start "Night Owl" from the library: only the N pack loads, and the game is the one in the pack
frame = G.ForeverArcadeFrame
G.ForeverArcadeDB.effects = False
frame.Show(frame)
FA.StartGame(games[3])
fa_env.tick(G, 1.0)
print('loaded after start:', loaded())
assert loaded() == ['ForeverArcade_Games_N'], loaded()
assert G.ForeverArcade_ROMS[gid(ny)] is not None
shutil.rmtree(work)
print('PACKS WOW TEST PASSED')
