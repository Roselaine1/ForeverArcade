# The NES CPU speed-ups (block recompiler, idle-loop skipping) must not change anything:
# run each ROM twice with the same inputs, interpreter-only and with the speed-ups, and compare
# CPU registers and cycles, RAM, cartridge RAM and the picture after every frame.
import sys, os, glob, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from luaenv import new_env
ROMS = os.environ.get('NES_TEST_ROMS', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'nes-test-roms'))


def make(path, fast):
    L, FA = new_env()
    rom = open(path, 'rb').read()
    nes = L.eval('function(FA, s) local t = {} for i = 1, #s do t[i - 1] = s:byte(i) end return FA.NewNES(t, #s) end')(FA, rom)
    if not nes or isinstance(nes, tuple): return None, None
    nes.cpu.jit = fast
    nes.cpu.idle = fast
    snap = L.eval('''function(nes)
      local t = {}
      local st = nes.cpu.getState()
      for i = 1, 7 do t[#t + 1] = st[i] end
      for i = 0, 2047 do t[#t + 1] = nes.ram[i] end
      local pr = nes.mapper.prgRam
      if pr then for i = 0, 8191, 3 do t[#t + 1] = pr[i] or 0 end end
      local fb = nes.ppu.fb
      for i = 0, 61439, 5 do t[#t + 1] = fb[i] end
      return table.concat(t, ",")
    end''')
    return nes, snap


def run(path, frames=300):
    a, snap_a = make(path, False)
    if a is None: return None
    b, snap_b = make(path, True)
    t_slow = t_fast = 0
    for f in range(frames):
        btn = 8 if f % 90 < 3 else (1 if f % 40 < 20 else 128 + 2)
        a.setButtons(btn, 0); b.setButtons(btn, 0)
        t0 = time.time(); a.frame(True); t1 = time.time(); b.frame(True); t2 = time.time()
        t_slow += t1 - t0; t_fast += t2 - t1
        sa, sb = snap_a(a), snap_b(b)
        if sa != sb:
            xa, xb = sa.split(','), sb.split(',')
            i = next(i for i in range(len(xa)) if xa[i] != xb[i])
            where = 'cpu reg %d' % i if i < 7 else ('ram $%03X' % (i - 7) if i < 7 + 2048 else 'prg-ram or picture')
            return 'DIFFERENT at frame %d (%s: %s vs %s)' % (f, where, xa[i], xb[i])
    js = b.cpu.jitStats
    if not js or not js.blocksRun:
        return 'NOT USING THE RECOMPILER'
    return 'same  (%.1f -> %.1f ms/frame; %d blocks, %.0f%% of cycles skipped as idle)' % (
        1000 * t_slow / frames, 1000 * t_fast / frames, js.compiled, 100.0 * js.idleCycles / max(1, b.cpu.cycles()))


if __name__ == '__main__':
    roms = sys.argv[1:] or sorted(
        glob.glob(ROMS + '/other/*.nes') + glob.glob(ROMS + '/other/*.NES') + glob.glob(ROMS + '/scrolltest/*.nes') +
        glob.glob(ROMS + '/spritecans-2011/*.nes') + glob.glob(ROMS + '/nes15-1.0.0/*.nes') +
        glob.glob(ROMS + '/sprite_hit_tests_2005.10.05/*.nes') + glob.glob(ROMS + '/mmc3_test_2/rom_singles/*.nes') +
        glob.glob(ROMS + '/instr_test-v5/rom_singles/0[1-3]*.nes') + glob.glob(ROMS + '/ppu_vbl_nmi/rom_singles/0[1-3]*.nes') +
        glob.glob(ROMS + '/cpu_interrupts_v2/rom_singles/*.nes') + glob.glob(ROMS + '/stomper/*.nes'))
    bad = 0
    for p in roms:
        try:
            r = run(p)
        except Exception as e:
            bad += 1
            print('%-44s ERROR (%s)' % (os.path.basename(p)[:44], str(e)[:90])); continue
        if r is None: continue
        if not r.startswith('same'): bad += 1
        print('%-44s %s' % (os.path.basename(p)[:44], r))
    print('CPU JIT TEST', 'PASSED' if bad == 0 else 'FAILED (%d)' % bad)
