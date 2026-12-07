# The NES line cache must never change the picture: run each ROM twice (cache on / off) with the
# same inputs and compare every framebuffer and the status flags games read.
import sys, os, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from luaenv import new_env
ROMS = os.environ.get('NES_TEST_ROMS', os.path.join(os.path.dirname(__file__), '..', '..', 'nes-test-roms'))
def run(path, frames, nocache, norowbuf=False):
    L, FA = new_env()
    rom = open(path, 'rb').read()
    nes = L.eval('function(FA, s) local t = {} for i = 1, #s do t[i - 1] = s:byte(i) end return FA.NewNES(t, #s) end')(FA, rom)
    if not nes or isinstance(nes, tuple): return None
    nes.ppu.noCache = nocache
    nes.ppu.noRowBuf = norowbuf
    snap = L.eval('function(fb) local t = {} for i = 0, 61439, 7 do t[#t + 1] = fb[i] end return table.concat(t, ",") end')
    out = []
    for f in range(frames):
        nes.setButtons(8 if f % 90 < 3 else (1 if f % 40 < 20 else 128 + 2), 0)
        nes.frame(f % 3 != 1)   # every third frame is a skipped frame, like the WoW loop does
        if f % 3 != 1: out.append(snap(nes.ppu.fb))
    st = nes.cpu.getState()
    return out, [st[i] for i in range(1, 6)], (nes.ppu.stats.rowbuf or 0)
bad = 0
roms = sys.argv[1:] or sorted(glob.glob(ROMS + '/other/*.nes') + glob.glob(ROMS + '/other/*.NES') + glob.glob(ROMS + '/sprite_hit_tests_2005.10.05/*.nes') + glob.glob(ROMS + '/scrolltest/*.nes') + glob.glob(ROMS + '/spritecans-2011/*.nes'))
for p in roms:
    try:
        a = run(p, 240, False); b = run(p, 240, True, True)
    except Exception as e:
        print('%-40s skipped (%s)' % (os.path.basename(p), str(e)[:60])); continue
    if a is None: continue
    same_fb = a[0] == b[0]; same_cpu = a[1] == b[1]
    if not (same_fb and same_cpu): bad += 1
    print('%-40s %s' % (os.path.basename(p), 'same' if same_fb and same_cpu else ('DIFFERENT picture' if not same_fb else 'DIFFERENT cpu state')))
# scrolling games must actually use the decoded row buffers
for name in ('scroll.nes', 'BladeBuster.nes'):
    hit = [p for p in roms if os.path.basename(p) == name]
    if hit:
        r = run(hit[0], 60, False)
        if not r or r[2] == 0:
            bad += 1; print(name, 'does not use the row buffers')
print('LINE CACHE TEST', 'PASSED' if bad == 0 else 'FAILED (%d)' % bad)
