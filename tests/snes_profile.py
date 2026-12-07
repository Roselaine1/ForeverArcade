# Where does an SNES frame's time go? usage: snes_profile.py game.sfc [frames]
# Splits each frame into the sound CPU (SPC700), the picture (PPU lines) and the rest
# (the main CPU's recompiled code, DMA/HDMA, timing).
import sys, os, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'snestools'))
from run_rom import machine
path = sys.argv[1]
frames = int(sys.argv[2]) if len(sys.argv) > 2 else 300
L, FA, snes = machine(path)
prof = L.eval('''function(snes)
  local clock = os.clock
  local T = { spc = 0, ppu = 0 }
  local spc, ppu = snes.spc, snes.ppu
  if spc then
    local run = spc.run
    spc.run = function(n) local t = clock(); local r = run(n); T.spc = T.spc + clock() - t; return r end
  end
  local rl = ppu.renderLine
  ppu.renderLine = function(y) local t = clock(); rl(y); T.ppu = T.ppu + clock() - t end
  return T
end''')
T = prof(snes)
for f in range(60): snes.frame(True)
T.spc = 0; T.ppu = 0
t = time.time()
for f in range(frames): snes.frame(True)
dt = time.time() - t
print('%-28s %5.1f ms/frame (%3.0f fps): sound cpu %4.1f ms, picture %4.1f ms, main cpu+rest %4.1f ms' % (
    os.path.basename(path)[:28], 1000 * dt / frames, frames / dt, 1000 * T.spc / frames, 1000 * T.ppu / frames,
    1000 * (dt - T.spc - T.ppu) / frames))
