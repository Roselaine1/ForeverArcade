# The SNES speed-ups (main-CPU and sound-CPU idle-loop skipping) must not change anything: run each
# ROM twice, speed-ups off and on, and compare CPU and sound-CPU state, WRAM, ARAM, the picture
# and the sound-chip events after every frame.
import sys, os, glob, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'snestools'))
from run_rom import machine
TESTS = os.environ.get('SNES_TESTS', os.path.join(HERE, '..', '..', 'snes-tests'))

SNAP = '''function(s)
  local t = {}
  local c = s.cpu.st
  for _, k in ipairs({"A","X","Y","SP","D","DB","PB","PC","C","Z","I","V","N","E","MF","XF","DF","cyc"}) do t[#t + 1] = tostring(c[k]) end
  local sp = s.spc.getState()
  for i = 1, 7 do t[#t + 1] = tostring(sp[i]) end
  for i = 0, 131071, 7 do t[#t + 1] = s.wram[i] end
  for i = 0, 65535, 5 do t[#t + 1] = s.aram[i] end
  local h = s.height()
  for i = 0, 256 * h - 1, 5 do t[#t + 1] = s.fb[i] end
  local q = s.snd
  if q then t[#t + 1] = "snd" .. #q
    for i = 1, #q do local e = q[i]; t[#t + 1] = (e.k or 0) .. ":" .. (e.t or 0) end end
  return table.concat(t, ",")
end'''


def make(path, fast):
    L, FA, s = machine(path)
    s.cpu.idle = fast
    s.spc.idle = fast
    return s, L.eval(SNAP)


def run(path, frames=240):
    a, sa = make(path, False)
    b, sb = make(path, True)
    ta = tb = 0
    for f in range(frames):
        btn = 0x1000 if f % 120 < 3 else (0x80 if f % 50 < 25 else 0)
        a.setButtons(btn, 0); b.setButtons(btn, 0)
        t0 = time.time(); a.frame(True); t1 = time.time(); b.frame(True); t2 = time.time()
        ta += t1 - t0; tb += t2 - t1
        x, y = sa(a), sb(b)
        if x != y:
            xa, xb = x.split(','), y.split(',')
            i = next(i for i in range(min(len(xa), len(xb))) if xa[i] != xb[i]) if len(xa) == len(xb) else -1
            return 'DIFFERENT at frame %d (field %d: %s vs %s)' % (f, i, xa[i] if i >= 0 else '?', xb[i] if i >= 0 else '?')
    st = b.cpu.idleStats
    sp = b.spc.idleStats
    if not st or not sp:
        return 'NOT USING IDLE SKIPPING'
    return 'same  (%.1f -> %.1f ms/frame; cpu idle %.0f%%, sound cpu idle %.0f%%)' % (
        1000 * ta / frames, 1000 * tb / frames, 100.0 * st.cycles / max(1, float(b.cpu.st.cyc)),
        100.0 * sp.cycles / max(1, float(b.spc.cycles())))


if __name__ == '__main__':
    roms = sys.argv[1:] or sorted(
        glob.glob(TESTS + '/SPC700/*/*.sfc') + glob.glob(TESTS + '/Games/*/*.sfc') + glob.glob(TESTS + '/HelloWorld/*.sfc') +
        glob.glob(TESTS + '/BANK/*/*.sfc') + glob.glob(TESTS + '/PPU/*/*/*.sfc')[:14] + glob.glob(TESTS + '/CPUTest/CPU/*/*.sfc')[:6] +
        glob.glob(TESTS + '/CPUTest/SPC700/*/*.sfc')[:4] + glob.glob(TESTS + '/INPUT/*/*.sfc') + glob.glob(TESTS + '/HDMA/*/*.sfc'))
    bad = 0
    for p in roms:
        try:
            r = run(p)
        except Exception as e:
            bad += 1
            print('%-34s ERROR (%s)' % (os.path.basename(p)[:34], str(e)[:100])); continue
        if not r.startswith('same'): bad += 1
        print('%-34s %s' % (os.path.basename(p)[:34], r))
    print('SNES IDLE TEST', 'PASSED' if bad == 0 else 'FAILED (%d)' % bad)
