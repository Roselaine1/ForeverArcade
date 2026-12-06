# Where does an NES frame's time go? usage: nes_profile.py rom.nes [frames]
import sys, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from luaenv import new_env
rom = open(sys.argv[1], 'rb').read()
frames = int(sys.argv[2]) if len(sys.argv) > 2 else 600
L, FA = new_env()
nes = L.eval('function(FA, s) local t = {} for i = 1, #s do t[i - 1] = s:byte(i) end return FA.NewNES(t, #s) end')(FA, rom)
prof = L.eval('''function(nes)
  local clock = os.clock
  local T = { cpu = 0, ppu = 0 }
  local cpu, ppu = nes.cpu, nes.ppu
  local run, rl = cpu.run, ppu.renderLine
  cpu.run = function(b) local t = clock(); local r = run(b); T.cpu = T.cpu + clock() - t; return r end
  ppu.renderLine = function(y) local t = clock(); rl(y); T.ppu = T.ppu + clock() - t end
  return T
end''')
T = prof(nes)
for f in range(120): nes.setButtons(8 if f % 40 < 3 else 0, 0); nes.frame(True)
T.cpu = 0; T.ppu = 0
t = time.time()
for f in range(frames):
    nes.setButtons(8 if f % 200 < 2 else (1 if f % 30 < 15 else 128), 0)
    nes.frame(True)
dt = time.time() - t
print('%-32s %5.1f ms/frame (%3.0f fps): cpu %4.1f ms, ppu %4.1f ms, other %4.1f ms' % (os.path.basename(sys.argv[1]), 1000 * dt / frames, frames / dt,
      1000 * T.cpu / frames, 1000 * T.ppu / frames, 1000 * (dt - T.cpu - T.ppu) / frames))
st = nes.ppu.stats
if st: print('   lines drawn %d, reused %d' % (st.drawn, st.cached))
