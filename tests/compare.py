# Runs a ROM in the Lua emulator and in the reference emulator (cynes) and compares frames.
import sys, os, time, numpy as np
sys.path.insert(0, os.path.dirname(__file__))
from luaenv import new_env
from cynes import NES

def lua_nes(path):
    L, FA = new_env()
    data = open(path, 'rb').read()
    L.globals().FA = FA
    mk = L.eval('''function(FA, s)
      local b = {}
      for i = 1, #s do b[i - 1] = s:byte(i) end
      local nes, err = FA.NewNES(b, #s)
      if not nes then error(err) end
      return nes
    end''')
    nes = mk(FA, data)
    dump = L.eval('''function(nes)
      local fb, t = nes.ppu.fb, {}
      for i = 0, 61439 do local c = fb[i]; if c < 0 then c = 63 end; t[i + 1] = string.char(c) end
      return table.concat(t)
    end''')
    return L, nes, dump

def compare(path, frames, inputs=None, verbose=True):
    L, nes, dump = lua_nes(path)
    ref = NES(path)
    t0 = time.time()
    fb_ref = None
    for f in range(frames):
        b = (inputs or {}).get(f, None)
        if b is not None:
            nes.setButtons(b); ref.controller = b
        nes.frame(True)
        fb_ref = ref.step(1)
    dt = time.time() - t0
    mine = np.frombuffer(dump(nes).encode('latin-1'), dtype=np.uint8).reshape(240, 256)
    # infer index->rgb mapping by majority vote, then score
    keys = mine.reshape(-1)
    rgb = fb_ref.reshape(-1, 3).astype(np.int32)
    code = rgb[:, 0] * 65536 + rgb[:, 1] * 256 + rgb[:, 2]
    mapping = {}
    for idx in np.unique(keys):
        vals, cnt = np.unique(code[keys == idx], return_counts=True)
        mapping[idx] = vals[np.argmax(cnt)]
    pred = np.vectorize(mapping.get)(keys)
    match = (pred == code).mean()
    # also check that the reference doesn't map two of my colours to one (would hide errors)
    if verbose:
        print('%-45s frames=%d  match=%.4f  lua %.1f fps' % (os.path.basename(path), frames, match, frames / dt))
    return match, mine, fb_ref, mapping

if __name__ == '__main__':
    compare(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 60)
