# Runs the public SingleStepTests 65816 suite (partial download, every opcode, native + emulation)
# through the recompiler with 1-instruction blocks and compares registers, memory and cycle counts.
import sys, os, json, glob, collections
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
SST = os.environ.get('SST65816', '/home/claude/sst65816')
PER_FILE = int(os.environ.get('PER_FILE', '100'))
only = sys.argv[1:]  # optional opcode filters like a9 or a9.e
L = lua51.LuaRuntime(unpack_returned_tuples=True)
FA = L.eval('{}')
load = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
load(open(os.path.join(HERE, '..', 'Core', 'Bits.lua')).read(), '@Bits.lua')('x', FA)
load(open(os.path.join(HERE, '..', 'Snes', 'CPU65816.lua')).read(), '@CPU65816.lua')('x', FA)
L.execute('mem = {}')
mem = L.globals().mem
cpu = L.eval('''function(FA) return FA.New65816(
  function(a) return mem[a] or 0 end, function(a, v) mem[a] = v end, function(a) return mem[a] or 0 end, {maxLen = 1}) end''')(FA)
st = cpu.st
clear = L.eval('function() for k in pairs(mem) do mem[k] = nil end end')
def tests(path):
    s = open(path).read()
    dec = json.JSONDecoder(); i = s.index('[') + 1
    while True:
        while i < len(s) and s[i] in ' \r\n\t,': i += 1
        try: obj, i = dec.raw_decode(s, i)
        except Exception: return
        yield obj
stats = collections.Counter(); bad = collections.defaultdict(list)
files = sorted(glob.glob(SST + '/*.json'))
for path in files:
    tag = os.path.basename(path)[:-5]
    if only and not any(tag == f or tag.startswith(f + '.') for f in only): continue
    for n, t in enumerate(tests(path)):
        if n >= PER_FILE: break
        ini, fin = t['initial'], t['final']
        clear()
        for a, v in ini['ram']: mem[a] = v
        st.E = ini['e']; cpu.setP(ini['p'])
        st.A, st.X, st.Y, st.SP, st.D, st.DB, st.PB, st.PC = ini['a'], ini['x'], ini['y'], ini['s'], ini['d'], ini['dbr'], ini['pbr'], ini['pc']
        st.cyc = 0
        cpu.normalize()
        cpu.flush()
        try:
            cpu.step()
            if (mem[(ini['pbr'] << 16) | ini['pc']] or 0) in (0x44, 0x54):
                guard = 0
                while st.PC == ini['pc'] and st.PB == ini['pbr'] and guard < 70000:
                    cpu.step(); guard += 1
        except Exception as ex:
            stats['error'] += 1; bad[tag].append(('error', str(ex).splitlines()[0][:200])); continue
        got = {'pc': st.PC, 's': st.SP, 'p': cpu.getP(), 'a': st.A, 'x': st.X, 'y': st.Y, 'dbr': st.DB, 'd': st.D, 'pbr': st.PB, 'e': st.E}
        diffs = [k for k in got if got[k] != fin[k]]
        memdiff = [(a, v, mem[a]) for a, v in fin['ram'] if (mem[a] or 0) != v]
        cyc_ok = st.cyc == len(t['cycles'])
        stats['total'] += 1
        if diffs or memdiff:
            stats['state_fail'] += 1
            if len(bad[tag]) < 3: bad[tag].append((t['name'], {k: (got[k], fin[k]) for k in diffs}, memdiff[:3], 'P0=%02X' % ini['p']))
        else:
            stats['state_ok'] += 1
        if cyc_ok: stats['cyc_ok'] += 1
        else:
            stats['cyc_fail'] += 1
            if not (diffs or memdiff) and len(bad[tag + ' cyc']) < 2:
                bad[tag + ' cyc'].append((t['name'], 'cyc got %d want %d' % (st.cyc, len(t['cycles'])), 'P0=%02X e=%d d=%04X' % (ini['p'], ini['e'], ini['d'])))
print(dict(stats))
print('state pass rate: %.4f   cycle pass rate: %.4f' % (stats['state_ok'] / max(1, stats['total']), stats['cyc_ok'] / max(1, stats['total'])))
fails = sorted(k for k in bad)
print('opcodes with failures:', len([k for k in fails if not k.endswith('cyc')]), ' cycle-only:', len([k for k in fails if k.endswith('cyc')]))
for k in fails[:int(os.environ.get('SHOW', '40'))]:
    print(k, bad[k][:2])
