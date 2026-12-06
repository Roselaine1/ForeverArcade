import sys, os, re
sys.path.insert(0, os.path.dirname(__file__))
from luaenv import new_env
TR = os.path.join(os.environ.get('NES_TEST_ROMS', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'nes-test-roms')), 'other') + '/'
rom = open(TR + 'nestest.nes', 'rb').read()
log = open(TR + 'nestest.log').read().splitlines()
L, FA = new_env(['Core/Bits.lua', 'Core/CPU.lua'])
L.execute('mem = {}; for i = 0, 65535 do mem[i] = 0 end')
mem = L.globals().mem
prg = rom[16:16 + 16384]
L.execute('function setmem(a, v) mem[a] = v end')
for i, b in enumerate(prg):
    mem[0x8000 + i] = b; mem[0xC000 + i] = b
L.execute('''
cpu = FA_NewCPU(function(a) if a < 0x2000 then a = a % 2048 end return mem[a] end,
                function(a, v) if a < 0x2000 then a = a % 2048 end mem[a] = v end)
''') if False else None
L.globals().FA = FA
cpu = L.eval('''function(FA) return FA.NewCPU(
  function(a) if a < 0x2000 then a = a % 2048 end return mem[a] end,
  function(a, v) if a < 0x2000 then a = a % 2048 end mem[a] = v end) end''')(FA)
cpu.setState(L.table(0, 0, 0, 0xFD, 0xC000, 0x24, 7))
pat = re.compile(r'^([0-9A-F]{4}).*A:([0-9A-F]{2}) X:([0-9A-F]{2}) Y:([0-9A-F]{2}) P:([0-9A-F]{2}) SP:([0-9A-F]{2}).*CYC:(\d+)')
for n, line in enumerate(log):
    m = pat.match(line)
    exp = [int(m.group(i), 16) for i in range(1, 7)] + [int(m.group(7))]
    st = cpu.getState()
    got = [st[5], st[1], st[2], st[3], st[6], st[4], st[7]]
    # P from getState includes B (bit 4 forced via 32 arg -> 0x20); nestest shows bit5 set, bit4 clear
    if got != exp:
        print('MISMATCH line', n + 1, line)
        print(' got  PC:%04X A:%02X X:%02X Y:%02X P:%02X SP:%02X CYC:%d' % tuple(got))
        sys.exit(1)
    cpu.step()
print('nestest: all', len(log), 'lines match (official + unofficial opcodes, cycles)')
print('result bytes $02/$03 =', hex(mem[2]), hex(mem[3]))
