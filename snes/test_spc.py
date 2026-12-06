# SPC700 core vs the public SingleStepTests spc700 suite (partial download, every opcode).
import sys, os, json, glob, collections
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
PER = int(os.environ.get('PER_FILE', '150'))
SST = os.environ.get('SSTSPC', '/home/claude/sstspc')
L = lua51.LuaRuntime(unpack_returned_tuples=True)
FA = L.eval('{}')
load = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
load(open(os.path.join(HERE, '..', 'Core', 'Bits.lua')).read(), '@Bits')('x', FA)
load(open(os.path.join(HERE, '..', 'Snes', 'SPC700.lua')).read(), '@SPC700')('x', FA)
L.execute('mem = {}')
mem = L.globals().mem
spc = L.eval('function(FA) return FA.NewSPC700(function(a) return mem[a] or 0 end, function(a, v) mem[a] = v end) end')(FA)
clear = L.eval('function() for k in pairs(mem) do mem[k] = nil end end')


def tests(path):
    s = open(path).read()
    dec = json.JSONDecoder()
    i = s.index('[') + 1
    while True:
        while i < len(s) and s[i] in ' \r\n\t,':
            i += 1
        try:
            o, i = dec.raw_decode(s, i)
        except Exception:
            return
        yield o


stats = collections.Counter()
bad = collections.defaultdict(list)
for path in sorted(glob.glob(SST + '/*.json')):
    tag = os.path.basename(path)[:2]
    for n, t in enumerate(tests(path)):
        if n >= PER:
            break
        ini, fin = t['initial'], t['final']
        clear()
        for a, v in ini['ram']:
            mem[a] = v
        spc.setState(L.table(ini['a'], ini['x'], ini['y'], ini['sp'], ini['pc'], ini['psw'], 0, False))
        try:
            spc.step()
        except Exception as ex:
            stats['err'] += 1
            bad[tag].append(str(ex)[:150])
            continue
        s = spc.getState()
        got = {'a': s[1], 'x': s[2], 'y': s[3], 'sp': s[4], 'pc': s[5], 'psw': s[6]}
        diffs = {k: (got[k], fin[k]) for k in got if got[k] != fin[k]}
        md = [(a, v, mem[a]) for a, v in fin['ram'] if (mem[a] or 0) != v]
        stats['total'] += 1
        if diffs or md:
            stats['fail'] += 1
            if len(bad[tag]) < 2:
                bad[tag].append((t['name'], diffs, md[:2], 'psw0=%02X' % ini['psw']))
        if s[7] != len(t['cycles']):
            stats['cycfail'] += 1
            if len(bad[tag + 'c']) < 1:
                bad[tag + 'c'].append((t['name'], s[7], len(t['cycles'])))
print(dict(stats))
for k in sorted(bad)[:int(os.environ.get('SHOW', '40'))]:
    print(k, bad[k])
