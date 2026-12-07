# Generates Core/CPU.lua from a 6502 opcode table.
# usage (from the repo root): python3 tools/gen_cpu.py Core/CPU.lua
import sys
T = {}
def add(mn, mode, pairs):
    for op, cyc in pairs:
        pen = cyc.endswith('*'); c = int(cyc.rstrip('*'))
        T[op] = (mn, mode, c, pen)
def std8(mn, base):  # imm zp zpx abs abx aby izx izy
    ops=[(base+0x09,'imm','2'),(base+0x05,'zp','3'),(base+0x15,'zpx','4'),(base+0x0D,'abs','4'),
         (base+0x1D,'abx','4*'),(base+0x19,'aby','4*'),(base+0x01,'izx','6'),(base+0x11,'izy','5*')]
    for op,m,c in ops: add(mn,m,[(op,c)])
for mn,b in [('ORA',0x00),('AND',0x20),('EOR',0x40),('ADC',0x60),('LDA',0xA0),('CMP',0xC0),('SBC',0xE0)]:
    std8(mn,b)
for op,m,c in [(0x85,'zp','3'),(0x95,'zpx','4'),(0x8D,'abs','4'),(0x9D,'abx','5'),(0x99,'aby','5'),(0x81,'izx','6'),(0x91,'izy','6')]:
    add('STA',m,[(op,c)])
for mn,b in [('ASL',0x00),('ROL',0x20),('LSR',0x40),('ROR',0x60)]:
    add(mn+'A','imp',[(b+0x0A,'2')])
    for op,m,c in [(b+0x06,'zp','5'),(b+0x16,'zpx','6'),(b+0x0E,'abs','6'),(b+0x1E,'abx','7')]: add(mn,m,[(op,c)])
for mn,b in [('DEC',0xC0),('INC',0xE0)]:
    for op,m,c in [(b+0x06,'zp','5'),(b+0x16,'zpx','6'),(b+0x0E,'abs','6'),(b+0x1E,'abx','7')]: add(mn,m,[(op,c)])
for op,mn in [(0x90,'BCC'),(0xB0,'BCS'),(0xF0,'BEQ'),(0x30,'BMI'),(0xD0,'BNE'),(0x10,'BPL'),(0x50,'BVC'),(0x70,'BVS')]:
    add(mn,'rel',[(op,'2')])
add('BIT','zp',[(0x24,'3')]); add('BIT','abs',[(0x2C,'4')])
add('BRK','imp',[(0x00,'7')])
for op,mn in [(0x18,'CLC'),(0xD8,'CLD'),(0x58,'CLI'),(0xB8,'CLV'),(0x38,'SEC'),(0xF8,'SED'),(0x78,'SEI'),
              (0xCA,'DEX'),(0x88,'DEY'),(0xE8,'INX'),(0xC8,'INY'),(0xEA,'NOP'),(0xAA,'TAX'),(0xA8,'TAY'),
              (0xBA,'TSX'),(0x8A,'TXA'),(0x9A,'TXS'),(0x98,'TYA')]:
    add(mn,'imp',[(op,'2')])
for mn,b in [('CPX',0xE0),('CPY',0xC0)]:
    add(mn,'imm',[(b,'2')]); add(mn,'zp',[(b+4,'3')]); add(mn,'abs',[(b+0xC,'4')])
