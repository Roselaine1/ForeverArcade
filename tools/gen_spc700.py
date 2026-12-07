# Generates Snes/SPC700.lua (Sony SPC700 sound CPU) as a closure-based interpreter.
# usage (from the repo root): python3 tools/gen_spc700.py Snes/SPC700.lua
import sys
CYC = [int(x) for x in '''
2 8 4 5 3 4 3 6 2 6 5 4 5 4 6 8  2 8 4 5 4 5 5 6 5 5 6 5 2 2 4 6
2 8 4 5 3 4 3 6 2 6 5 4 5 4 5 4  2 8 4 5 4 5 5 6 5 5 6 5 2 2 3 8
2 8 4 5 3 4 3 6 2 6 4 4 5 4 6 6  2 8 4 5 4 5 5 6 5 5 4 5 2 2 4 3
2 8 4 5 3 4 3 6 2 6 4 4 5 4 5 5  2 8 4 5 4 5 5 6 5 5 5 5 2 2 3 6
2 8 4 5 3 4 3 6 2 6 5 4 5 2 4 5  2 8 4 5 4 5 5 6 5 5 5 5 2 2 12 5
3 8 4 5 3 4 3 6 2 6 4 4 5 2 4 4  2 8 4 5 4 5 5 6 5 5 5 5 2 2 3 4
3 8 4 5 4 5 4 7 2 5 6 4 5 2 4 9  2 8 4 5 5 6 6 7 4 5 5 5 2 2 6 3
2 8 4 5 3 4 3 6 2 4 5 3 4 3 4 3  2 8 4 5 4 5 5 6 3 4 5 4 2 2 4 3
'''.split()]
assert len(CYC) == 256
ops = {}
def put(op, code, cyc=None): ops[op] = (code, CYC[op] if cyc is None else cyc)
NZ = lambda r: 'N = (%s >= 128) and 1 or 0; Z = (%s == 0) and 1 or 0' % (r, r)
F8 = 'local o = rd(PC); PC = (PC + 1) % 65536; '
F16 = 'local o = rd(PC) + rd((PC + 1) % 65536) * 256; PC = (PC + 2) % 65536; '
# effective-address snippets -> sets local `a`
EA = {
  'dp':   F8 + 'local a = PG + o; ',
  'dpx':  F8 + 'local a = PG + (o + X) % 256; ',
  'dpy':  F8 + 'local a = PG + (o + Y) % 256; ',
  'abs':  F16 + 'local a = o; ',
  'absx': F16 + 'local a = (o + X) % 65536; ',
  'absy': F16 + 'local a = (o + Y) % 65536; ',
  'ix':   'local a = PG + X; ',
  'idx':  F8 + 'local p = (o + X) % 256; local a = rd(PG + p) + rd(PG + (p + 1) % 256) * 256; ',
  'idy':  F8 + 'local a = (rd(PG + o) + rd(PG + (o + 1) % 256) * 256 + Y) % 65536; ',
}
def alu(name, dst, src):
    # dst/src are lua expressions; returns code computing r and flags; caller stores
    if name == 'OR':  return 'local r = OR[%s * 256 + %s]; ' % (dst, src) + NZ('r')
    if name == 'AND': return 'local r = AND[%s * 256 + %s]; ' % (dst, src) + NZ('r')
    if name == 'EOR': return 'local r = XOR[%s * 256 + %s]; ' % (dst, src) + NZ('r')
    if name == 'CMP': return 'local r = %s - %s; C = (r >= 0) and 1 or 0; r = r %% 256; ' % (dst, src) + NZ('r')
    if name in ('ADC', 'SBC'):
        pre = 'local m = %s; ' % src + ('m = 255 - m; ' if name == 'SBC' else '')
        return (pre + 'local d = %s; local r = d + m + C; ' % dst +
                'H = (d % 16 + m % 16 + C > 15) and 1 or 0; ' +
                'V = ((d < 128) == (m < 128) and (d < 128) ~= (r % 256 < 128)) and 1 or 0; ' +
                'C = (r > 255) and 1 or 0; r = r % 256; ' + NZ('r'))
