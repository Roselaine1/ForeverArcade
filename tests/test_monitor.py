# The TV (UI/Monitor.lua) and the console (UI/Console.lua) in the mocked client:
# whole-pixel scaling at common screen sizes, everything on screen, power, full screen.
import os, sys, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fa_env

SCREENS = [(1366, 768, 1.0), (1920, 1080, 1.0), (2560, 1440, 1.0), (3840, 2160, 1.0), (1920, 1080, 0.64), (2560, 1440, 0.8)]
CONSOLE_BELOW = 103 - 104 + 92 + 8   # deck below the chin, in design units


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
    assert abs(float(M.parts.knobTex._rot) - math.radians(135)) < 1e-9, 'muted: pointer at the bottom left'
    M.setKnob(True, 1.0)
    assert abs(float(M.parts.knobTex._rot) + math.radians(135)) < 1e-9, 'full: pointer at the bottom right'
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


# ---------------------------------------------------------------- the console (UI/Console.lua)
MAKE_TVC = '''function(FA, db)
  local main = CreateFrame("Frame", "TestTV", UIParent)
  main:SetSize(256, 240); main:SetPoint("CENTER")
  local scr = CreateFrame("Frame", nil, main); scr:SetAllPoints(main)
  local A = FA.CONSOLE_ART
  local M = FA.NewMonitor(main, { db = db, extraBottom = A.below - FA.BEZEL.chin + A.deckH + A.shadow, minWidth = 660 })
  local C = FA.NewConsole(main, M, db)
  local log = {}
  for _, k in ipairs({ "games", "reset", "pause", "save", "load", "turbo", "port2" }) do
    C.on[k] = function() log[k] = (log[k] or 0) + 1 end
  end
  M.apply()
  return main, scr, M, C, log
end'''


def tvc(pw=1920, ph=1080, ui=1.0, db=None):
    L, G, FA, _ = fa_env.load(pw, ph, ui)
    db = L.table_from(db or {})
    main, scr, M, C, log = L.eval(MAKE_TVC)(FA, db)
    return L, G, FA, main, scr, M, C, log, db


def inside(a, b, eps=0.51):
    return a[0] >= b[0] - eps and a[1] >= b[1] - eps and a[0] + a[2] <= b[0] + b[2] + eps and a[1] + a[3] <= b[1] + b[3] + eps


def overlap(a, b):
    return a[0] < b[0] + b[2] - 0.5 and b[0] < a[0] + a[2] - 0.5 and a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5


def test_parts_inside_deck():
    for pw, ph, ui in SCREENS:
        L, G, FA, main, scr, M, C, log, db = tvc(pw, ph, ui)
        deck = G.MOCK.rect(C.parts.deck)
        names = ['slot', 'display', 'reset', 'pause', 'save', 'load', 'turbo', 'port1', 'port2', 'badge']
        rects = {k: G.MOCK.rect(C.parts[k]) for k in names}
        for k, r in rects.items():
            assert r is not None and inside(r, deck), (pw, ph, ui, k, r, deck)
        for i, a in enumerate(names):
            for b_ in names[i + 1:]:
                assert not overlap(rects[a], rects[b_]), (pw, ph, ui, a, b_, rects[a], rects[b_])
        # the whole set is on screen
        assert deck[1] >= -1 and deck[0] >= 0 and deck[0] + deck[2] <= pw, (pw, ph, ui, deck)


def test_buttons_call_actions():
    L, G, FA, main, scr, M, C, log, db = tvc()
    for k, act in [('slot', 'games'), ('reset', 'reset'), ('pause', 'pause'), ('save', 'save'), ('load', 'load'),
                   ('turbo', 'turbo'), ('port2', 'port2')]:
        b = C.parts[k]; b.Click(b)
        assert log[act] == 1, (k, act)


def cart_top(G, C):
    l, b, w, h = G.MOCK.rect(C.parts.cart)
    return b + h


def deck_top(G, C):
    l, b, w, h = G.MOCK.rect(C.parts.deck)
    return b + h


def test_insert_timeline():
    L, G, FA, main, scr, M, C, log, db = tvc()
    landed = []
    base_deck = deck_top(G, C)
    C.insert('NES 15', lambda: landed.append(float(G.MOCK.now)))
    t0 = float(G.MOCK.now)
    tops, dips = [], []
    for i in range(40):
        G.MOCK.tick(0.02)
        tops.append(cart_top(G, C) - deck_top(G, C)); dips.append(round(base_deck - deck_top(G, C), 6))
    assert len(landed) == 1 and abs(landed[0] - t0 - 0.58) <= 0.04, (landed, t0)
    assert all(b <= a + 1e-6 for a, b in zip(tops, tops[1:])), 'cartridge should only move down into the console'
    assert max(dips) == 1 and dips[-1] == 0, (max(dips), dips[-1])
    # at rest the cartridge sticks out 62 design units above the deck
    want = 62 * float(M.b) * float(main.GetEffectiveScale(main)) * 1080 / 768
    assert abs(tops[-1] - want) < 1.5, (tops[-1], want)
    assert C.cartTitle() == 'NES 15' and C.parts.cartLabel._text == 'NES 15'


