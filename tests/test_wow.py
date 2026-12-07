# End-to-end: load Forever Arcade + converter-made data addons into a mocked WoW client,
# pick a game in the library UI, run it through the real OnUpdate loop, then rebuild the
# picture from the mock textures and compare it with the emulator's own framebuffer.
import sys, os, re, glob, time, numpy as np
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(HERE, '..')  # the addon is the repo root
DATA = sys.argv[1] if len(sys.argv) > 1 else '/tmp/fa_addons'
L = lua51.LuaRuntime(unpack_returned_tuples=True)
L.execute(open(os.path.join(HERE, 'wowmock.lua')).read())
G = L.globals()
FA = L.eval('{}')
loader = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
toc = open(os.path.join(ADDON, 'ForeverArcade.toc')).read()
for line in toc.splitlines():
    line = line.strip()
    if line and not line.startswith('#'):
        loader(open(os.path.join(ADDON, line.replace('\\', '/'))).read(), '@' + line)('ForeverArcade', FA)
# register data addons
games = []
for tocp in sorted(glob.glob(DATA + '/*/*.toc')):
    meta = {}
    for line in open(tocp, encoding='utf-8'):
        m = re.match(r'## ([\w-]+): (.*)', line.strip())
        if m: meta[m.group(1)] = m.group(2)
    folder = os.path.dirname(tocp)
    name = os.path.basename(folder)
    src = open(os.path.join(folder, 'rom.lua'), encoding='utf-8').read()
    ld = loader(src, '@' + name + '/rom.lua')
    entry = L.eval('function(name, meta, ld) local m = {} for k, v in python.iterex(meta.items()) do m[k] = v end; table.insert(MOCK.addons, {name = name, meta = m, load = function() ld(name, {}) end}) end') if False else None
    L.execute('MOCK.addons[#MOCK.addons + 1] = {}')
    a = L.eval('MOCK.addons[#MOCK.addons]')
    a.name = name; a.meta = L.table_from(meta); a.load = ld
    games.append(meta.get('X-FA-Game'))
print('data addons:', games)
G.MOCK.fire('ADDON_LOADED', 'ForeverArcade')
frame = G.ForeverArcadeFrame
frame._shown = False
frame.Show(frame)  # OnShow -> library
chat = lambda: [m for m in G.MOCK.chat.values()]
# find library buttons (UIPanelButtonTemplate children of the scroll list, text = game titles)
btns = {f._text: f for f in G.MOCK.frames.values() if f._template == 'UIPanelButtonTemplate' and f._text}
print('library buttons:', sorted(k for k in btns if k in games))
assert all(g in btns for g in games), 'library is missing games'

R, Gc, B = [np.array([FA.PaletteRGB[k][i] for i in range(64)]) for k in (1, 2, 3)]
def rebuild():
    img = np.zeros((240, 256, 3))
    texs = [t for t in G.MOCK.textures.values() if t._tex and 'masks' in str(t._tex)]
    texs.sort(key=lambda t: t._sub)
    for t in texs:
        if not t._shown or not t._tc or not t._vc: continue
        p = t._points[1]; x0, y = int(p[2]), int(-p[3]); h = int(t._h)
        m = int(round(t._tc[3] * 1024 - 1)) // 4
        col = [t._vc[1], t._vc[2], t._vc[3]]
        for k in range(8):
            if (m >> (7 - k)) & 1:
                img[y:y + h, x0 + k] = col
    return img, len(texs)

def run(title, frames, fast=False, press=None):
    if fast != bool(G.ForeverArcadeDB.fast):
        fb_ = [f for f in G.MOCK.frames.values() if f._text in ('Fast', 'Full')][0]; fb_.Click(fb_)
    btns[title].Click(btns[title])
    onupdate = frame._scripts.OnUpdate
    t0 = time.time(); calls0 = G.MOCK.calls
    for i in range(frames):
        if press and i in press:
            k, down = press[i]
            frame._scripts['OnKeyDown' if down else 'OnKeyUp'](frame, k)
        G.MOCK.now = G.MOCK.now + 1 / 60.0988
        onupdate(frame, 1 / 60.0988 + 1e-9)
    dt = time.time() - t0
    nes = None
    fb = L.eval('function() local t = {} local fb = select(2, ...) end') if False else None
    fbs = L.eval('''function(FA) return nil end''')
    return dt, G.MOCK.calls - calls0