ALUS = {0x00: 'OR', 0x20: 'AND', 0x40: 'EOR', 0x60: 'CMP', 0x80: 'ADC', 0xA0: 'SBC'}
for base, name in ALUS.items():
    store = name != 'CMP'
    for lo, mode in [(0x4, 'dp'), (0x5, 'abs'), (0x6, 'ix'), (0x7, 'idx'), (0x14, 'dpx'), (0x15, 'absx'), (0x16, 'absy'), (0x17, 'idy')]:
        put(base + lo, EA[mode] + alu(name, 'A', 'rd(a)') + ('; A = r' if store else ''))
    put(base + 0x8, F8 + alu(name, 'A', 'o') + ('; A = r' if store else ''))
    # dp(dst), dp(src): bytes src, dst
    put(base + 0x9, 'local s = rd(PG + rd(PC)); local da = PG + rd((PC + 1) % 65536); PC = (PC + 2) % 65536; ' +
        alu(name, 'rd(da)', 's') + ('; wr(da, r)' if store else ''))
    # dp, #imm: bytes imm, dp
    put(base + 0x18, 'local im = rd(PC); local da = PG + rd((PC + 1) % 65536); PC = (PC + 2) % 65536; ' +
        alu(name, 'rd(da)', 'im') + ('; wr(da, r)' if store else ''))
    # (X), (Y)
    put(base + 0x19, 'local s = rd(PG + Y); local da = PG + X; ' + alu(name, 'rd(da)', 's') + ('; wr(da, r)' if store else ''))
# MOV
for op, mode in [(0xC4, 'dp'), (0xC5, 'abs'), (0xC6, 'ix'), (0xC7, 'idx'), (0xD4, 'dpx'), (0xD5, 'absx'), (0xD6, 'absy'), (0xD7, 'idy')]:
    put(op, EA[mode] + 'rd(a); wr(a, A)')
for op, mode in [(0xE4, 'dp'), (0xE5, 'abs'), (0xE6, 'ix'), (0xE7, 'idx'), (0xF4, 'dpx'), (0xF5, 'absx'), (0xF6, 'absy'), (0xF7, 'idy')]:
    put(op, EA[mode] + 'A = rd(a); ' + NZ('A'))
put(0xE8, F8 + 'A = o; ' + NZ('A'))
put(0xCD, F8 + 'X = o; ' + NZ('X')); put(0xF8, EA['dp'] + 'X = rd(a); ' + NZ('X'))
put(0xF9, EA['dpy'] + 'X = rd(a); ' + NZ('X')); put(0xE9, EA['abs'] + 'X = rd(a); ' + NZ('X'))
put(0x8D, F8 + 'Y = o; ' + NZ('Y')); put(0xEB, EA['dp'] + 'Y = rd(a); ' + NZ('Y'))
put(0xFB, EA['dpx'] + 'Y = rd(a); ' + NZ('Y')); put(0xEC, EA['abs'] + 'Y = rd(a); ' + NZ('Y'))
put(0xD8, EA['dp'] + 'rd(a); wr(a, X)'); put(0xD9, EA['dpy'] + 'rd(a); wr(a, X)'); put(0xC9, EA['abs'] + 'rd(a); wr(a, X)')
put(0xCB, EA['dp'] + 'rd(a); wr(a, Y)'); put(0xDB, EA['dpx'] + 'rd(a); wr(a, Y)'); put(0xCC, EA['abs'] + 'rd(a); wr(a, Y)')
put(0x8F, 'local im = rd(PC); local da = PG + rd((PC + 1) % 65536); PC = (PC + 2) % 65536; rd(da); wr(da, im)')
put(0xFA, 'local s = rd(PG + rd(PC)); local da = PG + rd((PC + 1) % 65536); PC = (PC + 2) % 65536; wr(da, s)')
put(0xAF, 'wr(PG + X, A); X = (X + 1) % 256')
put(0xBF, 'A = rd(PG + X); X = (X + 1) % 256; ' + NZ('A'))
put(0x5D, 'X = A; ' + NZ('X')); put(0x7D, 'A = X; ' + NZ('A')); put(0xDD, 'A = Y; ' + NZ('A'))
put(0xFD, 'Y = A; ' + NZ('Y')); put(0x9D, 'X = SP; ' + NZ('X')); put(0xBD, 'SP = X')
# word ops (dp)
W = F8 + 'local lo = PG + o; local hi = PG + (o + 1) % 256; '
put(0xBA, W + 'A = rd(lo); Y = rd(hi); N = (Y >= 128) and 1 or 0; Z = (A == 0 and Y == 0) and 1 or 0')
put(0xDA, W + 'rd(lo); wr(lo, A); wr(hi, Y)')
put(0x3A, W + 'local w = (rd(lo) + rd(hi) * 256 + 1) % 65536; wr(lo, w % 256); wr(hi, floor(w / 256)); N = (w >= 32768) and 1 or 0; Z = (w == 0) and 1 or 0')
put(0x1A, W + 'local w = (rd(lo) + rd(hi) * 256 + 65535) % 65536; wr(lo, w % 256); wr(hi, floor(w / 256)); N = (w >= 32768) and 1 or 0; Z = (w == 0) and 1 or 0')
put(0x7A, W + 'local w = rd(lo) + rd(hi) * 256; local ya = Y * 256 + A; local r = ya + w; ' +
    'C = (r > 65535) and 1 or 0; H = (ya % 4096 + w % 4096 > 4095) and 1 or 0; r = r % 65536; ' +
    'V = ((ya < 32768) == (w < 32768) and (ya < 32768) ~= (r < 32768)) and 1 or 0; ' +
    'A = r % 256; Y = floor(r / 256); N = (r >= 32768) and 1 or 0; Z = (r == 0) and 1 or 0')
