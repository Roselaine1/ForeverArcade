# Runs a ROM and prints the sound-chip note events (key-on/off/envelope) the WoW player would get.
import sys, os, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from run_rom import machine
path, secs = sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 10
L, FA, snes = machine(path)
snd = snes.snd
counts = collections.Counter(); samples = {}; shown = 0
for f in range(int(secs * 60)):
    snes.frame(False)
    for i in range(1, int(snd.n) + 1):
        e = snd[i]
        counts[int(e.k)] += 1
        if e.k == 1:
            s = e.s
            if s is not None and s.id not in samples:
                samples[s.id] = (int(s.blocks), int(s.loop), len(s.hex) // 2)
            if shown < int(os.environ.get('SHOW', '12')):
                shown += 1
                print('f%4d v%d on  pitch %04x  %s  adsr %02x %02x gain %02x vol %d/%d %s' % (f, e.v, e.p,
                      ('noise clk %d' % e.nclk) if e.noise else ('sample ' + s.id), e.a1, e.a2, e.g, e.vl, e.vr, ''))
    snd.n = 0
print('events: on %d, off %d, env %d, flg %d' % (counts[1], counts[2], counts[3], counts[4]))
for k, v in samples.items(): print('sample', k, 'blocks %d loop %d bytes %d' % v)
