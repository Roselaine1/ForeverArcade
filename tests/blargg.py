# Runs blargg-style test ROMs that report via $6000 (status) and $6004 (text).
import sys, os, time
sys.path.insert(0, os.path.dirname(__file__))
from compare import lua_nes
def run(path, maxframes=4000):
    L, nes, dump = lua_nes(path)
    ram = nes.mapper.prgRam
    t0 = time.time()
    for f in range(maxframes):
        nes.frame(False)
        if ram[1] == 0xDE and ram[2] == 0xB0 and ram[3] == 0x61 and ram[0] < 0x80 and f > 10:
            break
    txt = ''
    i = 4
    while ram[i] and i < 8000:
        txt += chr(ram[i]); i += 1
    return ram[0], txt.strip(), f, time.time() - t0
if __name__ == '__main__':
    for p in sys.argv[1:]:
        st, txt, f, dt = run(p)
        print('%-40s status=%d frames=%d (%.0fs)\n   %s' % (os.path.basename(p), st, f, dt, txt.replace('\n', ' | ')))