put(0x9A, W + 'local w = rd(lo) + rd(hi) * 256; local ya = Y * 256 + A; local r = ya - w; ' +
    'C = (r >= 0) and 1 or 0; H = (ya % 4096 - w % 4096 >= 0) and 1 or 0; r = r % 65536; ' +
    'V = ((ya < 32768) ~= (w < 32768) and (ya < 32768) ~= (r < 32768)) and 1 or 0; ' +
    'A = r % 256; Y = floor(r / 256); N = (r >= 32768) and 1 or 0; Z = (r == 0) and 1 or 0')
put(0x5A, W + 'local w = rd(lo) + rd(hi) * 256; local r = Y * 256 + A - w; C = (r >= 0) and 1 or 0; r = r % 65536; N = (r >= 32768) and 1 or 0; Z = (r == 0) and 1 or 0')
# shifts / inc / dec
def rmw(kind, src):
    if kind == 'ASL': return 'local r = %s * 2; C = (r > 255) and 1 or 0; r = r %% 256; ' % src + NZ('r')
    if kind == 'ROL': return 'local r = %s * 2 + C; C = (r > 255) and 1 or 0; r = r %% 256; ' % src + NZ('r')
    if kind == 'LSR': return 'local v_ = %s; C = v_ %% 2; local r = (v_ - C) / 2; ' % src + NZ('r')
    if kind == 'ROR': return 'local v_ = %s; local r = (v_ - v_ %% 2) / 2 + C * 128; C = v_ %% 2; ' % src + NZ('r')
    if kind == 'INC': return 'local r = (%s + 1) %% 256; ' % src + NZ('r')
    if kind == 'DEC': return 'local r = (%s + 255) %% 256; ' % src + NZ('r')
for base, kind in [(0x0B, 'ASL'), (0x2B, 'ROL'), (0x4B, 'LSR'), (0x6B, 'ROR')]:
    put(base, EA['dp'] + rmw(kind, 'rd(a)') + '; wr(a, r)')
    put(base + 1, EA['abs'] + rmw(kind, 'rd(a)') + '; wr(a, r)')
    put(base + 0x10, EA['dpx'] + rmw(kind, 'rd(a)') + '; wr(a, r)')
    put(base + 0x11, rmw(kind, 'A') + '; A = r')
for op, mode, kind in [(0xAB, 'dp', 'INC'), (0xAC, 'abs', 'INC'), (0xBB, 'dpx', 'INC'), (0x8B, 'dp', 'DEC'), (0x8C, 'abs', 'DEC'), (0x9B, 'dpx', 'DEC')]:
    put(op, EA[mode] + rmw(kind, 'rd(a)') + '; wr(a, r)')
