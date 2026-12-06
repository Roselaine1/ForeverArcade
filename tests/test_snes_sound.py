# SNES sound, end to end through the real addon code in the mocked WoW client:
#  1. play a game with no sound pack: notes get learned into ForeverArcadeDB.snesNotes
#  2. save ForeverArcadeDB the way WoW writes SavedVariables, run the converter page's pack builder (node)
#  3. play again with the pack installed: every note must play an existing .ogg; write a mixdown WAV
#     of what WoW would have played (for comparing with a reference render of the same music).
# usage: python3 tests/test_snes_sound.py <game data addons dir> "<game title>" <seconds> [out.wav]
import sys, os, re, glob, subprocess, shutil, zipfile, numpy as np
import soundfile as sf
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')  # the addon is the repo root
DATA, TITLE, SECS = sys.argv[1], sys.argv[2], float(sys.argv[3])
OUT_WAV = sys.argv[4] if len(sys.argv) > 4 else '/tmp/fa_mix.wav'
WORK = '/tmp/fa_sound_test'

SER = r'''
local function ser(v, out, ind)
  if type(v) == "table" then
    out[#out + 1] = "{\n"
    local n = #v
    for i = 1, n do out[#out + 1] = ind .. "\t"; ser(v[i], out, ind .. "\t"); out[#out + 1] = ", -- [" .. i .. "]\n" end
    for k, x in pairs(v) do
      if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then
        out[#out + 1] = ind .. "\t[" .. (type(k) == "string" and string.format("%q", k) or tostring(k)) .. "] = "
        ser(x, out, ind .. "\t"); out[#out + 1] = ",\n"
      end
    end
    out[#out + 1] = ind .. "}"
  elseif type(v) == "string" then out[#out + 1] = string.format("%q", v)
  else out[#out + 1] = tostring(v) end
end
return function(name, v) local out = { name, " = " }; ser(v, out, ""); out[#out + 1] = "\n"; return table.concat(out) end
'''

def make_env(addon_dirs, sv_text=None):
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    L.execute(open(os.path.join(HERE, 'wowmock.lua')).read())
    L.execute('''
      MOCK.slog = {}
      local h = 0
      function PlaySoundFile(path, channel) h = h + 1; MOCK.slog[#MOCK.slog + 1] = { MOCK.now, "play", path, h }; return true, h end
      function StopSound(handle, fade) MOCK.slog[#MOCK.slog + 1] = { MOCK.now, "stop", handle, fade or 0 } end
    ''')
    G = L.globals()
    FA = L.eval('{}')
    loader = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
    toc = open(os.path.join(ROOT, 'ForeverArcade.toc')).read()
    for line in toc.splitlines():
        line = line.strip()
        if line and not line.startswith('#'):
            loader(open(os.path.join(ROOT, line.replace('\\', '/'))).read(), '@' + line)('ForeverArcade', FA)
    for d in addon_dirs:
        for tocp in sorted(glob.glob(d + '/*/*.toc')):
            meta, files = {}, []
            for line in open(tocp, encoding='utf-8'):
                line = line.strip()
                m = re.match(r'## ([\w-]+): (.*)', line)
                if m: meta[m.group(1)] = m.group(2)
                elif line and not line.startswith('#'): files.append(line)
            folder = os.path.dirname(tocp); name = os.path.basename(folder)
            chunks = [loader(open(os.path.join(folder, f), encoding='utf-8').read(), '@' + name + '/' + f) for f in files]
            L.execute('MOCK.addons[#MOCK.addons + 1] = {}')
            a = L.eval('MOCK.addons[#MOCK.addons]')
            a.name = name; a.meta = L.table_from(meta)
            a.load = L.eval('function(chunks, n) return function() for i = 1, n do chunks[i]("x", {}) end end end')(L.table_from(chunks), len(chunks))
    if sv_text:
        L.execute(sv_text)
    G.MOCK.fire('ADDON_LOADED', 'ForeverArcade')
    frame = G.ForeverArcadeFrame
    frame._shown = False
    frame.Show(frame)
    return L, G, FA, frame

def play(L, G, frame, secs):
    btns = {f._text: f for f in G.MOCK.frames.values() if f._template == 'UIPanelButtonTemplate' and f._text}
    assert TITLE in btns, 'game not in library: %s' % sorted(btns)
    btns[TITLE].Click(btns[TITLE])
    for i in range(int(secs * 60)):
        G.MOCK.now = G.MOCK.now + 1 / 60
        frame._scripts.OnUpdate(frame, 1 / 60)
    return [m for m in G.MOCK.chat.values()]

# ---- 1. learn
shutil.rmtree(WORK, ignore_errors=True); os.makedirs(WORK + '/packs')
L, G, FA, frame = make_env([DATA])
chat = play(L, G, frame, SECS)
assert any('no sound pack yet' in str(c) for c in chat), chat
db = G.ForeverArcadeDB
notes = {gid: st for gid, st in db.snesNotes.items()}
assert notes, 'nothing learned'
for gid, st in notes.items():
    print('learned', st.title, len(list(st.notes.keys())), 'notes', len(list(st.samples.keys())), 'samples')
frame._scripts.OnHide(frame)
sv = L.execute(SER)('ForeverArcadeDB', db)
open(WORK + '/ForeverArcade.lua', 'w').write(sv)
print('SavedVariables', len(sv) // 1024, 'KB')

# ---- 2. pack
r = subprocess.run(['node', os.path.join(HERE, 'soundpack_node.js'), WORK + '/ForeverArcade.lua', WORK + '/packs.zip'], capture_output=True, text=True)
print(r.stdout.strip()); assert r.returncode == 0, r.stderr
zipfile.ZipFile(WORK + '/packs.zip').extractall(WORK + '/packs')

# ---- 3. play with the pack
L, G, FA, frame = make_env([DATA, WORK + '/packs'], sv)
G.MOCK.now = 0
chat = play(L, G, frame, SECS)
print([str(c) for c in chat if 'sound pack' in str(c)])
assert any('sound pack loaded' in str(c) for c in chat), chat
plays, stops = {}, {}
missing = 0
events = [tuple(e.values()) for e in G.MOCK.slog.values()]
for e in events:
    if e[1] == 'play':
        p = e[2].replace('Interface\\AddOns\\', WORK + '/packs/').replace('\\', '/')
        if not os.path.exists(p): missing += 1
        plays[e[3]] = (e[0], p)
    else:
        if e[2] not in stops: stops[e[2]] = (e[0], e[3])
print('plays', len(plays), 'stops', len(stops), 'missing files', missing)
assert plays and missing == 0
# mixdown at 32 kHz
RATE = 32000
mix = np.zeros(int((SECS + 12) * RATE))
for h, (t, p) in plays.items():
    d, sr = sf.read(p, dtype='float64')
    a = int(t * RATE)
    if h in stops:
        ts, fade = stops[h]
        cut = max(0, int((ts - t) * RATE))
        nf = int(fade / 1000 * RATE)
        d = d[:cut + nf].copy()
        if nf > 0 and len(d) > cut:
            ramp = np.linspace(1, 0, nf)[:len(d) - cut]
            d[cut:cut + len(ramp)] *= ramp
    mix[a:a + len(d)] += d[:len(mix) - a]
mix = mix[:int(SECS * RATE)]
sf.write(OUT_WAV, mix, RATE)
print('mixdown', OUT_WAV, 'peak %.2f' % np.max(np.abs(mix)))
print('SNES SOUND TEST PASSED')