add('JMP','abs',[(0x4C,'3')]); add('JMP','ind',[(0x6C,'5')]); add('JSR','abs',[(0x20,'6')])
add('LDX','imm',[(0xA2,'2')]); add('LDX','zp',[(0xA6,'3')]); add('LDX','zpy',[(0xB6,'4')]); add('LDX','abs',[(0xAE,'4')]); add('LDX','aby',[(0xBE,'4*')])
add('LDY','imm',[(0xA0,'2')]); add('LDY','zp',[(0xA4,'3')]); add('LDY','zpx',[(0xB4,'4')]); add('LDY','abs',[(0xAC,'4')]); add('LDY','abx',[(0xBC,'4*')])
add('STX','zp',[(0x86,'3')]); add('STX','zpy',[(0x96,'4')]); add('STX','abs',[(0x8E,'4')])
add('STY','zp',[(0x84,'3')]); add('STY','zpx',[(0x94,'4')]); add('STY','abs',[(0x8C,'4')])
add('PHA','imp',[(0x48,'3')]); add('PHP','imp',[(0x08,'3')]); add('PLA','imp',[(0x68,'4')]); add('PLP','imp',[(0x28,'4')])
add('RTI','imp',[(0x40,'6')]); add('RTS','imp',[(0x60,'6')])
# unofficial
for op in [0x1A,0x3A,0x5A,0x7A,0xDA,0xFA]: add('NOP','imp',[(op,'2')])
for op in [0x80,0x82,0x89,0xC2,0xE2]: add('NOPR','imm',[(op,'2')])
for op in [0x04,0x44,0x64]: add('NOPR','zp',[(op,'3')])
for op in [0x14,0x34,0x54,0x74,0xD4,0xF4]: add('NOPR','zpx',[(op,'4')])
add('NOPR','abs',[(0x0C,'4')])
for op in [0x1C,0x3C,0x5C,0x7C,0xDC,0xFC]: add('NOPR','abx',[(op,'4*')])
add('LAX','zp',[(0xA7,'3')]); add('LAX','zpy',[(0xB7,'4')]); add('LAX','abs',[(0xAF,'4')]); add('LAX','aby',[(0xBF,'4*')]); add('LAX','izx',[(0xA3,'6')]); add('LAX','izy',[(0xB3,'5*')]); add('LAX','imm',[(0xAB,'2')])
add('SAX','zp',[(0x87,'3')]); add('SAX','zpy',[(0x97,'4')]); add('SAX','abs',[(0x8F,'4')]); add('SAX','izx',[(0x83,'6')])
add('SBC','imm',[(0xEB,'2')])
for mn,b in [('SLO',0x00),('RLA',0x20),('SRE',0x40),('RRA',0x60),('DCP',0xC0),('ISB',0xE0)]:
    for op,m,c in [(b+0x07,'zp','5'),(b+0x17,'zpx','6'),(b+0x0F,'abs','6'),(b+0x1F,'abx','7'),(b+0x1B,'aby','7'),(b+0x03,'izx','8'),(b+0x13,'izy','8')]:
        add(mn,m,[(op,c)])
add('ANC','imm',[(0x0B,'2'),(0x2B,'2')]); add('ALR','imm',[(0x4B,'2')]); add('ARR','imm',[(0x6B,'2')]); add('AXS','imm',[(0xCB,'2')])
for op in [0x02,0x12,0x22,0x32,0x42,0x52,0x62,0x72,0x92,0xB2,0xD2,0xF2]: add('KIL','imp',[(op,'2')])
# remaining unstable ops -> treat as NOP with operand skipping where known
for op,m,c in [(0x9C,'abx','5'),(0x9E,'aby','5'),(0x93,'izy','6'),(0x9F,'aby','5'),(0x9B,'aby','5'),(0xBB,'aby','4*'),(0x8B,'imm','2')]:
    add('NOPR',m,[(op,c)])
assert len(T)==256, (len(T), [hex(i) for i in range(256) if i not in T])

