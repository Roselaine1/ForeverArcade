# Screenshots of the TV and console in the mocked client, for checking by eye.
# usage: python3 tests/shots_monitor.py <out folder> [converted games folder]
# The games folder needs one NES and one SNES game (public homebrew), e.g. nes15 and
# PeterLemon's Mode7 Perspective, converted with tests/convert_node.js.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fa_env, wowshot

OUT = sys.argv[1] if len(sys.argv) > 1 else '/tmp/shots'
DATA = sys.argv[2] if len(sys.argv) > 2 else '/tmp/fa_shots_addons'
os.makedirs(OUT, exist_ok=True)


def arcade(pw=1920, ph=1080, db=None):
    L, G, FA, titles = fa_env.load(pw, ph, 1.0, DATA, db=db)
    frame = G.ForeverArcadeFrame
    frame.Show(frame)
    fa_env.tick(G, 0.5, 0.02)
    lib = {b._text: b for b in G.MOCK.frames.values() if b._template == 'UIPanelButtonTemplate' and b._text}
    nes_title = [t for t in titles if 'nes15' in t.lower() or '15' in t][0]
    snes_title = [t for t in titles if t != nes_title][0]
    return L, G, frame, lib, nes_title, snes_title


def crop_to_set(G, frame, im, pad=40):
    M = frame.monitor
    l, b, w, h = G.MOCK.rect(frame)
    ph = int(G.MOCK.screen.ph)
    full = M.isFull()
    if full: return im
    k = float(M.b) * float(frame.GetEffectiveScale(frame)) * ph / 768
    x0 = l - 80 * k - pad; x1 = l + w + 80 * k + pad
    y0 = ph - (b + h) - 80 * k - pad; y1 = ph - b + 220 * k + pad
    return im.crop((max(0, int(x0)), max(0, int(y0)), min(im.width, int(x1)), min(im.height, int(y1))))


def shot(L, G, frame, name):
    im = wowshot.render(L)
    crop_to_set(G, frame, im).convert('RGB').save(os.path.join(OUT, name + '.png'))
    print('wrote', name)


def play(G, lib, title, secs=3.0):
    b = lib[title]; b.Click(b)
    fa_env.tick(G, secs, 1 / 30)


for colour in ('beige', 'charcoal', 'black'):
    L, G, frame, lib, nt, st = arcade(db={'casing': colour})
    shot(L, G, frame, colour + '_no_cartridge')
    play(G, lib, nt)
    shot(L, G, frame, colour + '_nes')
    play(G, lib, st, 4.0)
    shot(L, G, frame, colour + '_snes')

L, G, frame, lib, nt, st = arcade()
b = lib[nt]; b.Click(b)
fa_env.tick(G, 0.36, 0.02)
shot(L, G, frame, 'mid_insert')
fa_env.tick(G, 3.0, 1 / 30)
p2 = frame.console.parts.port2; p2.Click(p2); p2.Click(p2)
fa_env.tick(G, 0.1, 0.05)
shot(L, G, frame, 'light_gun_plugged')

L, G, frame, lib, nt, st = arcade(db={'fullscreen': True})
play(G, lib, nt)
frame.console.flash('SAVED')
shot(L, G, frame, 'full_screen')

L, G, frame, lib, nt, st = arcade(1366, 768)
play(G, lib, nt)
shot(L, G, frame, 'small_screen_768')
