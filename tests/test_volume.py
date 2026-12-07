# Volume control: WoW has no per-sound volume, so Forever Arcade plays on a channel of its own
# (Ambience) and, while the TV is open, sets that channel to the arcade's volume knob; your own
# settings come back when it closes, at logout, or at the next login after a crash.
import os, sys, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fa_env

DATA = '/tmp/fa_addons'


def arcade(db=None, cvars=None):
    L, G, FA, titles = fa_env.load(1920, 1080, 1.0, DATA, db=db)
    for k, v in (cvars or {'Sound_AmbienceVolume': '0.6', 'Sound_EnableAmbience': '0'}).items():
        G.MOCK.cvars[k] = v
    frame = G.ForeverArcadeFrame
    return L, G, FA, frame, Lib(G)


class Lib:
    # library buttons exist once the TV has been opened
    def __init__(self, G): self.G = G
    def __getitem__(self, title):
        return {b._text: b for b in self.G.MOCK.frames.values() if b._template == 'UIPanelButtonTemplate' and b._text}[title]


def cv(G, k): return str(G.MOCK.cvars[k])


def open_and_play(G, frame, lib, title='spritecans', secs=2.0):
    G.ForeverArcadeDB.effects = False
    frame.Show(frame)
    b = lib[title]; b.Click(b)
    fa_env.tick(G, secs, 1 / 60)


def test_sounds_use_own_channel():
    L, G, FA, frame, lib = arcade()
    open_and_play(G, frame, lib, 'quantum disco brothers by wAMMA', 3.0)
    chans = set(str(c) for c in G.MOCK.soundChannels.values())
    assert chans == {'Ambience'}, chans


def test_channel_follows_knob_while_open():
    L, G, FA, frame, lib = arcade(db={'volume': 0.6})
    open_and_play(G, frame, lib)
    assert cv(G, 'Sound_AmbienceVolume') == '0.60' and cv(G, 'Sound_EnableAmbience') == '1'
    frame.Hide(frame)
    assert cv(G, 'Sound_AmbienceVolume') == '0.6' and cv(G, 'Sound_EnableAmbience') == '0', 'own settings come back'
    frame.Show(frame)
    assert cv(G, 'Sound_AmbienceVolume') == '0.60'
    G.MOCK.fire('PLAYER_LOGOUT')
    assert cv(G, 'Sound_AmbienceVolume') == '0.6' and cv(G, 'Sound_EnableAmbience') == '0'


def test_crash_recovery_restores_at_login():
    saved = {'Sound_AmbienceVolume': '0.35', 'Sound_EnableAmbience': '1'}
    L, G, FA, frame, lib = arcade(db={'savedCV': saved}, cvars={'Sound_AmbienceVolume': '0.9', 'Sound_EnableAmbience': '1'})
    # the addon already loaded in arcade(): it must have put the saved values back
    L2, G2, FA2, titles = fa_env.load(1920, 1080, 1.0, DATA, db={'savedCV': saved})
    assert str(G2.MOCK.cvars.Sound_AmbienceVolume) in ('0.35',), G2.MOCK.cvars.Sound_AmbienceVolume
    assert G2.ForeverArcadeDB.savedCV is None


def knob_rot(frame):
    return float(frame.monitor.parts.knobTex._rot or 0)


def test_wheel_turns_knob():
    L, G, FA, frame, lib = arcade(db={'volume': 0.8})
    open_and_play(G, frame, lib)
    k = frame.monitor.parts.knob
    r0 = knob_rot(frame)
    k._scripts.OnMouseWheel(k, 1)
    assert abs(float(G.ForeverArcadeDB.volume) - 0.85) < 1e-9
    assert cv(G, 'Sound_AmbienceVolume') == '0.85'
    assert str(frame.console.parts.displayText._text) == 'VOLUME 85%'
    assert knob_rot(frame) < r0, 'turning up turns the pointer clockwise'
    for _ in range(10): k._scripts.OnMouseWheel(k, 1)
    assert float(G.ForeverArcadeDB.volume) == 1.0
    for _ in range(30): k._scripts.OnMouseWheel(k, -1)
    assert float(G.ForeverArcadeDB.volume) == 0.0 and cv(G, 'Sound_EnableAmbience') == '0'
    assert abs(knob_rot(frame) - math.radians(135)) < 1e-6, knob_rot(frame)


def test_drag_turns_click_mutes():
    L, G, FA, frame, lib = arcade(db={'volume': 0.5})
    open_and_play(G, frame, lib)
    k = frame.monitor.parts.knob
    l, b, w, h = G.MOCK.rect(k)
    G.MOCK.setCursorPhysical(l + w / 2, b + h / 2)
    k._scripts.OnMouseDown(k, 'LeftButton')
    G.MOCK.setCursorPhysical(l + w / 2, b + h / 2 + 40)      # drag up 40 px
    G.MOCK.tick(0.02)
    k._scripts.OnMouseUp(k, 'LeftButton')
    k.Click(k)                                               # the click after a drag doesn't mute
    v = float(G.ForeverArcadeDB.volume)
    assert v > 0.6 and G.ForeverArcadeDB.sound, (v, G.ForeverArcadeDB.sound)
    # a plain click mutes, and again unmutes
    k._scripts.OnMouseDown(k, 'LeftButton'); k._scripts.OnMouseUp(k, 'LeftButton'); k.Click(k)
    assert not G.ForeverArcadeDB.sound and str(frame.console.parts.displayText._text) == 'SOUND OFF'
    k._scripts.OnMouseDown(k, 'LeftButton'); k._scripts.OnMouseUp(k, 'LeftButton'); k.Click(k)
    assert G.ForeverArcadeDB.sound


def test_slash_and_menu():
    L, G, FA, frame, lib = arcade()
    open_and_play(G, frame, lib)
    G.SlashCmdList.FOREVERARCADE('volume 40')
    assert abs(float(G.ForeverArcadeDB.volume) - 0.4) < 1e-9 and cv(G, 'Sound_AmbienceVolume') == '0.40'
    names = [str(e.text) for e in FA.MenuEntries().values() if e.text]
    for want in ('Volume 25%', 'Volume 50%', 'Volume 75%', 'Volume 100%', 'Mute'):
        assert want in names, (want, names)
    by = {str(e.text): e for e in FA.MenuEntries().values() if e.text}
    by['Volume 75%'].fn()
    assert abs(float(G.ForeverArcadeDB.volume) - 0.75) < 1e-9


def test_clunk_uses_channel():
    L, G, FA, frame, lib = arcade()
    frame.Show(frame)
    b = lib['spritecans']; b.Click(b)
    fa_env.tick(G, 1.0, 0.02)
    assert [str(c) for c in G.MOCK.uisoundChannels.values()] == ['Ambience'], list(G.MOCK.uisoundChannels.values())


if __name__ == '__main__':
    for name, fn in list(globals().items()):
        if name.startswith('test_'):
            fn(); print('ok', name)
    print('VOLUME TESTS PASSED')