MODE = {
 'imp': '',
 'imm': 'local a = PC; PC = (PC + 1) % 65536',
 'zp':  'local a = read(PC); PC = (PC + 1) % 65536',
 'zpx': 'local a = (read(PC) + X) % 256; PC = (PC + 1) % 65536',
 'zpy': 'local a = (read(PC) + Y) % 256; PC = (PC + 1) % 65536',
 'abs': 'local a = read(PC) + read((PC + 1) % 65536) * 256; PC = (PC + 2) % 65536',
 'abx': 'local b = read(PC) + read((PC + 1) % 65536) * 256; PC = (PC + 2) % 65536; local a = (b + X) % 65536{PEN}',
 'aby': 'local b = read(PC) + read((PC + 1) % 65536) * 256; PC = (PC + 2) % 65536; local a = (b + Y) % 65536{PEN}',
 'izx': 'local z = (read(PC) + X) % 256; PC = (PC + 1) % 65536; local a = read(z) + read((z + 1) % 256) * 256',
 'izy': 'local z = read(PC); PC = (PC + 1) % 65536; local b = read(z) + read((z + 1) % 256) * 256; local a = (b + Y) % 65536{PEN}',
 'ind': 'local p = read(PC) + read((PC + 1) % 65536) * 256; PC = (PC + 2) % 65536; local a = read(p) + read(p - p % 256 + (p + 1) % 256) * 256',
 'rel': 'local o = read(PC); PC = (PC + 1) % 65536; if o >= 128 then o = o - 256 end',
}
PEN = '; if (b - b % 256) ~= (a - a % 256) then cyc = cyc + 1 end'
def br(cond):
    return ('if %s then local t = (PC + o) %% 65536; cyc = cyc + 1; '
            'if (t - t %% 256) ~= (PC - PC %% 256) then cyc = cyc + 1 end; PC = t end') % cond
ADC = ('local s = A + m + C; V = ((A < 128) == (m < 128) and (A < 128) ~= ((s % 256) < 128)) and 1 or 0; '
       'C = s >= 256 and 1 or 0; A = s % 256; NZ = A')