# grab the running machine via a debug hook: the PPU fb is reachable through the screen draw
captured = {}
orig_new = FA.NewNES
def wrapped(bytes_, n):
    r = orig_new(bytes_, n)
    captured['nes'] = r[0] if isinstance(r, tuple) else r
    return r
FA.NewNES = wrapped
orig_snes = FA.NewSNES
def wrapped_snes(rom):
    r = orig_snes(rom)
    captured['snes'] = r[0] if isinstance(r, tuple) else r
    return r
FA.NewSNES = wrapped_snes

for title, frames, fast in [('high-hopes', 240, False), ('spritecans', 200, False), ('scroll', 200, True),
                            ('quantum disco brothers by wAMMA', 240, False)]:
    if title not in btns: print('skip', title); continue
    dt, calls = run(title, frames, fast)
    nes = captured['nes']
    fb = nes.ppu.fb
    idx = np.array([fb[i] for i in range(61440)]).reshape(240, 256)
    want = np.stack([R[idx], Gc[idx], B[idx]], 2)
    img, ntex = rebuild()
    if fast:
        want = want[0::2]; img = img[0::2]
    diff = np.abs(img - want).sum(2) > 1e-6
    print('%-34s fast=%-5s textures=%5d  ui calls/frame=%6.0f  wall %.1f fps  mismatched px=%d'
          % (title, fast, ntex, calls / frames, frames / dt, diff.sum()))
    assert diff.sum() == 0, 'screen does not match framebuffer'
# ---- SNES games: picture through the real UI must equal the machine's 15-bit framebuffer
L5 = np.arange(32) / 31.0
snes_titles = [('StarWars', 300, False), ('WaveHDMA', 200, True), ('HiColor575Myst', 150, False), ('hdr test', 90, False)]
for title, frames, fast in snes_titles:
    if title not in btns: print('skip', title); continue
    tag = [c for c in G.MOCK.frames.values()] # library tags are font strings on the buttons
    dt, calls = run(title, frames, fast)
    sn = captured['snes']
    h = int(sn.height())
    fbv = np.array([max(sn.fb[i], 0) for i in range(256 * h)]).reshape(h, 256)
    want = np.stack([L5[fbv & 31], L5[(fbv >> 5) & 31], L5[(fbv >> 10) & 31]], 2)
    img, ntex = rebuild()
    yoff = (240 - h) // 2
    img = img[yoff:yoff + h]
    if fast:
        want = want[0::2]; img = img[0::2]
    diff = np.abs(img - want).sum(2) > 1e-6
    print('SNES %-29s fast=%-5s textures=%5d  ui calls/frame=%6.0f  wall %.1f fps  mismatched px=%d'
          % (title, fast, ntex, calls / frames, frames / dt, diff.sum()))
    assert diff.sum() == 0, 'SNES screen does not match framebuffer'
    assert 'SNES' in str(G.ForeverArcadeFrame.TitleText._text) or title in str(G.ForeverArcadeFrame.TitleText._text)
assert any('no sound pack yet' in str(m) for m in chat()), 'SNES start should mention the sound pack'
# SNES controls: keyboard X -> A, J -> B, Q/E -> L/R; gamepad PAD3 -> Y, PADLSHOULDER -> L; stick -> d-pad
holder0 = [f for f in G.MOCK.frames.values() if f._kind == 'Button' and f._scripts.OnClick and not f._text and not f._name and not f._template][0]
holder0.Click(holder0)
sn = captured['snes']
sseen = {}
orig_sset = sn.setButtons
def sspy(b1, b2=0):
    sseen['b'] = (b1, b2); return orig_sset(b1, b2)