put(0xBC, rmw('INC', 'A') + '; A = r'); put(0x9C, rmw('DEC', 'A') + '; A = r')
put(0x3D, rmw('INC', 'X') + '; X = r'); put(0x1D, rmw('DEC', 'X') + '; X = r')
put(0xFC, rmw('INC', 'Y') + '; Y = r'); put(0xDC, rmw('DEC', 'Y') + '; Y = r')
# compare X/Y
CMPR = lambda reg, src: 'local r = %s - %s; C = (r >= 0) and 1 or 0; r = r %% 256; ' % (reg, src) + NZ('r')
put(0xC8, F8 + CMPR('X', 'o')); put(0x3E, EA['dp'] + CMPR('X', 'rd(a)')); put(0x1E, EA['abs'] + CMPR('X', 'rd(a)'))
put(0xAD, F8 + CMPR('Y', 'o')); put(0x7E, EA['dp'] + CMPR('Y', 'rd(a)')); put(0x5E, EA['abs'] + CMPR('Y', 'rd(a)'))
# bit set/clear and branch on bit
for b in range(8):
    bv = 1 << b
    put(0x02 + b * 0x20, EA['dp'] + 'wr(a, OR[rd(a) * 256 + %d])' % bv)
    put(0x12 + b * 0x20, EA['dp'] + 'wr(a, AND[rd(a) * 256 + %d])' % (255 - bv))
    BB = 'local m = rd(PG + rd(PC)); local rel = rd((PC + 1) % 65536); PC = (PC + 2) % 65536; '
    put(0x03 + b * 0x20, BB + ('if floor(m / %d) %% 2 == 1 then if rel >= 128 then rel = rel - 256 end; PC = (PC + rel) %% 65536; cyc = cyc + 2; if rel < 0 then idle() end end' % bv))
    put(0x13 + b * 0x20, BB + ('if floor(m / %d) %% 2 == 0 then if rel >= 128 then rel = rel - 256 end; PC = (PC + rel) %% 65536; cyc = cyc + 2; if rel < 0 then idle() end end' % bv))
# memory bit ops: operand = 13-bit address + 3-bit bit number
MB = F16 + 'local a = o % 8192; local bit = floor(o / 8192); local m = floor(rd(a) / 2 ^ bit) % 2; '
put(0x0A, MB + 'C = (C == 1 or m == 1) and 1 or 0')
put(0x2A, MB + 'C = (C == 1 or m == 0) and 1 or 0')
put(0x4A, MB + 'C = (C == 1 and m == 1) and 1 or 0')
put(0x6A, MB + 'C = (C == 1 and m == 0) and 1 or 0')
put(0x8A, MB + 'C = (C ~= m) and 1 or 0')
put(0xAA, MB + 'C = m')
put(0xCA, MB + 'local v_ = rd(a); if m ~= C then if C == 1 then v_ = v_ + 2 ^ bit else v_ = v_ - 2 ^ bit end end; wr(a, v_)')
put(0xEA, MB + 'local v_ = rd(a); if m == 1 then v_ = v_ - 2 ^ bit else v_ = v_ + 2 ^ bit end; wr(a, v_)')
put(0x0E, EA['abs'] + 'local m = rd(a); local r = (A - m) % 256; ' + NZ('r') + '; wr(a, OR[m * 256 + A])')
put(0x4E, EA['abs'] + 'local m = rd(a); local r = (A - m) % 256; ' + NZ('r') + '; wr(a, AND[m * 256 + 255 - A])')
# branches
BR = {0x10: 'N == 0', 0x30: 'N == 1', 0x50: 'V == 0', 0x70: 'V == 1', 0x90: 'C == 0', 0xB0: 'C == 1', 0xD0: 'Z == 0', 0xF0: 'Z == 1', 0x2F: 'true'}
for op, cond in BR.items():
    put(op, F8 + 'if %s then if o >= 128 then o = o - 256 end; PC = (PC + o) %% 65536; cyc = cyc + 2; if o < 0 then idle() end end' % cond, 2)
put(0x2E, 'local m = rd(PG + rd(PC)); local rel = rd((PC + 1) % 65536); PC = (PC + 2) % 65536; '
    'if A ~= m then if rel >= 128 then rel = rel - 256 end; PC = (PC + rel) % 65536; cyc = cyc + 2; if rel < 0 then idle() end end')
put(0xDE, 'local m = rd(PG + (rd(PC) + X) % 256); local rel = rd((PC + 1) % 65536); PC = (PC + 2) % 65536; '
    'if A ~= m then if rel >= 128 then rel = rel - 256 end; PC = (PC + rel) % 65536; cyc = cyc + 2; if rel < 0 then idle() end end')