OPS = {
 'LDA': 'A = read(a); NZ = A', 'LDX': 'X = read(a); NZ = X', 'LDY': 'Y = read(a); NZ = Y',
 'LAX': 'A = read(a); X = A; NZ = A',
 'STA': 'write(a, A)', 'STX': 'write(a, X)', 'STY': 'write(a, Y)', 'SAX': 'write(a, AND[A * 256 + X])',
 'ORA': 'A = OR[A * 256 + read(a)]; NZ = A', 'AND': 'A = AND[A * 256 + read(a)]; NZ = A',
 'EOR': 'A = XOR[A * 256 + read(a)]; NZ = A',
 'ADC': 'local m = read(a); ' + ADC,
 'SBC': 'local m = 255 - read(a); ' + ADC,
 'CMP': 'local m = read(a); C = A >= m and 1 or 0; NZ = (A - m) % 256',
 'CPX': 'local m = read(a); C = X >= m and 1 or 0; NZ = (X - m) % 256',
 'CPY': 'local m = read(a); C = Y >= m and 1 or 0; NZ = (Y - m) % 256',
 'BIT': 'local m = read(a); Zb = AND[A * 256 + m]; V = (m % 128 >= 64) and 1 or 0; Nb = m >= 128 and 1 or 0; NZ = -1',
 'INC': 'local m = (read(a) + 1) % 256; write(a, m); NZ = m',
 'DEC': 'local m = (read(a) + 255) % 256; write(a, m); NZ = m',
 'ASL': 'local m = read(a) * 2; C = m >= 256 and 1 or 0; m = m % 256; write(a, m); NZ = m',
 'LSR': 'local m = read(a); C = m % 2; m = (m - C) / 2; write(a, m); NZ = m',
 'ROL': 'local m = read(a) * 2 + C; C = m >= 256 and 1 or 0; m = m % 256; write(a, m); NZ = m',
 'ROR': 'local m = read(a); local nc = m % 2; m = (m - nc) / 2 + C * 128; C = nc; write(a, m); NZ = m',
 'ASLA': 'A = A * 2; C = A >= 256 and 1 or 0; A = A % 256; NZ = A',
 'LSRA': 'C = A % 2; A = (A - C) / 2; NZ = A',
 'ROLA': 'A = A * 2 + C; C = A >= 256 and 1 or 0; A = A % 256; NZ = A',
 'RORA': 'local nc = A % 2; A = (A - nc) / 2 + C * 128; C = nc; NZ = A',
 'SLO': 'local m = read(a) * 2; C = m >= 256 and 1 or 0; m = m % 256; write(a, m); A = OR[A * 256 + m]; NZ = A',
 'RLA': 'local m = read(a) * 2 + C; C = m >= 256 and 1 or 0; m = m % 256; write(a, m); A = AND[A * 256 + m]; NZ = A',
 'SRE': 'local m = read(a); C = m % 2; m = (m - C) / 2; write(a, m); A = XOR[A * 256 + m]; NZ = A',
 'RRA': 'local m = read(a); local nc = m % 2; m = (m - nc) / 2 + C * 128; C = nc; write(a, m); ' + ADC,
 'DCP': 'local m = (read(a) + 255) % 256; write(a, m); C = A >= m and 1 or 0; NZ = (A - m) % 256',
 'ISB': 'local m = (read(a) + 1) % 256; write(a, m); m = 255 - m; ' + ADC,
 'ANC': 'A = AND[A * 256 + read(a)]; NZ = A; C = A >= 128 and 1 or 0',
 'ALR': 'A = AND[A * 256 + read(a)]; C = A % 2; A = (A - C) / 2; NZ = A',
 'ARR': 'A = AND[A * 256 + read(a)]; A = (A - A % 2) / 2 + C * 128; NZ = A; C = A >= 64 and A % 128 >= 64 and 1 or (A % 128 >= 64 and 1 or 0); local b6 = (A % 128 >= 64) and 1 or 0; local b5 = (A % 64 >= 32) and 1 or 0; C = b6; V = (b6 + b5) % 2',
 'AXS': 'local m = read(a); local t = AND[A * 256 + X]; C = t >= m and 1 or 0; X = (t - m) % 256; NZ = X',
 'NOP': '', 'NOPR': 'read(a)', 'KIL': 'PC = (PC + 65535) % 65536',
 'BCC': br('C == 0'), 'BCS': br('C == 1'), 'BEQ': br('ZF()'), 'BNE': br('not ZF()'),
 'BMI': br('NF()'), 'BPL': br('not NF()'), 'BVC': br('V == 0'), 'BVS': br('V == 1'),
 'CLC': 'C = 0', 'SEC': 'C = 1', 'CLI': 'I = 0', 'SEI': 'I = 1', 'CLD': 'D = 0', 'SED': 'D = 1', 'CLV': 'V = 0',
 'DEX': 'X = (X + 255) % 256; NZ = X', 'DEY': 'Y = (Y + 255) % 256; NZ = Y',
 'INX': 'X = (X + 1) % 256; NZ = X', 'INY': 'Y = (Y + 1) % 256; NZ = Y',
 'TAX': 'X = A; NZ = X', 'TAY': 'Y = A; NZ = Y', 'TXA': 'A = X; NZ = A', 'TYA': 'A = Y; NZ = A',
 'TSX': 'X = S; NZ = X', 'TXS': 'S = X',
 'JMP': 'PC = a',
 'JSR': 'local r = (PC + 65535) % 65536; push((r - r % 256) / 256); push(r % 256); PC = a',
 'RTS': 'local lo = pull(); PC = (lo + pull() * 256 + 1) % 65536',
 'RTI': 'setP(pull()); local lo = pull(); PC = lo + pull() * 256',
 'PHA': 'push(A)', 'PHP': 'push(getP(16))', 'PLA': 'A = pull(); NZ = A', 'PLP': 'setP(pull())',
 'BRK': 'PC = (PC + 1) % 65536; push((PC - PC % 256) / 256); push(PC % 256); push(getP(16)); I = 1; PC = read(0xFFFE) + read(0xFFFF) * 256',
}
out = []
w = out.append
w('-- ForeverArcade 6502 CPU. GENERATED by tools/gen_cpu.py; edit the generator, not this file.')
w('local _, FA = ...')
w('local AND, OR, XOR = FA.AND, FA.OR, FA.XOR')
w('function FA.NewCPU(read, write, jb)')
w('  local A, X, Y, S, PC = 0, 0, 0, 0xFD, 0')
w('  local C, I, D, V = 0, 1, 0, 0')
w('  -- N and Z are derived from NZ (last result). When NZ == -1, Nb/Zb hold them (after BIT/PLP).')
w('  local NZ, Nb, Zb = 0, 0, 0')
w('  local cyc = 0')
w('  local function ZF() if NZ == -1 then return Zb == 0 end return NZ == 0 end')
w('  local function NF() if NZ == -1 then return Nb == 1 end return NZ >= 128 end')
w('  local function getP(b) return C + (ZF() and 2 or 0) + I * 4 + D * 8 + b + 32 + V * 64 + (NF() and 128 or 0) end')
w('  local function setP(p) C = p % 2; Zb = (p % 4 >= 2) and 0 or 1; I = (p % 8 >= 4) and 1 or 0; D = (p % 16 >= 8) and 1 or 0; V = (p % 128 >= 64) and 1 or 0; Nb = p >= 128 and 1 or 0; NZ = -1 end')
w('  local function push(v) write(256 + S, v); S = (S + 255) % 256 end')
w('  local function pull() S = (S + 1) % 256; return read(256 + S) end')
w('  local ops = {}')
w('  local CYC = {}')
for op in range(256):
    mn, mode, c, pen = T[op]
    code = MODE[mode].replace('{PEN}', PEN if pen else '')
    body = OPS[mn]
    w('  CYC[%d] = %d -- %s %s' % (op, c, mn, mode))
    w('  ops[%d] = function() %s%s%s end' % (op, code, '; ' if code and body else '', body))