sn.setButtons = sspy
SB = FA.SBTN
for k in ('X', 'J', 'Q', 'E'): frame._scripts.OnKeyDown(frame, k)
G.MOCK.now = G.MOCK.now + 0.02; frame._scripts.OnUpdate(frame, 0.02)
assert sseen['b'][0] == SB.A + SB.B + SB.L + SB.R, 'SNES keys: got %s' % (sseen['b'],)
for k in ('X', 'J', 'Q', 'E'): frame._scripts.OnKeyUp(frame, k)
frame._scripts.OnGamePadButtonDown(frame, 'PAD3'); frame._scripts.OnGamePadButtonDown(frame, 'PADLSHOULDER')
G.MOCK.stick = L.eval('{x = 0, y = 0.9}')
G.MOCK.now = G.MOCK.now + 0.02; frame._scripts.OnUpdate(frame, 0.02)
assert sseen['b'][0] == SB.Y + SB.L + SB.UP, 'SNES pad: got %s' % (sseen['b'],)
frame._scripts.OnGamePadButtonUp(frame, 'PAD3'); frame._scripts.OnGamePadButtonUp(frame, 'PADLSHOULDER'); G.MOCK.stick = None
frame._scripts.OnKeyDown(frame, 'ESCAPE')
# SNES save state round trip through SavedVariables-style packing
sb = [f for f in G.MOCK.frames.values() if f._text == 'Save'][0]
lb = [f for f in G.MOCK.frames.values() if f._text == 'Load'][0]
sb.Click(sb)
w_before = [sn.wram[i] for i in range(0, 131072, 97)]
v_before = [sn.ppu.vram[i] for i in range(0, 65536, 61)]
for i in range(40): G.MOCK.now = G.MOCK.now + 1 / 60; frame._scripts.OnUpdate(frame, 1 / 60)
lb.Click(lb)
assert [sn.wram[i] for i in range(0, 131072, 97)] == w_before, 'SNES load state did not restore WRAM'
assert [sn.ppu.vram[i] for i in range(0, 65536, 61)] == v_before, 'SNES load state did not restore VRAM'
for i in range(10): G.MOCK.now = G.MOCK.now + 1 / 60; frame._scripts.OnUpdate(frame, 1 / 60)
print('SNES controls and save state ok')
# SNES battery RAM: pretend the cartridge has 8 bytes of battery RAM and check it is stored as hex on pause
sn.battery = True; sn.sramSize = 8
for i in range(8): sn.sram[i] = i * 17
sn.sramDirty = True
pb = [f for f in G.MOCK.frames.values() if f._text in ('Pause', 'Resume')][0]
pb.Click(pb)
cur_id = [k for k in G.ForeverArcadeDB.states.keys()][-1]
stored = [v for v in G.ForeverArcadeDB.sram.values()]
assert '0011223344556677' in stored, 'SNES battery RAM not saved: %s' % stored
pb.Click(pb)
print('SNES battery save ok')