def test_eject_then_insert():
    L, G, FA, main, scr, M, C, log, db = tvc()
    C.setCart('A')
    gone = []
    C.eject(lambda: (gone.append(1), C.insert('B', None)))
    fa_env.tick(G, 1.2, 0.02)
    assert gone == [1] and C.cartTitle() == 'B' and not C.animating()


def test_effects_off():
    L, G, FA, main, scr, M, C, log, db = tvc(db={'effects': False})
    landed = []
    C.insert('X', lambda: landed.append(1))
    assert landed == [1] and not C.animating() and C.cartTitle() == 'X'


def test_flash():
    L, G, FA, main, scr, M, C, log, db = tvc()
    C.setDisplay('PLAY 100%')
    C.flash('SAVED')
    assert C.parts.displayText._text == 'SAVED'
    fa_env.tick(G, 2.6, 0.05)
    assert C.parts.displayText._text == 'PLAY 100%'


def test_flash_full_screen_goes_on_screen():
    L, G, FA, main, scr, M, C, log, db = tvc()
    M.setFullscreen(True)
    assert not C.parts.deck.IsVisible(C.parts.deck)
    C.flash('LOADED')
    assert C.parts.osd.IsVisible(C.parts.osd) and C.parts.osd._text == 'LOADED'
    fa_env.tick(G, 2.6, 0.05)
    assert not C.parts.osd.IsVisible(C.parts.osd)


def test_badge_turbo_ports_pause():
    L, G, FA, main, scr, M, C, log, db = tvc()
    C.setBadge('SNES'); assert C.parts.badge._text == 'SNES'
    C.setBadge(None); assert (C.parts.badge._text or '') == ''
    C.setTurbo(True); assert 'turbo_on' in str(C.parts.turboTex._tex)
    C.setPort2('gun'); assert 'plug_gun' in str(C.parts.plug2._tex) and C.parts.plug2.IsVisible(C.parts.plug2)
    C.setPort2('empty'); assert not C.parts.plug2.IsVisible(C.parts.plug2)
    C.setPaused(True); assert 'button_down' in str(C.parts.pauseTex._tex)
    db.casing = 'black'; M.apply()
    assert 'black_deck' in str(C.parts.deckTex[1]._tex)


# ---------------------------------------------------------------- the whole addon (UI/Main.lua)
DATA = '/tmp/fa_addons'


def arcade(pw=1920, ph=1080, ui=1.0, db=None):
    L, G, FA, titles = fa_env.load(pw, ph, ui, DATA, db=db)
    made = []
    orig = FA.NewNES

    def spy_new(bytes_, n):
        r = orig(bytes_, n)
        m = r[0] if isinstance(r, tuple) else r
        rec = {'m': m, 'frames': 0}
        f0 = m.frame

        def frame(render):
            rec['frames'] += 1
            return f0(render)
        m.frame = frame
        made.append(rec)
        return r
    FA.NewNES = spy_new
    frame = G.ForeverArcadeFrame
    frame.Show(frame)
    lib = {b._text: b for b in G.MOCK.frames.values() if b._template == 'UIPanelButtonTemplate' and b._text}
    return L, G, FA, frame, lib, made


def pick(lib, title):
    b = lib[title]; b.Click(b)


def test_fast_repick():
    L, G, FA, frame, lib, made = arcade()
    pick(lib, 'high-hopes')
    fa_env.tick(G, 0.2, 0.02)
    pick(lib, 'spritecans')
    fa_env.tick(G, 2.0, 0.02)
    assert len(made) == 2, len(made)
    assert made[0]['frames'] == 0, 'the first pick must never run'
    assert made[1]['frames'] > 0, 'the last pick runs'
    C = frame.console
    assert C.cartTitle() == 'spritecans' and str(C.parts.badge._text) == 'NES'


def test_combat_during_insert():
    L, G, FA, frame, lib, made = arcade()
    pick(lib, 'spritecans')
    fa_env.tick(G, 0.2, 0.02)
    G.MOCK.combat = True; G.MOCK.fire('PLAYER_REGEN_DISABLED')
    fa_env.tick(G, 2.0, 0.02)
    assert not frame._kb and made[-1]['frames'] > 0
    G.MOCK.combat = False