# ---------------------------------------------------------------- block recompiler tables
STOP = {'BRK', 'RTI', 'PHP', 'PLP', 'CLI', 'SEI', 'KIL'}
LENS = {'imp': 1, 'imm': 2, 'zp': 2, 'zpx': 2, 'zpy': 2, 'abs': 3, 'abx': 3, 'aby': 3, 'izx': 2, 'izy': 2, 'ind': 3, 'rel': 2}
BRC = {'BCC': 'C == 0', 'BCS': 'C == 1', 'BEQ': '(NZ == 0 or (NZ == -1 and Zb == 0))',
       'BNE': 'not (NZ == 0 or (NZ == -1 and Zb == 0))', 'BMI': '(NZ >= 128 or (NZ == -1 and Nb == 1))',
       'BPL': 'not (NZ >= 128 or (NZ == -1 and Nb == 1))', 'BVC': 'V == 0', 'BVS': 'V == 1'}
def lq(x): return '"' + x.replace('\\', '\\\\').replace('"', '\\"') + '"'
w('  -- ---------------------------------------------------------------- block recompiler')
w('  -- Straight-line runs of ROM code become Lua functions (operands are constants, RAM is a')
w('  -- table access, flags stay in locals). A block only runs whole when it fits in the budget,')
w('  -- and ends after any store that could reach I/O or a mapper, so instruction boundaries,')
w('  -- interrupts and cycle counts are exactly those of the interpreter above.')
w('  local JK, JM, JB, JC, JPEN, JW = {}, {}, {}, {}, {}, {}')
for op in range(256):
    mn, mode, c, pen = T[op]
    if mn in STOP: kind = 'stop'
    elif mode == 'rel': kind = 'br'
    elif mn == 'JMP' and mode == 'abs': kind = 'jmp'
    elif mn == 'JMP': kind = 'jmpi'
    elif mn == 'JSR': kind = 'jsr'
    elif mn == 'RTS': kind = 'rts'
    else: kind = 'op'
    body = OPS[mn]
    if kind == 'br': body = BRC[mn]
    writes = 'write(a,' in body or mn in ('PHA',)
    body = body.replace('read(a)', '@R')
    import re as _re
    body = _re.sub(r'write\(a, ([^)]*)\)', r'@W(\1)', body)
    body = body.replace('push(A)', 'ram[256 + S] = A; S = (S + 255) % 256')
    body = body.replace('A = pull()', 'S = (S + 1) % 256; A = ram[256 + S]')
    w('  JK[%d], JM[%d], JC[%d], JPEN[%d], JW[%d], JB[%d] = "%s", "%s", %d, %s, %s, %s' % (
        op, op, op, op, op, op, kind, mode, c, 'true' if pen else 'false', 'true' if writes else 'false', lq(body)))
