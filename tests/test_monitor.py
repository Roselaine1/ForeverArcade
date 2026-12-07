# The TV (UI/Monitor.lua) and the console (UI/Console.lua) in the mocked client:
# whole-pixel scaling at common screen sizes, everything on screen, power, full screen.
import os, sys, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fa_env

SCREENS = [(1366, 768, 1.0), (1920, 1080, 1.0), (2560, 1440, 1.0), (3840, 2160, 1.0), (1920, 1080, 0.64), (2560, 1440, 0.8)]
CONSOLE_BELOW = 112 - 104 + 92 + 8   # deck below the chin, in design units


def tv(pw, ph, ui, db=None):
    L, G, FA, _ = fa_env.load(pw, ph, ui)
    make = L.eval('''function(FA, db)
      local main = CreateFrame("Frame", "TestTV", UIParent)
      main:SetSize(256, 240); main:SetPoint("CENTER")
      local scr = CreateFrame("Frame", nil, main); scr:SetAllPoints(main)
      local log = {}
      local M = FA.NewMonitor(main, { db = db, extraBottom = %d, minWidth = 660,
        onPower = function() log.power = (log.power or 0) + 1 end,
        onKnob = function() log.knob = (log.knob or 0) + 1 end,
        onMenu = function() log.menu = (log.menu or 0) + 1 end })
      return main, scr, M, log
    end''' % CONSOLE_BELOW)
    db = L.table_from(db or {})
    main, scr, M, log = make(FA, db)
    M.apply()
    return L, G, FA, main, scr, M, log, db


def casing_rects(G, M):
    out = []
    for t in M.parts.casing.values():
        if t.IsVisible(t):
            r = G.MOCK.rect(t)
            if r: out.append(r)
    return out


def test_whole_scale():
    for pw, ph, ui in SCREENS:
        L, G, FA, main, scr, M, log, db = tv(pw, ph, ui)
        n = M.n
        l, b, w, h = G.MOCK.rect(scr)
        assert abs(w - 256 * n) < 1e-6 and abs(h - 240 * n) < 1e-6, (pw, ph, ui, n, w, h)
        assert abs(l - round(l)) < 1e-6 and abs(b + h - round(b + h)) < 1e-6, (pw, ph, ui, l, b + h)


def test_auto_size():
    want = {(1366, 768): 2, (1920, 1080): 3, (2560, 1440): 4, (3840, 2160): 6}
    for pw, ph, ui in SCREENS:
        L, G, FA, main, scr, M, log, db = tv(pw, ph, ui)
        assert M.n == want[(pw, ph)], (pw, ph, ui, M.n)


def test_fits_on_screen():
    for pw, ph, ui in SCREENS:
        L, G, FA, main, scr, M, log, db = tv(pw, ph, ui)
        rs = casing_rects(G, M)
        assert len(rs) >= 9
        l = min(r[0] for r in rs); b = min(r[1] for r in rs)
        r_ = max(r[0] + r[2] for r in rs); t = max(r[1] + r[3] for r in rs)
        # the console stands below the chin: leave its room too
        below = CONSOLE_BELOW * M.b * float(main.GetEffectiveScale(main)) * ph / 768
        assert l >= 0 and r_ <= pw and t <= ph and b - below >= -1, (pw, ph, ui, l, b, r_, t, below)


def test_casing_shrinks_when_small():
    L, G, FA, main, scr, M, log, db = tv(1366, 768, 1.0, {'pixelScale': 1})
    assert M.n == 1
    # design units per screen width must leave the console its 660 units
    assert 256 / M.b >= 660 - 1e-6, 256 / M.b


def test_pixel_scale_setting():
    L, G, FA, main, scr, M, log, db = tv(1920, 1080, 1.0, {'pixelScale': 2})
    assert M.n == 2
    db.pixelScale = 'auto'; M.apply()
    assert M.n == 3


def test_fullscreen():
    L, G, FA, main, scr, M, log, db = tv(1920, 1080, 1.0)
    before = G.MOCK.rect(scr)
    M.setFullscreen(True)
    assert M.isFull()
    l, b, w, h = G.MOCK.rect(scr)
    assert M.n == 4 and abs(w - 1024) < 1e-6, (M.n, w)
    assert abs((l + w / 2) - 960) <= 1 and abs((b + h / 2) - 540) <= 1, (l, b)
    assert not any(t.IsVisible(t) for t in M.parts.casing.values())
    assert M.parts.backdrop.IsVisible(M.parts.backdrop)
    M.setFullscreen(False)
    after = G.MOCK.rect(scr)
    for x, y in zip(before, after): assert abs(x - y) < 1e-6, (before, after)
    assert any(t.IsVisible(t) for t in M.parts.casing.values())


def test_power():
    L, G, FA, main, scr, M, log, db = tv(1920, 1080, 1.0)
    p = M.parts.power
    p.Click(p)
    assert M.busy() and M.led == 'off'
    fa_env.tick(G, 0.6)
    assert not main.IsShown(main) and log.power == 1 and not M.busy()


def test_power_on_effect():
    L, G, FA, main, scr, M, log, db = tv(1920, 1080, 1.0)
    done = []
    M.crt(False, lambda: done.append(1))
    assert M.busy()
    fa_env.tick(G, 0.5)
    assert done == [1] and not M.busy() and not M.parts.crt.IsShown(M.parts.crt)


def test_led_states():
    L, G, FA, main, scr, M, log, db = tv(1920, 1080, 1.0)
    led = M.parts.led
    M.setLED('play'); g = led._vc
    assert g[2] > 0.9 and g[1] < 0.5
    M.setLED('pause'); a = led._vc
    assert a[1] > 0.9 and 0.5 < a[2] < 0.8


def test_knob_and_colour():
    L, G, FA, main, scr, M, log, db = tv(1920, 1080, 1.0)
    k = M.parts.knob
    k.Click(k)
    assert log.knob == 1
    M.setKnob(False)
    assert 'knob_off' in str(M.parts.knobTex._tex)
    db.casing = 'charcoal'; M.apply()
    assert all('charcoal_' in str(t._tex) for t in M.parts.casing.values() if t.IsVisible(t))
    db.casing = 'off'; M.apply()
    assert not any(t.IsVisible(t) for t in M.parts.casing.values())


def test_grip_snaps():
    L, G, FA, main, scr, M, log, db = tv(1920, 1080, 1.0)
    g = M.parts.grip
    l, b, w, h = G.MOCK.rect(scr)
    g._scripts.OnMouseDown(g, 'LeftButton')
    # drag so the picture would be about 2.4x wide: snaps to 2
    G.MOCK.setCursorPhysical(l + 256 * 2.4, b)
    fa_env.tick(G, 0.05)
    g._scripts.OnMouseUp(g, 'LeftButton')
    assert M.n == 2 and db.pixelScale == 2, (M.n, db.pixelScale)
    l2, b2, w2, h2 = G.MOCK.rect(scr)
    assert abs(l2 - l) <= 2 and abs((b2 + h2) - (b + h)) <= 2, 'top-left corner should stay put'


if __name__ == '__main__':
    for name, fn in list(globals().items()):
        if name.startswith('test_'):
            fn(); print('ok', name)
    print('MONITOR TESTS PASSED')