put(0x6E, 'local a = PG + rd(PC); local rel = rd((PC + 1) % 65536); PC = (PC + 2) % 65536; local m = (rd(a) + 255) % 256; wr(a, m); '
    'if m ~= 0 then if rel >= 128 then rel = rel - 256 end; PC = (PC + rel) % 65536; cyc = cyc + 2 end')
put(0xFE, F8 + 'Y = (Y + 255) % 256; if Y ~= 0 then if o >= 128 then o = o - 256 end; PC = (PC + o) % 65536; cyc = cyc + 2 end')
# jumps / calls / stack
PUSH = lambda v: 'wr(256 + SP, %s); SP = (SP + 255) %% 256' % v
POP = lambda d: 'SP = (SP + 1) %% 256; %s = rd(256 + SP)' % d
PUSHPC = PUSH('floor(PC / 256)') + '; ' + PUSH('PC % 256')
PSW = '(N * 128 + V * 64 + P * 32 + B * 16 + H * 8 + I * 4 + Z * 2 + C)'
SETPSW = ('N = floor(v_ / 128); V = floor(v_ / 64) % 2; P = floor(v_ / 32) % 2; B = floor(v_ / 16) % 2; '
          'H = floor(v_ / 8) % 2; I = floor(v_ / 4) % 2; Z = floor(v_ / 2) % 2; C = v_ % 2; PG = P * 256')
put(0x5F, F16 + 'local back = o < PC; PC = o; if back then idle() end')
put(0x1F, F16 + 'local p = (o + X) % 65536; PC = rd(p) + rd((p + 1) % 65536) * 256')
put(0x3F, F16 + PUSHPC + '; PC = o')
put(0x4F, F8 + PUSHPC + '; PC = 65280 + o')
for n in range(16):
    put(0x01 + n * 0x10, PUSHPC + '; PC = rd(%d) + rd(%d) * 256' % (0xFFDE - 2 * n, 0xFFDF - 2 * n))
put(0x0F, PUSHPC + '; ' + PUSH(PSW) + '; B = 1; I = 0; PC = rd(65502) + rd(65503) * 256')
put(0x6F, 'local lo, hi; ' + POP('lo') + '; ' + POP('hi') + '; PC = lo + hi * 256')
put(0x7F, 'local v_, lo, hi; ' + POP('v_') + '; ' + SETPSW + '; ' + POP('lo') + '; ' + POP('hi') + '; PC = lo + hi * 256')
put(0x0D, PUSH(PSW)); put(0x2D, PUSH('A')); put(0x4D, PUSH('X')); put(0x6D, PUSH('Y'))
put(0x8E, 'local v_; ' + POP('v_') + '; ' + SETPSW); put(0xAE, POP('A')); put(0xCE, POP('X')); put(0xEE, POP('Y'))
# flags / misc
put(0x20, 'P = 0; PG = 0'); put(0x40, 'P = 1; PG = 256'); put(0x60, 'C = 0'); put(0x80, 'C = 1')
put(0xA0, 'I = 1'); put(0xC0, 'I = 0'); put(0xE0, 'V = 0; H = 0'); put(0xED, 'C = 1 - C')
put(0x00, '')
put(0xCF, 'local r = Y * A; A = r % 256; Y = floor(r / 256); N = (Y >= 128) and 1 or 0; Z = (Y == 0) and 1 or 0')
put(0x9E, 'local ya = Y * 256 + A; H = (Y % 16 >= X % 16) and 1 or 0; V = (Y >= X) and 1 or 0; '
    'if Y < X * 2 then A = floor(ya / X) % 256; Y = ya % X '
    'else local t = ya - X * 512; A = (255 - floor(t / (256 - X))) % 256; Y = (X + t % (256 - X)) % 256 end; ' + NZ('A'))
