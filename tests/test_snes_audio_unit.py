# Unit test for UI/SnesAudio.lua with scripted sound-chip events (no game needed).
import os
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
L = lua51.LuaRuntime(unpack_returned_tuples=True)
L.execute('''
  LOG = {}
  local h = 0
  function PlaySoundFile(p) h = h + 1; LOG[#LOG + 1] = "play " .. p:match("([^\\\\]+)%.ogg$"); return true, h end
  function StopSound(handle, fade) LOG[#LOG + 1] = "stop " .. handle .. " " .. (fade or 0) end
''')
FA = L.eval('{}')
L.eval('function(src) return loadstring(src) end')(open(os.path.join(HERE, '..', 'UI', 'SnesAudio.lua')).read())('x', FA)
run = L.eval('''function(FA)
  local A = FA.NewSnesAudio()
  local dsp = {}
  for i = 0, 127 do dsp[i] = 0 end
  dsp[0x0C], dsp[0x1C] = 127, 127      -- main volume
  local snes = { dsp = dsp, snd = { n = 0 } }
  local learn = { samples = {}, notes = {} }
  local smp = { id = "s1", hex = "0300000000000000000", loop = 0 }   -- looping sample
  local files = {}
  local pack = { dir = "P\\\\", files = setmetatable({}, { __index = function(t, k) return 50 end }) } -- every key 0.5 s
  A.setGame(learn, pack)
  local now = 0
  local function ev(e) snes.snd.n = snes.snd.n + 1; snes.snd[snes.snd.n] = e end
  local function frames(n) for i = 1, n do now = now + 1 / 60; A.update(snes, now) end end
  local function voice(v, vol, pitch) dsp[v * 16], dsp[v * 16 + 1] = vol, vol; dsp[v * 16 + 2], dsp[v * 16 + 3] = pitch % 256, math.floor(pitch / 256) end
  local function kon(v, pitch, vol, a1, a2, g)
    voice(v, vol, pitch)
    ev({ k = 1, v = v, s = smp, noise = false, nclk = 0, p = pitch, a1 = a1 or 0xFF, a2 = a2 or 0xE0, g = g or 0, vl = vol, vr = vol })
  end
  local out = {}
  local function mark(s) LOG[#LOG + 1] = "-- " .. s end
  mark("key-on, vibrato of a quarter tone must not retrigger")
  kon(0, 0x1000, 127); frames(2)
  voice(0, 127, 0x1040); frames(2); voice(0, 127, 0x0FC0); frames(2); voice(0, 127, 0x1000); frames(2)
  mark("slide up two semitones")
  voice(0, 127, 0x10F3); frames(2); voice(0, 127, 0x11F6); frames(2)
  mark("fade the volume")
  voice(0, 64, 0x11F6); frames(2)
  mark("hold past the end of the file (0.5 s)")
  frames(40)
  mark("key-off without echo: plain fade")
  ev({ k = 2, v = 0 }); frames(1)
  mark("echo on voice 1: key-on, key-off hands over to a tail")
  dsp[0x4D] = 2; dsp[0x2C], dsp[0x3C] = 40, 40; dsp[0x7D] = 3; dsp[0x0D] = 60
  kon(1, 0x0800, 100); frames(15)
  ev({ k = 2, v = 1 }); frames(1)
  mark("set-up write for the next instrument just before its key-on: no continuation")
  kon(1, 0x0800, 100); frames(5)
  ev({ k = 3, v = 1, a1 = 0x8F, a2 = 0xE0, g = 0 }); kon(1, 0x0900, 100, 0x8F, 0xE0); frames(1)
  mark("gain fade-out ends the note with a tail")
  frames(5); ev({ k = 3, v = 1, a1 = 0x00, a2 = 0xE0, g = 0x9C }); frames(1)
  local keys = {}
  for k in pairs(learn.notes) do keys[#keys + 1] = k end
  table.sort(keys)
  return table.concat(LOG, "\\n"), table.concat(keys, "\\n"), learn.echo
end''')
log, keys, echo = run(FA)
print(log); print('--- learned keys'); print(keys)
lines = log.split('\n')
sec = lambda title: lines[lines.index('-- ' + title) + 1:][:next((i for i, l in enumerate(lines[lines.index('-- ' + title) + 1:]) if l.startswith('--')), 99)]
assert not any(l.startswith('play') for l in sec('key-on, vibrato of a quarter tone must not retrigger')[1:]), 'vibrato retriggered'
slide = [l for l in sec('slide up two semitones') if l.startswith('play')]
assert len(slide) == 2 and slide[0].endswith('_10f4_0_c') and slide[1].endswith('_11f6_0_c'), slide
fade = [l for l in sec('fade the volume') if l.startswith('play')]
assert len(fade) == 1 and fade[0].endswith('_11f6_2_c'), fade
hold = [l for l in sec('hold past the end of the file (0.5 s)') if l.startswith('play')]
assert len(hold) >= 1 and all(h.endswith('_11f6_2_c') for h in hold), hold
tail = [l for l in sec('echo on voice 1: key-on, key-off hands over to a tail') if l.startswith('play')]
assert any('_t' in t and '_e' in t for t in tail), tail
setup = [l for l in sec('set-up write for the next instrument just before its key-on: no continuation') if l.startswith('play')]
assert not any(t.endswith('_c') for t in setup), setup
gf = [l for l in sec('gain fade-out ends the note with a tail') if l.startswith('play')]
assert len(gf) == 1 and '_tg9c' in gf[0], gf
assert len(list(echo.keys())) == 1
print('SNES AUDIO UNIT TEST PASSED')
