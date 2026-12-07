# SNES picture: a line is redrawn only when something it shows changed. A moving sprite must
# not redraw the whole screen, and the picture must be identical with the line cache off.
import sys, os, glob
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'snestools'))
from run_rom import machine
TESTS = os.environ.get('SNES_TESTS', os.path.join(HERE, '..', '..', 'snes-tests'))


def test_moving_sprite_redraws_only_its_lines():
    L, FA, s = machine(TESTS + '/HelloWorld/HelloWorld.sfc')
    for f in range(30): s.frame(True)
    p = s.ppu
    p.write(0x2C, p.R.tm % 16 + 16)          # show sprites on the main screen
    for f in range(3): s.frame(True)
    p.rendered = 0
    s.frame(True)
    assert p.rendered == 0, 'a still picture redraws nothing (got %d lines)' % p.rendered
    p.write(0x02, 0); p.write(0x03, 0)       # OAM address 0: sprite 0
    for v in (50, 100, 1, 0x30): p.write(0x04, v)
    p.rendered = 0
    s.frame(True)
    assert 0 < p.rendered <= 40, 'moving one 8x8 sprite should redraw about 16 lines, got %d' % p.rendered


def test_vram_write_elsewhere_redraws_nothing():
    L, FA, s = machine(TESTS + '/HelloWorld/HelloWorld.sfc')
    for f in range(30): s.frame(True)
    p = s.ppu
    R = p.R
    # a 1 KB VRAM block that no enabled layer reads: not a tilemap, not character data, not sprites
    used = set()
    for n in range(4):
        mb = (R.bgsc[n] // 4) * 2048
        for k in range(8): used.add((mb // 1024 + k) % 64)
        cb = R.nba[n] * 8192
        for k in range(64 if R.bgmode % 8 == 7 else 16): used.add((cb // 1024 + k) % 64)
    ob = (R.obsel % 8) * 16384
    for k in range(32): used.add((ob // 1024 + k) % 64)
    free = [b for b in range(64) if b not in used]
    if not free:
        print('  (no free VRAM block in this demo; skipped)'); return
    blk = free[0]
    p.rendered = 0
    s.frame(True)
    assert p.rendered == 0
    p.vwrite(blk * 1024 + 3, (s.ppu.vram[blk * 1024 + 3] + 1) % 256)
    p.rendered = 0
    s.frame(True)
    assert p.rendered == 0, 'a VRAM write no layer shows redrew %d lines' % p.rendered


def same_with_cache_off(path, frames=200):
    a = machine(path)[2]
    b = machine(path)[2]
    b.ppu.noCache = True
    for f in range(frames):
        btn = 0x1000 if f % 120 < 3 else (0x80 if f % 50 < 25 else 0)
        a.setButtons(btn, 0); b.setButtons(btn, 0)
        a.frame(True); b.frame(True)
        h = a.height()
        if any(a.fb[i] != b.fb[i] for i in range(0, 256 * h, 3)):
            return 'DIFFERENT at frame %d' % f
    return 'same'


def test_identical_with_cache_off():
    roms = sorted(glob.glob(TESTS + '/PPU/*/*/*.sfc') + glob.glob(TESTS + '/PPU/*/*.sfc') + glob.glob(TESTS + '/Games/*/*.sfc') +
                  glob.glob(TESTS + '/HelloWorld/*.sfc') + glob.glob(TESTS + '/SPC700/Axel-F/*.sfc'))
    bad = []
    for r in roms:
        res = same_with_cache_off(r)
        print('  %-36s %s' % (os.path.basename(r)[:36], res))
        if res != 'same': bad.append(r)
    assert not bad, bad


def test_hires_fast_path_identical():
    # modes 5/6 (hi-res) draw per tile; the per-pixel path must give the same picture
    roms = [r for r in sorted(glob.glob(TESTS + '/PPU/*/*/*.sfc') + glob.glob(TESTS + '/Games/*/*.sfc'))
            if any(k in r for k in ('Mode5', 'Interlace', 'MonsterFarmJump'))]
    used = 0
    for r in roms:
        a = machine(r)[2]
        b = machine(r)[2]
        b.ppu.slowHires = True
        diff = None
        for f in range(240):
            btn = 0x1000 if f % 120 < 3 else (0x80 if f % 50 < 25 else 0)
            a.setButtons(btn, 0); b.setButtons(btn, 0)
            a.frame(True); b.frame(True)
            if any(a.fb[i] != b.fb[i] for i in range(0, 256 * a.height(), 3)): diff = f; break
        used += a.ppu.hiresFast or 0
        print('  %-36s %s' % (os.path.basename(r)[:36], 'same' if diff is None else 'DIFFERENT at frame %d' % diff))
        assert diff is None, r
    assert used > 0, 'no hi-res line used the per-tile path'


def test_mode7_fast_path_identical():
    roms = [r for r in sorted(glob.glob(TESTS + '/PPU/*/*/*.sfc') + glob.glob(TESTS + '/Games/*/*.sfc'))
            if any(k in r for k in ('Mode7', 'MonsterFarmJump'))]
    used = 0
    for r in roms:
        a = machine(r)[2]
        b = machine(r)[2]
        b.ppu.slowM7 = True
        diff = None
        for f in range(300):
            btn = 0x1000 if f % 120 < 3 else (0x80 if f % 50 < 25 else 0)
            a.setButtons(btn, 0); b.setButtons(btn, 0)
            a.frame(True); b.frame(True)
            if any(a.fb[i] != b.fb[i] for i in range(0, 256 * a.height(), 3)): diff = f; break
        used += a.ppu.m7Fast or 0
        print('  %-36s %s' % (os.path.basename(r)[:36], 'same' if diff is None else 'DIFFERENT at frame %d' % diff))
        assert diff is None, r
    assert used > 0, 'no mode 7 line used the fast path'


if __name__ == '__main__':
    for name, fn in list(globals().items()):
        if name.startswith('test_'):
            fn(); print('ok', name)
    print('SNES LINE CACHE TESTS PASSED')