put(0x9F, 'A = (A % 16) * 16 + floor(A / 16); ' + NZ('A'))
put(0xDF, 'if C == 1 or A > 153 then A = (A + 96) % 256; C = 1 end; if H == 1 or A % 16 > 9 then A = (A + 6) % 256 end; ' + NZ('A'))
put(0xBE, 'if C == 0 or A > 153 then A = (A + 160) % 256; C = 0 end; if H == 0 or A % 16 > 9 then A = (A + 250) % 256 end; ' + NZ('A'))
put(0xEF, 'halted = true', 7)
put(0xFF, 'halted = true', 7)
missing = [hex(i) for i in range(256) if i not in ops]
assert not missing, missing
out = ['-- ForeverArcade SPC700 (SNES sound CPU). GENERATED by tools/gen_spc700.py; edit the generator.',
       'local _, FA = ...', 'local floor = math.floor', 'local AND, OR, XOR = FA.AND, FA.OR, FA.XOR',
       'function FA.NewSPC700(rd, wr, opts)',
       '  local A, X, Y, SP, PC = 0, 0, 0, 0xEF, 0',
       '  local N, V, P, B, H, I, Z, C, PG = 0, 0, 0, 0, 0, 0, 0, 0, 0',
       '  local cyc, halted = 0, false',
       '  -- idle loops: a backward branch that lands where the last one did with every register equal',
       '  -- and nothing written in between repeats identically: the main CPU is frozen during a',
       '  -- run() (catch-up), so only the timers can change what a read returns. Whole iterations are',
       '  -- skipped up to the budget, or up to the next timer tick when timer counters were read.',
       '  local sb = opts and opts.bus',
       '  local nextEvent = opts and opts.nextEvent',
       '  local idleStats = { cycles = 0 }',
       '  local runTarget = 0',
       '  local lT, lA, lX, lY, lSP, lPSW, lCyc, lW, lTm',
       '  local spcIdleOn = sb ~= nil',
       '  local function idle()',
       '    if not spcIdleOn then return end',
       '    local psw = N * 128 + V * 64 + P * 32 + B * 16 + H * 8 + I * 4 + Z * 2 + C',
       '    local w, tm = sb.writes, sb.timer',
       '    if lT == PC and A == lA and X == lX and Y == lY and SP == lSP and psw == lPSW and w == lW then',
       '      local it = cyc - lCyc',
       '      local limit = runTarget',
       '      if tm ~= lTm then',
       '        local ne = nextEvent and nextEvent()',
       '        if ne then limit = math.min(limit, ne - it) else limit = nil end',
       '      end',
       '      if limit and it > 0 then',
       '        local k = floor((limit - cyc) / it)',
       '        if k > 0 then cyc = cyc + k * it; idleStats.cycles = idleStats.cycles + k * it end',
       '      end',
       '    end',
       '    lT, lA, lX, lY, lSP, lPSW, lCyc, lW, lTm = PC, A, X, Y, SP, psw, cyc, w, tm',
       '  end',
       '  local ops, CYC = {}, {}']
for op in range(256):
    code, c = ops[op]
    out.append('  CYC[%d] = %d' % (op, c))
    out.append('  ops[%d] = function() %s end' % (op, code))
out.append('''  local spc = {}
  spc.idleStats = sb and idleStats
  function spc.run(budget)
    local target = cyc + budget
    runTarget = target
    spcIdleOn = sb ~= nil and spc.idle ~= false
    lT = nil
    while cyc < target and not halted do
      local op = rd(PC)
      PC = (PC + 1) % 65536
      cyc = cyc + CYC[op]
      ops[op]()
    end
    if halted and cyc < target then cyc = target end
  end
  function spc.step() local op = rd(PC); PC = (PC + 1) % 65536; cyc = cyc + CYC[op]; ops[op]() end
  function spc.cycles() return cyc end
  function spc.addCycles(n) cyc = cyc + n end
  function spc.getPSW() return N * 128 + V * 64 + P * 32 + B * 16 + H * 8 + I * 4 + Z * 2 + C end
  function spc.getState() return { A, X, Y, SP, PC, spc.getPSW(), cyc, halted } end
  function spc.setState(t)
    A, X, Y, SP, PC = t[1], t[2], t[3], t[4], t[5]
    local v_ = t[6]
    N = floor(v_ / 128); V = floor(v_ / 64) % 2; P = floor(v_ / 32) % 2; B = floor(v_ / 16) % 2
    H = floor(v_ / 8) % 2; I = floor(v_ / 4) % 2; Z = floor(v_ / 2) % 2; C = v_ % 2; PG = P * 256
    cyc = t[7] or cyc; halted = t[8] or false
  end
  function spc.pc() return PC end
  function spc.jump(addr) PC = addr; halted = false end
  function spc.isHalted() return halted end
  return spc
end
''')
open(sys.argv[1], 'w').write('\n'.join(out))
print('SPC700 ops:', len(ops))
