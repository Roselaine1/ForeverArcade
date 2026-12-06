# Runs an SNES ROM headless in the Lua emulator; saves the screen and reports speed.
import sys, os, time
import numpy as np
from PIL import Image
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
A = os.path.join(HERE, '..')  # the addon is the repo root
FILES = ['Core/Bits.lua', 'Core/PPU.lua', 'Snes/CPU65816.lua', 'Snes/SPC700.lua', 'Snes/PPU.lua', 'Snes/SNES.lua']
def machine(path):
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    FA = L.eval('{}')
    load = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
    for f in FILES:
        load(open(os.path.join(A, f)).read(), '@' + f)('ForeverArcade', FA)
    data = open(path, 'rb').read()
    if len(data) % 1024 == 512: data = data[512:]
    chunks = L.table(*[data[i:i + 4096] for i in range(0, len(data), 4096)])
    rom = L.table_from({'size': len(data), 'chunks': chunks})
    mk = L.eval('function(FA, rom) local s, e = FA.NewSNES(rom); if not s then error(e) end; return s end')
    return L, FA, mk(FA, rom)
def screen(L, snes):
    h = snes.height()
    dump = L.eval('''function(fb, n) local t = {} for i = 0, n - 1 do local c = fb[i]; if c < 0 then c = 0 end; t[i + 1] = c end return t end''')
    vals = np.array(list(dump(snes.fb, 256 * h).values()), dtype=np.int32).reshape(h, 256)
    r, g, b = vals & 31, (vals >> 5) & 31, (vals >> 10) & 31
    return (np.stack([r, g, b], 2) * 255 // 31).astype(np.uint8)
if __name__ == '__main__':
    path, frames, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    press = {}
    L, FA, snes = machine(path)
    print('header:', dict(snes.info))
    t0 = time.time()
    for f in range(frames):
        snes.frame(True)
    dt = time.time() - t0
    Image.fromarray(screen(L, snes)).save(out)
    print('%d frames in %.1fs = %.1f fps   lines rendered %d skipped %d   blocks compiled %d   spc pc %04X hle=%s'
          % (frames, dt, frames / dt, snes.ppu.rendered, snes.ppu.skipped, snes.cpu.compiled, snes.spc.pc(), snes.apu.hle))
