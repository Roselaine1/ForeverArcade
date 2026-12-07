# The monitor casing (from Tides Aloft) and the console art (drawn by tools/build_console_art.py)
# must all exist as textures WoW can load, and the drawing script must be repeatable.
import os, sys, subprocess, tempfile, filecmp, re
from PIL import Image
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
COLOURS = ('beige', 'charcoal', 'black')
PIECES = ('tl', 'tr', 'top', 'left', 'right', 'bl', 'br', 'bottom', 'plate')


def pot(n): return n > 0 and n & (n - 1) == 0


def check_tga(path):
    assert os.path.isfile(path), 'missing ' + path
    im = Image.open(path)
    assert im.mode == 'RGBA', (path, im.mode)
    w, h = im.size
    assert pot(w) and pot(h) and w <= 2048 and h <= 2048, (path, im.size)
    return im


def console_art():
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    FA = L.eval('{}')
    f = L.eval('function(src) return loadstring(src) end')(open(os.path.join(ROOT, 'UI', 'ConsoleArt.lua')).read())
    f('ForeverArcade', FA)
    return FA.CONSOLE_ART


def test_monitor_pieces():
    for c in COLOURS:
        for p in PIECES:
            check_tga(os.path.join(ROOT, 'Media', 'Monitor', '%s_%s.tga' % (c, p)))
    check_tga(os.path.join(ROOT, 'Media', 'Monitor', 'led.tga'))
    check_tga(os.path.join(ROOT, 'Media', 'Monitor', 'scanlines.tga'))


def test_console_files():
    art = console_art()
    names = [str(v) for v in art.files.values()]
    assert len(names) >= 20, names
    for c in COLOURS:
        for part in ('deck', 'button_up', 'button_down', 'turbo_off', 'turbo_on', 'port', 'slot', 'display'):
            assert '%s_%s' % (c, part) in names, (c, part)
    for part in ('cart', 'plug_pad', 'plug_gun', 'knob_on', 'knob_off'):
        assert part in names, part
    for n in names:
        im = check_tga(os.path.join(ROOT, 'Media', 'Console', n + '.tga'))
    # every part's design size fits its texture at the art's texel density
    for name, p in art.parts.items():
        tw, th = p.tw, p.th
        assert p.w * art.texel <= tw and p.h * art.texel <= th, (name, p.w, p.h, tw, th)


def test_script_repeatable():
    with tempfile.TemporaryDirectory() as a, tempfile.TemporaryDirectory() as b:
        for d in (a, b):
            subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'build_console_art.py'), d], check=True,
                           capture_output=True)
        cmp = filecmp.dircmp(os.path.join(a, 'Media', 'Console'), os.path.join(b, 'Media', 'Console'))
        assert not cmp.diff_files and not cmp.left_only and not cmp.right_only, cmp.diff_files
        # and matches what's committed
        cmp2 = filecmp.dircmp(os.path.join(a, 'Media', 'Console'), os.path.join(ROOT, 'Media', 'Console'))
        assert not cmp2.diff_files and not cmp2.left_only, ('committed art is stale', cmp2.diff_files, cmp2.left_only)
        assert filecmp.cmp(os.path.join(a, 'UI', 'ConsoleArt.lua'), os.path.join(ROOT, 'UI', 'ConsoleArt.lua'), shallow=False)


if __name__ == '__main__':
    for name, fn in list(globals().items()):
        if name.startswith('test_'):
            fn(); print('ok', name)
    print('ART TESTS PASSED')
