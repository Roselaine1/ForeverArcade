-- SNES feasibility spike: representative 65816 core slice (16-bit A, 24-bit bus with an 8 KB page map
-- like LoROM) in the same closure style as the 6502 core, to measure instructions/second in Lua 5.1.
local floor = math.floor
-- memory: WRAM 128K, ROM 1MB, page map of 8 KB pages over the 16 MB space
local wram, rom = {}, {}
for i = 0, 131071 do wram[i] = 0 end
for i = 0, 1048575 do rom[i] = 0 end
local pageT, pageO = {}, {}
for bank = 0, 255 do
  for p = 0, 7 do
    local idx = bank * 8 + p
    local b = bank % 128
    if b <= 0x3F and p == 0 then pageT[idx], pageO[idx] = wram, 0          -- $0000-$1FFF WRAM mirror
    elseif b <= 0x3F and p >= 4 then pageT[idx], pageO[idx] = rom, (b * 32768 + (p - 4) * 8192) % 1048576
    elseif bank == 0x7E or bank == 0x7F then pageT[idx], pageO[idx] = wram, (bank - 0x7E) * 65536 + p * 8192
    end
  end
end
local function read(a)
  local r = a % 8192
  local idx = (a - r) / 8192
  local t = pageT[idx]
  if t then return t[pageO[idx] + r] end
  return 0 -- I/O would be dispatched here
end
local function write(a, v)
  local r = a % 8192
  local idx = (a - r) / 8192
  local t = pageT[idx]
  if t == wram then t[pageO[idx] + r] = v end
end
-- CPU state
local A, X, Y, S, D, DBR, PBR, PC = 0, 0, 0, 0x1FF, 0, 0, 0, 0x8000
local C, Z, N, V, M, XF = 0, 0, 0, 0, 0, 1 -- M=0: 16-bit accumulator; XF=1: 8-bit index
local cyc = 0
local function fetch() local v = read(PBR * 65536 + PC); PC = (PC + 1) % 65536; return v end
local function rd16(a) return read(a) + read((a + 1) % 16777216) * 256 end
local function wr16(a, v) write(a, v % 256); write((a + 1) % 16777216, floor(v / 256)) end
local function nz16(v) Z = v == 0 and 1 or 0; N = v >= 32768 and 1 or 0 end
local function nz8(v) Z = v == 0 and 1 or 0; N = v >= 128 and 1 or 0 end
local ops = {}
ops[0xAD] = function() -- LDA abs
  local a = DBR * 65536 + fetch() + fetch() * 256
  if M == 0 then A = rd16(a); nz16(A); cyc = cyc + 5 else A = A - A % 256 + read(a); nz8(A % 256); cyc = cyc + 4 end
end
ops[0x8D] = function() -- STA abs
  local a = DBR * 65536 + fetch() + fetch() * 256
  if M == 0 then wr16(a, A); cyc = cyc + 5 else write(a, A % 256); cyc = cyc + 4 end
end
ops[0xBF] = function() -- LDA long,X
  local a = (fetch() + fetch() * 256 + fetch() * 65536 + X) % 16777216
  if M == 0 then A = rd16(a); nz16(A); cyc = cyc + 6 else A = A - A % 256 + read(a); nz8(A % 256); cyc = cyc + 5 end
end
ops[0x9F] = function() -- STA long,X
  local a = (fetch() + fetch() * 256 + fetch() * 65536 + X) % 16777216
  if M == 0 then wr16(a, A); cyc = cyc + 6 else write(a, A % 256); cyc = cyc + 5 end
end
ops[0x18] = function() C = 0; cyc = cyc + 2 end
ops[0x69] = function() -- ADC imm (binary mode)
  if M == 0 then
    local m = fetch() + fetch() * 256
    local s = A + m + C
    V = ((A < 32768) == (m < 32768) and (A < 32768) ~= ((s % 65536) < 32768)) and 1 or 0
    C = s >= 65536 and 1 or 0; A = s % 65536; nz16(A); cyc = cyc + 3
  else
    local m = fetch(); local a8 = A % 256; local s = a8 + m + C
    C = s >= 256 and 1 or 0; A = A - a8 + s % 256; nz8(s % 256); cyc = cyc + 2
  end
end
ops[0x49] = function() -- EOR imm (16-bit via two byte xors using arithmetic would be slow; use table)
  if M == 0 then local m = fetch() + fetch() * 256; A = XOR16(A, m); nz16(A); cyc = cyc + 3
  else local m = fetch(); local a8 = XOR8[(A % 256) * 256 + m]; A = A - A % 256 + a8; nz8(a8); cyc = cyc + 2 end
end
ops[0xE8] = function() if XF == 1 then X = (X + 1) % 256; nz8(X) else X = (X + 1) % 65536; nz16(X) end; cyc = cyc + 2 end
ops[0xE0] = function() local m = fetch(); C = X >= m and 1 or 0; nz8((X - m) % 256); cyc = cyc + 2 end
ops[0xD0] = function()
  local o = fetch(); if o >= 128 then o = o - 256 end
  if Z == 0 then PC = (PC + o) % 65536; cyc = cyc + 3 else cyc = cyc + 2 end
end
ops[0x4C] = function() PC = fetch() + fetch() * 256; cyc = cyc + 3 end
ops[0xC2] = function() local m = fetch(); if m % 64 >= 32 then M = 0 end; if m % 32 >= 16 then XF = 0 end; cyc = cyc + 3 end
-- xor tables
XOR8 = {}
for a = 0, 255 do for b = 0, 255 do
  local r, bit, x, y = 0, 1, a, b
  for _ = 1, 8 do if x % 2 ~= y % 2 then r = r + bit end; x = floor(x / 2); y = floor(y / 2); bit = bit * 2 end
  XOR8[a * 256 + b] = r
end end
function XOR16(a, b) return XOR8[(a % 256) * 256 + b % 256] + XOR8[floor(a / 256) * 256 + floor(b / 256)] * 256 end
-- program at $00:8000 (ROM offset 0): REP #$20; loop: LDA $0010; CLC; ADC #$0003; STA $0010;
-- LDA $7E0200,X; EOR #$5555; STA $7E0300,X; INX; CPX #$00; BNE loop; JMP loop
local prog = { 0xC2,0x20, 0xAD,0x10,0x00, 0x18, 0x69,0x03,0x00, 0x8D,0x10,0x00, 0xBF,0x00,0x02,0x7E,
               0x49,0x55,0x55, 0x9F,0x00,0x03,0x7E, 0xE8, 0xE0,0x00, 0xD0,0xE4, 0x4C,0x02,0x80 }
for i = 1, #prog do rom[i - 1] = prog[i] end
local t0 = os.clock()
local n = 0
while os.clock() - t0 < 2 do
  for _ = 1, 1000 do
    local op = fetch()
    ops[op]()
  end
  n = n + 1000
end
local dt = os.clock() - t0
print(string.format("65816 slice: %.2f M instructions/s, %.2f M cycles/s (plain Lua 5.1)", n / dt / 1e6, cyc / dt / 1e6))