def test_effects_toggle_mid_insert():
    L, G, FA, frame, lib, made = arcade()
    pick(lib, 'spritecans')
    fa_env.tick(G, 0.1, 0.02)
    G.ForeverArcadeDB.effects = False
    fa_env.tick(G, 0.1, 0.02)
    assert not frame.console.animating() and made[-1]['frames'] > 0


def test_full_screen_mid_insert():
    L, G, FA, frame, lib, made = arcade()
    pick(lib, 'spritecans')
    fa_env.tick(G, 0.1, 0.02)
    frame.monitor.setFullscreen(True)       # hides the console while the cartridge is moving
    fa_env.tick(G, 1.0, 0.02)
    assert made and made[-1]['frames'] > 0, 'the game must start even though the console is hidden'
    frame.monitor.setFullscreen(False)
    C = frame.console
    assert not C.animating() and C.cartTitle() == 'spritecans'


def start_instant(L, G, frame, lib, title):
    G.ForeverArcadeDB.effects = False
    pick(lib, title)
    fa_env.tick(G, 0.1, 0.02)


def test_zapper_aim():
    for scale, full in [(2, False), (3, False), (4, False), ('auto', True)]:
        L, G, FA, frame, lib, made = arcade(db={'pixelScale': scale, 'fullscreen': full or None, 'effects': False})
        start_instant(L, G, frame, lib, 'spritecans')
        p2 = frame.console.parts.port2
        p2.Click(p2); p2.Click(p2)            # empty -> second controller -> light gun
        nes = made[-1]['m']
        assert nes.zapper.on, scale
        holder = frame.screenHolder
        sl, sb, sw, sh = G.MOCK.rect(holder)
        n = sw / 256
        assert abs(n - round(n)) < 1e-9, n
        G.MOCK.setCursorPhysical(sl + 50.5 * n, sb + sh - 40.5 * n)
        holder._scripts.OnMouseDown(holder, 'LeftButton')
        G.MOCK.tick(0.02)
        assert nes.zapper.trigger and (nes.zapper.x, nes.zapper.y) == (50, 40), (scale, full, nes.zapper.x, nes.zapper.y)
        holder._scripts.OnMouseUp(holder, 'LeftButton')


def test_hotkeys():
    L, G, FA, frame, lib, made = arcade(db={'effects': False})
    start_instant(L, G, frame, lib, 'spritecans')
    C, M = frame.console, frame.monitor
    frame.screenHolder.Click(frame.screenHolder)
    assert frame._kb
    frame._scripts.OnKeyDown(frame, 'F9')
    assert str(C.parts.displayText._text) == 'NO SAVE YET' and frame._prop is False
    frame._scripts.OnKeyDown(frame, 'F5')
    assert str(C.parts.displayText._text) == 'SAVED' and frame._prop is False
    frame._scripts.OnKeyDown(frame, 'F9')
    assert str(C.parts.displayText._text) == 'LOADED'
    frame._scripts.OnKeyDown(frame, 'F11')
    assert M.isFull()
    frame._scripts.OnKeyDown(frame, 'F11')
    assert not M.isFull()


def test_menu_entries():
    L, G, FA, frame, lib, made = arcade(db={'effects': False})
    start_instant(L, G, frame, lib, 'spritecans')
    entries = FA.MenuEntries()
    names = [str(e.text) for e in entries.values() if e.text]
    for want in ('Beige', 'Charcoal', 'Black', 'Off', 'Scanlines', 'Effects', 'Full Screen', 'Two Players', 'Light Gun',
                 'Drums', 'Show Controls', 'Hide Minimap Button'):
        assert want in names, (want, names)
    for e in entries.values():
        if e.fn and str(e.text) not in ('Hide Minimap Button',):
            e.fn()
    by = {str(e.text): e for e in entries.values() if e.text}
    if frame.monitor.isFull(): by['Full Screen'].fn()     # the loop above switched it on
    by['Charcoal'].fn()
    M, C = frame.monitor, frame.console
    assert all('charcoal_' in str(t._tex) for t in M.parts.casing.values() if t.IsVisible(t))
    assert 'charcoal_deck' in str(C.parts.deckTex[1]._tex)
    # the plain fallback list opens and lists the entries
    FA.OpenMenu(frame, entries)
    assert G.ForeverArcadeMenu.IsShown(G.ForeverArcadeMenu)


def test_library_text_normal_size():
    L, G, FA, frame, lib, made = arcade()
    b = lib['spritecans']
    assert abs(float(b.GetEffectiveScale(b)) - 1.0) < 1e-9, b.GetEffectiveScale(b)


if __name__ == '__main__':
    for name, fn in list(globals().items()):
        if name.startswith('test_'):
            fn(); print('ok', name)
    print('MONITOR TESTS PASSED')
