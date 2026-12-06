# Benchmark: game-style 65816 code on a LoROM-like bus, interpreter (1-instruction blocks) vs recompiler.
import sys, os, time
from lupa import lua51
# ---- tiny assembler for the instructions the benchmark uses
labels, fix, code = {}, [], bytearray()
def lab(n): labels[n] = 0x8000 + len(code)
def b(*v): code.extend(v)
def w16(v): b(v & 255, v >> 8)
def rel(n): fix.append(('rel', len(code), n)); b(0)
def absl(n): fix.append(('abs', len(code), n)); b(0, 0)
lab('reset'); b(0x18, 0xFB)                       # CLC; XCE -> native
b(0xC2, 0x30)                                     # REP #$30
b(0xA9); w16(0x01FF); b(0x1B)                     # LDA #$01FF; TCS
b(0xA9); w16(0); b(0x5B)                          # LDA #0; TCD
lab('main')
b(0xA2); w16(0)                                   # LDX #0
lab('clr'); b(0xA9); w16(0)                       # LDA #0
b(0x9F, 0x00, 0x20, 0x7E)                         # STA $7E2000,X
b(0xE8, 0xE8, 0xE0); w16(0x1000)                  # INX; INX; CPX #$1000
b(0xD0); rel('clr')
b(0xA0); w16(0)                                   # LDY #0
lab('obj')
b(0xB9); w16(0x0200); b(0x18, 0x79); w16(0x0300); b(0x99); w16(0x0200)   # LDA x,Y; CLC; ADC vx,Y; STA x,Y
b(0xC9); w16(0x0100); b(0x90); rel('ok1')         # CMP #$100; BCC ok1
b(0xB9); w16(0x0300); b(0x49); w16(0xFFFF); b(0x1A, 0x99); w16(0x0300)   # LDA vx,Y; EOR #$FFFF; INC A; STA vx,Y
lab('ok1')
b(0xB9); w16(0x0400); b(0x18, 0x79); w16(0x0500); b(0x99); w16(0x0400)
b(0x20); absl('sub')                              # JSR sub
b(0xC8, 0xC8, 0xC0); w16(0x0080); b(0xD0); rel('obj')
b(0xE2, 0x20, 0xA2); w16(0)                       # SEP #$20; LDX #0
lab('tbl')
b(0xBD); w16(0x8800); b(0x29, 0x0F, 0xA8)         # LDA $8800,X; AND #$0F; TAY
b(0xB9); w16(0x8900); b(0x9F, 0x00, 0x30, 0x7E)   # LDA $8900,Y; STA $7E3000,X
b(0x8D); w16(0x2118)                              # STA $2118 (video port)
b(0xE8, 0xE0); w16(0x0400); b(0xD0); rel('tbl')   # INX; CPX #$400; BNE
b(0xC2, 0x20, 0x4C); absl('main')                 # REP #$20; JMP main
lab('sub')
b(0xE2, 0x20, 0xA5, 0x10, 0x18, 0x69, 0x03, 0x85, 0x10, 0xC2, 0x20, 0x60)  # SEP; LDA $10; CLC; ADC #3; STA $10; REP; RTS
for kind, at, n in fix:
    if kind == 'rel':
        off = labels[n] - (0x8000 + at + 1); code[at] = off & 255
    else:
        code[at] = labels[n] & 255; code[at + 1] = labels[n] >> 8
L = lua51.LuaRuntime(unpack_returned_tuples=True)
FA = L.eval('{}')
load = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
HERE = os.path.dirname(os.path.abspath(__file__))
load(open(os.path.join(HERE, '..', 'Core', 'Bits.lua')).read(), '@Bits')('x', FA)
load(open(os.path.join(HERE, '..', 'Snes', 'CPU65816.lua')).read(), '@CPU')('x', FA)
bench = L.eval('''function(FA, prog, maxLen, seconds)
  local floor = math.floor
  local wram, rom = {}, {}
  for i = 0, 131071 do wram[i] = (i * 7) % 256 end
  for i = 0, 1048575 do rom[i] = (i * 13) % 256 end
  for i = 1, #prog do rom[i - 1] = prog[i] end
  rom[0x7FFC], rom[0x7FFD] = 0x00, 0x80
  local pageT, pageO = {}, {}
  for bank = 0, 255 do
    for p = 0, 7 do
      local idx, bk = bank * 8 + p, bank % 128
      if bank == 0x7E or bank == 0x7F then pageT[idx], pageO[idx] = wram, (bank - 0x7E) * 65536 + p * 8192
      elseif bk <= 0x3F and p == 0 then pageT[idx], pageO[idx] = wram, 0
      elseif p >= 4 then pageT[idx], pageO[idx] = rom, ((bk * 32768) + (p - 4) * 8192) % 1048576 end
    end
  end
  local ioWrites = 0
  local cpu
  local function rd(a)
    local r = a % 8192
    local idx = (a - r) / 8192
    local t = pageT[idx]
    if t then return t[pageO[idx] + r] end
    return 0 -- I/O read
  end
  local function wr(a, v)
    local r = a % 8192
    local idx = (a - r) / 8192
    local t = pageT[idx]
    if t == wram then
      t[pageO[idx] + r] = v
      local pg = floor(a / 256)
      if cpu.codePage[pg] then cpu.invalidate(pg) end
    elseif not t then
      ioWrites = ioWrites + 1 -- I/O register write (video port etc.)
    end
  end
  local function isRAM(a) return pageT[floor(a / 8192)] == wram end
  cpu = FA.New65816(rd, wr, rd, { maxLen = maxLen, isRAM = isRAM })
  cpu.reset()
  local t0 = os.clock()
  local slices = 0
  while os.clock() - t0 < seconds do cpu.run(1364); slices = slices + 1 end -- one scanline of CPU time per call
  local dt = os.clock() - t0
  return cpu.st.cyc / dt, cpu.compiled, ioWrites
end''')
prog = L.table(*code)
res = {}
for name, ml in [('interpreter (1-instruction blocks)', 1), ('recompiler (blocks up to 48)', 48)]:
    cps, comp, io = bench(FA, prog, ml, 4)
    res[ml] = cps
    print('%-36s %6.2f M CPU cycles/s  (%d blocks compiled, %d video-port writes)' % (name, cps / 1e6, comp, io))
need = 2.68e6 * 1.0
print('speedup %.1fx' % (res[48] / res[1]))
for ml in (1, 48):
    print('  %-12s CPU time per SNES frame: %.1f ms (real SNES needs ~%.0f k cycles/frame)' % ('maxLen=%d' % ml, 44700 / res[ml] * 1000, 44.7))