w(r"""  local JLEN = { imp = 1, imm = 2, zp = 2, zpx = 2, zpy = 2, abs = 3, abx = 3, aby = 3, izx = 2, izy = 2, ind = 3, rel = 2 }
  local REGS = "A, X, Y, S, C, I, D, V, NZ, Nb, Zb, cyc"
  local fnC, maxC, pureC = {}, {}, {}
  local nBlocks = 0
  local jitStats = { compiled = 0, blocksRun = 0, idleCycles = 0, interp = 0, noFit = 0 }
  local function syncCyc(c) cyc = c end
  local codeByte = jb and jb.codeByte
  local ramT = jb and jb.ram
  local fmt = string.format
  -- compile the block starting at pc; false when its first instruction can't be compiled
  local function compile(key, pc0)
    local out, maxc, pure, n = {}, 0, true, 0
    local pc = pc0
    local slotEnd = pc0 - (pc0 - 0x8000) % 8192 + 8191
    local tail
    while true do
      local op = codeByte(pc)
      local kind, mode = JK[op], JM[op]
      local len = JLEN[mode]
      if kind == "stop" or pc + len - 1 > slotEnd or n >= 24 then tail = fmt("return %s, %d", REGS, pc); break end
      local b1 = len >= 2 and codeByte(pc + 1) or 0
      local b2 = len >= 3 and codeByte(pc + 2) or 0
      local nxt = pc + len
      n = n + 1
      maxc = maxc + JC[op] + (JPEN[op] and 1 or 0)
      local pre = fmt("cyc = cyc + %d", JC[op])
      if kind == "br" then
        local o = b1 >= 128 and b1 - 256 or b1
        local t = (nxt + o) % 65536
        local extra = 1 + (((t - t % 256) ~= (nxt - nxt % 256)) and 1 or 0)
        maxc = maxc + extra
        out[#out + 1] = pre
        tail = fmt("if %s then cyc = cyc + %d; return %s, %d end\n return %s, %d", JB[op], extra, REGS, t, REGS, nxt % 65536)
        break
      elseif kind == "jmp" then
        out[#out + 1] = pre
        tail = fmt("return %s, %d", REGS, b1 + b2 * 256)
        break
      elseif kind == "jmpi" then
        local p = b1 + b2 * 256
        out[#out + 1] = pre
        tail = fmt("local t = read(%d) + read(%d) * 256\n return %s, t", p, p - p % 256 + (p + 1) % 256, REGS)
        break
      elseif kind == "jsr" then
        local r = (nxt + 65535) % 65536
        pure = false
        out[#out + 1] = pre .. fmt("\n ram[256 + S] = %d; S = (S + 255) %% 256; ram[256 + S] = %d; S = (S + 255) %% 256",
          (r - r % 256) / 256, r % 256)
        tail = fmt("return %s, %d", REGS, b1 + b2 * 256)
        break
      elseif kind == "rts" then
        out[#out + 1] = pre .. "\n S = (S + 1) % 256; local lo = ram[256 + S]; S = (S + 1) % 256"
        tail = fmt("return %s, (lo + ram[256 + S] * 256 + 1) %% 65536", REGS)
        break
      end
      -- an ordinary instruction: address, then the body with reads/writes filled in
      local addr, rd, wrIn, generic = "", nil, nil, false
      if mode == "imm" then rd = tostring(b1)
      elseif mode == "zp" then rd = fmt("ram[%d]", b1); wrIn = rd
      elseif mode == "zpx" or mode == "zpy" then
        addr = fmt("local a = (%d + %s) %% 256", b1, mode == "zpx" and "X" or "Y"); rd = "ram[a]"; wrIn = rd
      elseif mode == "abs" then
        local a = b1 + b2 * 256
        if a < 0x2000 then rd = fmt("ram[%d]", a % 2048); wrIn = rd
        else addr = fmt("local a = %d", a); rd = "read(a)"; generic = true end
      elseif mode == "abx" or mode == "aby" then
        local b = b1 + b2 * 256
        addr = fmt("local a = (%d + %s) %% 65536", b, mode == "abx" and "X" or "Y")
        if JPEN[op] then addr = addr .. fmt("; if (a - a %% 256) ~= %d then cyc = cyc + 1 end", b - b % 256) end
        if b + 255 < 0x2000 then rd = "ram[a % 2048]"; wrIn = rd
        else rd = "read(a)"; generic = true end
      elseif mode == "izx" then
        addr = fmt("local z = (%d + X) %% 256; local a = ram[z] + ram[(z + 1) %% 256] * 256", b1)
        rd = "read(a)"; generic = true
      elseif mode == "izy" then
        addr = fmt("local b = ram[%d] + ram[%d] * 256; local a = (b + Y) %% 65536", b1, (b1 + 1) % 256)
        if JPEN[op] then addr = addr .. "; if (b - b % 256) ~= (a - a % 256) then cyc = cyc + 1 end" end
        rd = "read(a)"; generic = true
      end
      local body = JB[op]
      local function esc(x) return (x:gsub("%%", "%%%%")) end
      if rd then body = body:gsub("@R", esc(rd)) end
      local stops = false
      if JW[op] then
        pure = false
        if generic then
          body = body:gsub("@W%(([^)]*)%)", "syncCyc(cyc); write(a, %1)")
          stops = true
        elseif wrIn then
          body = body:gsub("@W%(([^)]*)%)", esc(wrIn) .. " = %1")
        end
      end
      local seg = { pre }
      if addr ~= "" then seg[#seg + 1] = addr end
      if body ~= "" then seg[#seg + 1] = body end
      out[#out + 1] = "do " .. table.concat(seg, "; ") .. " end"
      if stops then tail = fmt("return %s, %d", REGS, nxt % 65536); break end
      -- the interpreter checks the budget before every instruction; so does the block
      out[#out + 1] = fmt("if cyc >= target then return %s, %d end", REGS, nxt % 65536)
      pc = nxt
    end
    if n == 0 then return false end
    local src = "local ram, read, write, syncCyc, AND, OR, XOR = ...\nreturn function(" .. REGS .. ", target)\n" ..
      table.concat(out, "\n") .. "\n" .. tail .. "\nend"
    local chunk, err = loadstring(src, "=nesblock")
    if not chunk then error("6502 block " .. pc0 .. ": " .. tostring(err) .. "\n" .. src) end
    local f = chunk(ramT, read, write, syncCyc, AND, OR, XOR)
    nBlocks = nBlocks + 1
    if nBlocks > 8000 then fnC, maxC, pureC, nBlocks = {}, {}, {}, 0 end -- keep memory bounded (a few MB)
    jitStats.compiled = jitStats.compiled + 1
    fnC[key], maxC[key], pureC[key] = f, maxc, pure
    return f
  end""")
