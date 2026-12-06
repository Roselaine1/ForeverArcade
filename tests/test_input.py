# Player 2 pad and Zapper light sensing, driven through the real bus with a tiny NROM program.
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from luaenv import new_env
L, FA = new_env()
L.globals().FA = FA
mk = L.eval('''function(FA)
  local b, n = {}, 0
  local function put(v) b[n] = v; n = n + 1 end
  for _, v in ipairs({78, 69, 83, 26, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}) do put(v) end
  for i = 0, 16383 do
    local v = 0
    if i == 0x3FF0 then v = 0x4C elseif i == 0x3FF1 then v = 0xF0 elseif i == 0x3FF2 then v = 0xFF end
    if i >= 0x3FFA then v = (i % 2 == 0) and 0xF0 or 0xFF end
    put(v)
  end
  for i = 0, 8191 do put(0) end
  return FA.NewNES(b, n)
end''')
nes = mk(FA)
# player 2: strobe then read 8 bits
nes.setButtons(0x01, 0x88)  # P1 A ; P2 START+RIGHT
nes.write(0x4016, 1); nes.write(0x4016, 0)
p1 = [nes.read(0x4016) & 1 for _ in range(8)]
p2 = [nes.read(0x4017) & 1 for _ in range(8)]
assert p1 == [1, 0, 0, 0, 0, 0, 0, 0], p1
assert p2 == [0, 0, 0, 1, 0, 0, 0, 1], p2
# zapper: paint a white box at (100..120, 50..70) in the framebuffer and point at it
fb = nes.ppu.fb
for y in range(240):
    for x in range(256):
        fb[y * 256 + x] = 0x30 if (100 <= x <= 120 and 50 <= y <= 70) else 0x0F
z = nes.zapper
z.on = True; z.x = 110; z.y = 60; z.trigger = True
setline = L.eval('function(nes, f) end')
# light is only seen while the beam is at/after the cursor line: emulate by reading at line 0 vs line 60
L.execute('''function zapread(nes, line)
  -- run part of a frame: fake current line via the debug hook below
  return nes.read(0x4017)
end''')
# call read mid-frame using the internal curLine: run a frame with a hook in a game loop isn't needed;
# instead check both branches by stepping frames: before any frame curLine=0 -> not lit
v0 = nes.read(0x4017)
assert v0 & 0x10, 'trigger bit should be set'
assert v0 & 0x08, 'no light expected before the beam reaches the cursor (line 0)'
nes.frame(True)  # after a frame curLine = 240 (post-render) -> past the window -> no light
assert nes.read(0x4017) & 0x08
for y in range(240):
    for x in range(256):
        fb[y * 256 + x] = 0x30 if (100 <= x <= 120 and 50 <= y <= 70) else 0x0F
nes._setLine(62)
assert not (nes.read(0x4017) & 0x08), 'light should be sensed when the beam passes the white box'
z.x = 10; z.y = 60
assert nes.read(0x4017) & 0x08, 'no light when aiming at black'
z.trigger = False
assert not (nes.read(0x4017) & 0x10)
print('player 2 + zapper trigger + light sensing ok')
# DMC drums: a $4015 write with bit 4 starts a sample; classification by rate/length
L2, FA2 = new_env(['Core/Bits.lua', 'Core/APU.lua', 'UI/Audio.lua'])
apu = FA2.NewAPU()
apu.write(0x4010, 15); apu.write(0x4013, 2); apu.write(0x4015, 0x10)
r = apu.takeDrum(); assert r == (15, 2), r
assert apu.takeDrum() is None
assert FA2.DrumKey(15, 2) == 'd_hat' and FA2.DrumKey(4, 20) == 'd_kick' and FA2.DrumKey(12, 10) == 'd_snare', \
    (FA2.DrumKey(15, 2), FA2.DrumKey(4, 20), FA2.DrumKey(12, 10))
print('dmc drum triggers ok')
