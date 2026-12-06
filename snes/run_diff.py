import sys, os
from lupa import lua51
L = lua51.LuaRuntime(unpack_returned_tuples=True)
FA = L.eval('{}')
load = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
HERE = os.path.dirname(os.path.abspath(__file__))
load(open(os.path.join(HERE, '..', 'Core', 'Bits.lua')).read(), '@Bits')('x', FA)
load(open(os.path.join(HERE, '..', 'Snes', 'CPU65816.lua')).read(), '@CPU')('x', FA)
L.globals().arg_seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 80
load(open(os.path.join(HERE, 'test_diff.lua')).read(), '@diff')(FA)