w('''  local cpu = {}
  cpu.stall = 0
  -- Run until at least `budget` cycles have elapsed. Returns cycles used.
  cpu.jit = jb ~= nil
  cpu.idle = jb ~= nil
  cpu.jitStats = jitStats
  -- idle loops: a block that jumps back to its own start with every register unchanged and
  -- nothing written or volatile read (see jb.volatile) would do the same until the next event,
  -- and nothing can change inside one run() call (interrupts arrive between calls), so whole
  -- iterations up to the end of the budget are skipped by adding their cycles.
  local lastKey, lA, lX, lY, lS, lC, lD, lV, lNZ, lNb, lZb, lCyc, lVol
  function cpu.run(budget)
    local start = cyc
    local target = cyc + budget
    if cpu.stall > 0 then cyc = cyc + cpu.stall; cpu.stall = 0 end
    local jit, idle = cpu.jit and jb ~= nil, cpu.idle
    lastKey = nil
    while cyc < target do
      if cpu.nmiPending then
        cpu.nmiPending = false
        push((PC - PC % 256) / 256); push(PC % 256); push(getP(0)); I = 1
        PC = read(0xFFFA) + read(0xFFFB) * 256; cyc = cyc + 7
        lastKey = nil
      elseif I == 0 and cpu.irqLine and cpu.irqLine() then
        push((PC - PC % 256) / 256); push(PC % 256); push(getP(0)); I = 1
        PC = read(0xFFFE) + read(0xFFFF) * 256; cyc = cyc + 7
        lastKey = nil
      end
      local ran = false
      if jit and PC >= 0x8000 then
        local key = jb.codeKey(PC)
        local f = fnC[key]
        if f == nil then f = compile(key, PC) or false; fnC[key] = f end
        if f then
          local pc0 = PC
          A, X, Y, S, C, I, D, V, NZ, Nb, Zb, cyc, PC = f(A, X, Y, S, C, I, D, V, NZ, Nb, Zb, cyc, target)
          jitStats.blocksRun = jitStats.blocksRun + 1
          ran = true
          if cpu.stall > 0 then cyc = cyc + cpu.stall; cpu.stall = 0 end
          if idle and PC == pc0 and pureC[key] then
            local vol = jb.volatile
            if lastKey == key and A == lA and X == lX and Y == lY and S == lS and C == lC and D == lD and V == lV
               and NZ == lNZ and Nb == lNb and Zb == lZb and vol == lVol and not cpu.nmiPending then
              local it = cyc - lCyc
              if it > 0 then
                local k = math.floor((target - cyc) / it)
                if k > 0 then cyc = cyc + k * it; jitStats.idleCycles = jitStats.idleCycles + k * it end
              end
            end
            lastKey, lA, lX, lY, lS, lC, lD, lV, lNZ, lNb, lZb, lCyc, lVol = key, A, X, Y, S, C, D, V, NZ, Nb, Zb, cyc, vol
          else
            lastKey = nil
          end
        end
      end
      if not ran then
        jitStats.interp = jitStats.interp + 1
        local op = read(PC)
        PC = (PC + 1) % 65536
        cyc = cyc + CYC[op]
        ops[op]()
        if cpu.stall > 0 then cyc = cyc + cpu.stall; cpu.stall = 0 end
        lastKey = nil
      end
    end
    return cyc - start
  end
  function cpu.step()
    local op = read(PC); PC = (PC + 1) % 65536; cyc = cyc + CYC[op]; ops[op]()
  end
  function cpu.reset()
    S = (S + 253) % 256; I = 1
    PC = read(0xFFFC) + read(0xFFFD) * 256; cyc = cyc + 7
  end
  function cpu.getState()
    return {A, X, Y, S, PC, getP(0), cyc}
  end
  function cpu.setState(t)
    A, X, Y, S, PC = t[1], t[2], t[3], t[4], t[5]; setP(t[6]); cyc = t[7]
  end
  function cpu.cycles() return cyc end
  function cpu.setPC(p) PC = p end
  return cpu
end
''')
open(sys.argv[1], 'w').write('\n'.join(out))
print("ops", len(T))