# sound: tones requested must exist on disk, and pause must stop them
paths = [str(x) for x in G.MOCK.sounds.values()]
assert paths, 'no sounds were played'
missing = [x for x in set(paths) if not os.path.exists(os.path.join(ADDON, 'Media', 'Sound', x.split('\\')[-1]))]
assert not missing, 'missing tone files: %s' % missing[:5]
print('sound: %d tone starts, %d distinct tones, %d stops, all files present' % (len(paths), len(set(paths)), G.MOCK.stops))
run('spritecans', 30, False)  # back to an NES game for the NES control tests
# controls: grab keyboard, press START via mapped key, ensure buttons reach the machine
holder = [f for f in G.MOCK.frames.values() if f._kind == 'Button' and f._scripts.OnClick and not f._text and not f._name and not f._template][0]
holder.Click(holder)
assert frame._kb, 'keyboard not captured after clicking the screen'
frame._scripts.OnKeyDown(frame, 'ENTER'); 
assert frame._prop is False, 'mapped key should not propagate'
frame._scripts.OnKeyDown(frame, 'M')
assert frame._prop is True, 'unmapped key should propagate to WoW'
frame._scripts.OnKeyDown(frame, 'ESCAPE')
assert not frame._kb, 'Esc should release keyboard'
# save state round trip
savebtn = [f for f in G.MOCK.frames.values() if f._text == 'Save'][0]
loadbtn = [f for f in G.MOCK.frames.values() if f._text == 'Load'][0]
nes = captured['nes']
savebtn.Click(savebtn)
ram_before = [nes.ram[i] for i in range(2048)]
for i in range(30): frame._scripts.OnUpdate(frame, 1 / 60)
loadbtn.Click(loadbtn)
assert [nes.ram[i] for i in range(2048)] == ram_before, 'load state did not restore RAM'
st = G.ForeverArcadeDB.states
print('save state ok; stored keys:', list(st.keys()))
# gamepad: capture enables pad buttons; PAD2 -> NES A, stick -> d-pad
holder.Click(holder)
assert frame._pad, 'gamepad buttons should be captured with the screen'
setb = []
nes = captured['nes']
orig_set = nes.setButtons
seen = {}
def spy(b1, b2=0):
    seen['b'] = (b1, b2); return orig_set(b1, b2)
nes.setButtons = spy
frame._scripts.OnGamePadButtonDown(frame, 'PAD2')
G.MOCK.stick = L.eval('{x = 0.9, y = 0}')
G.MOCK.now = G.MOCK.now + 0.02
frame._scripts.OnUpdate(frame, 0.02)
assert seen['b'][0] == 1 + 128, 'pad A + stick right expected, got %s' % (seen['b'],)
frame._scripts.OnGamePadButtonUp(frame, 'PAD2'); G.MOCK.stick = None
# two players: arrows go to player 2, WASD stays player 1
btn2p = [f for f in G.MOCK.frames.values() if f._text == '2P'][0]; btn2p.Click(btn2p)
frame._scripts.OnKeyDown(frame, 'UP'); frame._scripts.OnKeyDown(frame, 'W')
G.MOCK.now = G.MOCK.now + 0.02; frame._scripts.OnUpdate(frame, 0.02)
assert seen['b'] == (16, 16), 'P1 W -> UP, P2 arrow -> UP expected, got %s' % (seen['b'],)
frame._scripts.OnKeyUp(frame, 'UP'); frame._scripts.OnKeyUp(frame, 'W')
# zapper: aim inside the screen and click
zap = [f for f in G.MOCK.frames.values() if f._text in ('Zapper',)][0]; zap.Click(zap)
assert nes.zapper.on
# aim at the middle of game pixel (50, 40), in physical pixels from the screen's real position
scr_tex = [t for t in G.MOCK.textures.values() if t._tex and 'masks' in str(t._tex)][0]._parent
sl, sb, sw, sh = G.MOCK.rect(scr_tex)
G.MOCK.setCursorPhysical(sl + (50.5 / 256) * sw, sb + sh - (40.5 / 240) * sh)
holder._scripts.OnMouseDown(holder)
G.MOCK.now = G.MOCK.now + 0.02; frame._scripts.OnUpdate(frame, 0.02)
assert nes.zapper.trigger and nes.zapper.x == 50 and nes.zapper.y == 40, (nes.zapper.trigger, nes.zapper.x, nes.zapper.y)
holder._scripts.OnMouseUp(holder); assert not nes.zapper.trigger
print('gamepad, 2P and zapper UI ok')
G.SlashCmdList.FOREVERARCADE('gamepad'); assert G.MOCK.cvars.GamePadEnable == '1'
# combat releases keyboard
frame._scripts.OnKeyDown(frame, 'ESCAPE'); holder.Click(holder); G.MOCK.combat = True; G.MOCK.fire('PLAYER_REGEN_DISABLED'); assert not frame._kb
G.MOCK.combat = False
print('chat:', chat()[-3:])
print('ALL WOW MOCK TESTS PASSED')
