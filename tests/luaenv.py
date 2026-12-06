# Shared Lua 5.1 test environment: loads ForeverArcade core files like WoW does (with "...").
import os
from lupa import lua51
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')  # the addon is the repo root
CORE = ['Core/Bits.lua', 'Core/CPU.lua', 'Core/PPU.lua', 'Core/Mappers.lua', 'Core/APU.lua', 'Core/NES.lua']
def new_env(files=CORE):
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    FA = L.eval('{}')
    loadstring = L.globals().loadstring
    for f in files:
        p = os.path.join(ROOT, f)
        if not os.path.exists(p): continue
        src = open(p, encoding='utf-8').read()
        fn = L.eval('function(src, name) local f, err = loadstring(src, name); if not f then error(err) end; return f end')(src, '@' + f)
        fn('ForeverArcade', FA)
    return L, FA
