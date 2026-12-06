# Baseline: how many 6502 instructions/second the Forever Arcade CPU core runs in plain Lua 5.1.
import sys, os, time
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'tests'))
from luaenv import new_env
L, FA = new_env(['Core/Bits.lua', 'Core/CPU.lua'])
L.globals().FA = FA
# loop: LDA $10 / CLC / ADC #3 / STA $10 / LDA $0200,X / EOR #$55 / STA $0300,X / INX / BNE loop / JMP loop
prog = [0xA5,0x10, 0x18, 0x69,0x03, 0x85,0x10, 0xBD,0x00,0x02, 0x49,0x55, 0x9D,0x00,0x03, 0xE8, 0xD0,0xEF, 0x4C,0x00,0x80]
bench = L.eval('''function(FA, prog)
  local mem = {}
  for i = 0, 65535 do mem[i] = 0 end
  for i = 1, #prog do mem[0x8000 + i - 1] = prog[i] end
  mem[0xFFFC], mem[0xFFFD] = 0x00, 0x80
  local count = 0
  local cpu = FA.NewCPU(function(a) return mem[a] end, function(a, v) mem[a] = v end)
  cpu.reset()
  local t0 = os.clock()
  local n = 0
  while os.clock() - t0 < 2 do for _ = 1, 1000 do cpu.step() end; n = n + 1000 end
  return n / (os.clock() - t0)
end''')
ips = bench(FA, L.table(*prog))
print('6502 core: %.2f M instructions/s (plain Lua 5.1)' % (ips / 1e6))
