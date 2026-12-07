-- Forever Arcade 65816 CPU (SNES) - block recompiler.
-- Runs of instructions are translated into specialised Lua functions, keyed by their address and
-- the E/M/X/D flags they were compiled for, then cached. Operands, addresses of the instructions and
-- register widths become constants in the generated code. A block with maxLen = 1 is an interpreter.
local _, FA = ...
local floor, format, concat = math.floor, string.format, table.concat
local AND, OR, XOR = FA.AND, FA.OR, FA.XOR

local REGS = "A, X, Y, SP, D, DB, PB, C, Z, I, DF, XF, MF, V, N, E, cyc"

-- ------------------------------------------------------------------ opcode table
local OP = {}
local function def(op, name, mode) OP[op] = { name, mode or "imp" } end
do
  local g1 = { [0x01] = "dpxi", [0x03] = "sr", [0x05] = "dp", [0x07] = "dpil", [0x09] = "imm", [0x0D] = "abs",
               [0x0F] = "long", [0x11] = "dpiy", [0x12] = "dpi", [0x13] = "sriy", [0x15] = "dpx", [0x17] = "dpily",
               [0x19] = "absy", [0x1D] = "absx", [0x1F] = "longx" }
  for base, name in pairs({ [0x00] = "ORA", [0x20] = "AND", [0x40] = "EOR", [0x60] = "ADC", [0x80] = "STA",
                            [0xA0] = "LDA", [0xC0] = "CMP", [0xE0] = "SBC" }) do
    for off, mode in pairs(g1) do
      if not (name == "STA" and mode == "imm") then def(base + off, name, mode) end
    end
  end
  for base, name in pairs({ [0x00] = "ASL", [0x20] = "ROL", [0x40] = "LSR", [0x60] = "ROR" }) do
    def(base + 0x06, name, "dp"); def(base + 0x0A, name, "acc"); def(base + 0x0E, name, "abs")
    def(base + 0x16, name, "dpx"); def(base + 0x1E, name, "absx")
  end
  def(0xE6, "INC", "dp"); def(0xEE, "INC", "abs"); def(0xF6, "INC", "dpx"); def(0xFE, "INC", "absx"); def(0x1A, "INC", "acc")
  def(0xC6, "DEC", "dp"); def(0xCE, "DEC", "abs"); def(0xD6, "DEC", "dpx"); def(0xDE, "DEC", "absx"); def(0x3A, "DEC", "acc")
  def(0x04, "TSB", "dp"); def(0x0C, "TSB", "abs"); def(0x14, "TRB", "dp"); def(0x1C, "TRB", "abs")
  def(0x24, "BIT", "dp"); def(0x2C, "BIT", "abs"); def(0x34, "BIT", "dpx"); def(0x3C, "BIT", "absx"); def(0x89, "BIT", "imm")
  def(0xA2, "LDX", "immx"); def(0xA6, "LDX", "dp"); def(0xAE, "LDX", "abs"); def(0xB6, "LDX", "dpy"); def(0xBE, "LDX", "absy")
  def(0xA0, "LDY", "immx"); def(0xA4, "LDY", "dp"); def(0xAC, "LDY", "abs"); def(0xB4, "LDY", "dpx"); def(0xBC, "LDY", "absx")
  def(0x86, "STX", "dp"); def(0x8E, "STX", "abs"); def(0x96, "STX", "dpy")
  def(0x84, "STY", "dp"); def(0x8C, "STY", "abs"); def(0x94, "STY", "dpx")
  def(0x64, "STZ", "dp"); def(0x74, "STZ", "dpx"); def(0x9C, "STZ", "abs"); def(0x9E, "STZ", "absx")
  def(0xE0, "CPX", "immx"); def(0xE4, "CPX", "dp"); def(0xEC, "CPX", "abs")
  def(0xC0, "CPY", "immx"); def(0xC4, "CPY", "dp"); def(0xCC, "CPY", "abs")
  for op, name in pairs({ [0x10] = "BPL", [0x30] = "BMI", [0x50] = "BVC", [0x70] = "BVS", [0x90] = "BCC",
                          [0xB0] = "BCS", [0xD0] = "BNE", [0xF0] = "BEQ", [0x80] = "BRA" }) do def(op, name, "rel") end
  def(0x82, "BRL", "rell")
  for op, name in pairs({ [0x18] = "CLC", [0x38] = "SEC", [0x58] = "CLI", [0x78] = "SEI", [0xB8] = "CLV", [0xD8] = "CLD",
                          [0xF8] = "SED", [0xAA] = "TAX", [0xA8] = "TAY", [0xBA] = "TSX", [0x8A] = "TXA", [0x9A] = "TXS",
                          [0x98] = "TYA", [0x9B] = "TXY", [0xBB] = "TYX", [0x5B] = "TCD", [0x7B] = "TDC", [0x1B] = "TCS",
                          [0x3B] = "TSC", [0xEB] = "XBA", [0xFB] = "XCE", [0xE8] = "INX", [0xCA] = "DEX", [0xC8] = "INY",
                          [0x88] = "DEY", [0xEA] = "NOP", [0xCB] = "WAI", [0xDB] = "STP",
                          [0x48] = "PHA", [0x68] = "PLA", [0xDA] = "PHX", [0xFA] = "PLX", [0x5A] = "PHY", [0x7A] = "PLY",
                          [0x08] = "PHP", [0x28] = "PLP", [0x8B] = "PHB", [0xAB] = "PLB", [0x4B] = "PHK", [0x0B] = "PHD",
                          [0x2B] = "PLD", [0x60] = "RTS", [0x6B] = "RTL", [0x40] = "RTI" }) do def(op, name, "imp") end
  def(0x42, "WDM", "sig"); def(0x00, "BRK", "sig"); def(0x02, "COP", "sig")
  def(0xF4, "PEA", "abs"); def(0xD4, "PEI", "dp"); def(0x62, "PER", "rell")
  def(0x4C, "JMP", "abs"); def(0x5C, "JML", "long"); def(0x6C, "JMPI", "abs"); def(0x7C, "JMPIX", "abs")
  def(0xDC, "JMLI", "abs"); def(0x20, "JSR", "abs"); def(0xFC, "JSRIX", "abs"); def(0x22, "JSL", "long")
  def(0xC2, "REP", "imm8"); def(0xE2, "SEP", "imm8")
  def(0x44, "MVP", "mv"); def(0x54, "MVN", "mv")
end
FA.OP65816 = OP

local LEN = { imp = 0, acc = 0, imm8 = 1, sig = 1, rel = 1, rell = 2, mv = 2, dp = 1, dpx = 1, dpy = 1, dpi = 1,
              dpxi = 1, dpiy = 1, dpil = 1, dpily = 1, sr = 1, sriy = 1, abs = 2, absx = 2, absy = 2, long = 3, longx = 3 }
local DPMODE = { dp = true, dpx = true, dpy = true, dpi = true, dpxi = true, dpiy = true, dpil = true, dpily = true }
local BANK0 = { dp = true, dpx = true, dpy = true, sr = true } -- 16-bit accesses wrap inside bank 0

local G1R = { dpxi = 6, sr = 4, dp = 3, dpil = 6, imm = 2, abs = 4, long = 5, dpiy = 5, dpi = 5, sriy = 7, dpx = 4,
              dpily = 6, absy = 4, absx = 4, longx = 5 }
-- store base cycles; the indexed modes get their always-taken extra cycle from ea("w")
local G1W = { dpxi = 6, sr = 4, dp = 3, dpil = 6, abs = 4, long = 5, dpiy = 5, dpi = 5, sriy = 7, dpx = 4, dpily = 6,
              absy = 4, absx = 4, longx = 5 }
local RMWC = { dp = 5, dpx = 6, abs = 6, absx = 7 }
local LOGIC = { ORA = { "OR", "bor16" }, AND = { "AND", "band16" }, EOR = { "XOR", "bxor16" } }
local BR = { BPL = "N == 0", BMI = "N == 1", BVC = "V == 0", BVS = "V == 1", BCC = "C == 0", BCS = "C == 1",
             BNE = "Z == 0", BEQ = "Z == 1" }

-- ------------------------------------------------------------------ code generation
-- Generates the body of a block starting at pb:pc for the given static flags.
local WRITES = { STA = true, STX = true, STY = true, STZ = true, ASL = true, LSR = true, ROL = true, ROR = true,
                 INC = true, DEC = true, TSB = true, TRB = true, PHA = true, PHX = true, PHY = true, PHP = true,
                 PHB = true, PHK = true, PHD = true, PEA = true, PEI = true, PER = true }
-- ram: true when the block lives in RAM and may be overwritten while running (self-modifying code)
local function gen(peek, pb, pc, e, mf, xf, df, maxLen, ram)
  local out = {}
  local function w(s) out[#out + 1] = s end
  local pend = 0 -- static cycles accumulated so far in this block
  local function ret(pcExpr, extra)
    local c = pend + (extra or 0)
    return format("return A, X, Y, SP, D, DB, PB, C, Z, I, DF, XF, MF, V, N, E, cyc + %d, %s", c, pcExpr)
  end
  local function nz8(x) return format("Z = (%s == 0) and 1 or 0; N = (%s >= 128) and 1 or 0", x, x) end
  local function nz16(x) return format("Z = (%s == 0) and 1 or 0; N = (%s >= 32768) and 1 or 0", x, x) end
  local function nzw(x, wide) return wide and nz16(x) or nz8(x) end
  local base = pb * 65536
  local count = 0
  local done = false
  local lastAddr = pc
  -- stack helpers (old = 6502-style, wraps in page 1 in emulation; new = 16-bit, fixed up after)
  local function push8(v, new)
    if e == 1 and not new then return format("wr(SP, %s); SP = 256 + (SP + 255) %% 256", v) end
    return format("wr(SP, %s); SP = (SP + 65535) %% 65536", v)
  end
  local function pull8(dst, new)
    if e == 1 and not new then return format("SP = 256 + (SP + 1) %% 256; %s = rd(SP)", dst) end
    return format("SP = (SP + 1) %% 65536; %s = rd(SP)", dst)
  end
  local function push16(v, new) return push8(format("floor(%s / 256)", v), new) .. "; " .. push8(format("%s %% 256", v), new) end
  local function pull16(dst, new)
    return pull8("t", new) .. "; " .. pull8("v", new) .. format("; %s = t + v * 256", dst)
  end
  local fixSP = (e == 1) and "SP = 256 + SP % 256" or nil
  local GETP = "C + Z * 2 + I * 4 + DF * 8 + XF * 16 + MF * 32 + V * 64 + N * 128"
  local function setP(v)
    local s = format("C = %s %% 2; Z = floor(%s / 2) %% 2; I = floor(%s / 4) %% 2; DF = floor(%s / 8) %% 2; V = floor(%s / 64) %% 2; N = floor(%s / 128)", v, v, v, v, v, v)
    if e == 0 then
      s = s .. format("; XF = floor(%s / 16) %% 2; MF = floor(%s / 32) %% 2; if XF == 1 then X = X %% 256; Y = Y %% 256 end", v, v)
    end
    return s
  end

  while not done and count < maxLen do
    local at = pc
    local opc = peek(base + pc)
    local def_ = OP[opc]
    local name, mode = def_[1], def_[2]
    local len = LEN[mode] or 0
    if mode == "imm" then len = (mf == 1) and 1 or 2 end
    if mode == "immx" then len = (xf == 1) and 1 or 2 end
    local o = 0
    for k = len, 1, -1 do o = o * 256 + peek(base + (pc + k) % 65536) end
    local npc = (pc + 1 + len) % 65536
    lastAddr = (pc + len) % 65536
    count = count + 1
    w(format("-- %06X %s %s", base + at, name, mode))
    local M8, X8 = mf == 1, xf == 1
    local amask = M8 and 256 or 65536
    local xmask = X8 and 256 or 65536

    -- effective address; ptype: "r" read (page-cross penalty), "w" write/RMW (always penalty), nil none
    local function ea(ptype)
      local idx = (mode == "absx" or mode == "dpx") and "X" or "Y"
      if DPMODE[mode] then w("if D % 256 ~= 0 then cyc = cyc + 1 end") end
      if mode == "dp" then
        w(format("ea = (D + %d) %% 65536", o))
      elseif mode == "dpx" or mode == "dpy" then
        if e == 1 then
          w(format("if D %% 256 == 0 then ea = D + (%d + %s) %% 256 else ea = (D + %d + %s) %% 65536 end", o, idx, o, idx))
        else
          w(format("ea = (D + %d + %s) %% 65536", o, idx))
        end
      elseif mode == "dpi" or mode == "dpiy" then
        if e == 1 then
          w(format("p = (D + %d) %% 65536; if D %% 256 == 0 then t = D + (%d + 1) %% 256 else t = (p + 1) %% 65536 end", o, o))
        else
          w(format("p = (D + %d) %% 65536; t = (p + 1) %% 65536", o))
        end
        w("p = rd(p) + rd(t) * 256")
        if mode == "dpi" then w("ea = DB * 65536 + p")
        else
          w("ea = (DB * 65536 + p + Y) % 16777216")
          if ptype == "w" or not X8 then pend = pend + 1 elseif ptype == "r" then w("if p % 256 + Y >= 256 then cyc = cyc + 1 end") end
        end
      elseif mode == "dpxi" then
        if e == 1 then
          w(format("if D %% 256 == 0 then p = D + (%d + X) %% 256; t = D + (%d + X + 1) %% 256 else p = (D + %d + X) %% 65536; t = (p + 1) %% 65536 end", o, o, o))
        else
          w(format("p = (D + %d + X) %% 65536; t = (p + 1) %% 65536", o))
        end
        w("ea = DB * 65536 + rd(p) + rd(t) * 256")
      elseif mode == "dpil" or mode == "dpily" then
        w(format("p = (D + %d) %% 65536; ea = rd(p) + rd((p + 1) %% 65536) * 256 + rd((p + 2) %% 65536) * 65536", o))
        if mode == "dpily" then w("ea = (ea + Y) % 16777216") end
      elseif mode == "sr" then
        w(format("ea = (SP + %d) %% 65536", o))
      elseif mode == "sriy" then
        w(format("p = (SP + %d) %% 65536; ea = (DB * 65536 + rd(p) + rd((p + 1) %% 65536) * 256 + Y) %% 16777216", o))
      elseif mode == "abs" then
        w(format("ea = DB * 65536 + %d", o))
      elseif mode == "absx" or mode == "absy" then
        w(format("ea = (DB * 65536 + %d + %s) %% 16777216", o, idx))
        if ptype == "w" or (ptype == "r" and not X8) then pend = pend + 1
        elseif ptype == "r" then w(format("if %d + %s >= 256 then cyc = cyc + 1 end", o % 256, idx)) end
      elseif mode == "long" then
        w(format("ea = %d", o))
      elseif mode == "longx" then
        w(format("ea = (%d + X) %% 16777216", o))
      end
    end
    local function nxt() return BANK0[mode] and "(ea + 1) % 65536" or "(ea + 1) % 16777216" end
    local function rd16() return "rd(ea) + rd(" .. nxt() .. ") * 256" end
    local function wr16(v) return format("wr(ea, %s %% 256); wr(%s, floor(%s / 256))", v, nxt(), v) end
    -- value read for M-width or X-width operations
    local function readv(wide, ptype)
      if mode == "imm" or mode == "immx" then w(format("v = %d", o)) return end
      ea(ptype)
      if wide then w("v = " .. rd16()) else w("v = rd(ea)") end
    end

    if name == "LDA" or LOGIC[name] or name == "ADC" or name == "SBC" or name == "CMP" then
      pend = pend + G1R[mode] + (M8 and 0 or 1)
      readv(not M8, "r")
      if name == "LDA" then
        if M8 then w("A = A - A % 256 + v; " .. nz8("v")) else w("A = v; " .. nz16("A")) end
      elseif LOGIC[name] then
        local L = LOGIC[name]
        if M8 then w(format("t = A %% 256; r = %s[t * 256 + v]; A = A - t + r; ", L[1]) .. nz8("r"))
        else w(format("A = %s(A, v); ", L[2]) .. nz16("A")) end
      elseif name == "CMP" then
        if M8 then w("r = A % 256 - v") else w("r = A - v") end
        w(format("C = (r >= 0) and 1 or 0; r = r %% %d; ", amask) .. nzw("r", not M8))
      else -- ADC / SBC
        local sub = name == "SBC"
        if df == 1 then
          if M8 then w(format("t = A %% 256; r, C, V = dec8(t, v, C, %s); A = A - t + r; ", tostring(sub)) .. nz8("r"))
          else w(format("A, C, V = dec16(A, v, C, %s); ", tostring(sub)) .. nz16("A")) end
        else
          if M8 then
            if sub then w("v = 255 - v") end
            w("t = A % 256; r = t + v + C; V = ((t < 128) == (v < 128) and (t < 128) ~= (r % 256 < 128)) and 1 or 0; C = (r >= 256) and 1 or 0; r = r % 256; A = A - t + r; " .. nz8("r"))
          else
            if sub then w("v = 65535 - v") end
            w("r = A + v + C; V = ((A < 32768) == (v < 32768) and (A < 32768) ~= (r % 65536 < 32768)) and 1 or 0; C = (r >= 65536) and 1 or 0; A = r % 65536; " .. nz16("A"))
          end
        end
      end
    elseif name == "STA" then
      pend = pend + G1W[mode] + (M8 and 0 or 1)
      ea("w")
      if M8 then w("wr(ea, A % 256)") else w(wr16("A")) end
    elseif name == "STX" or name == "STY" or name == "STZ" then
      local reg = (name == "STX") and "X" or (name == "STY") and "Y" or "0"
      local wide = (name == "STZ") and not M8 or (name ~= "STZ" and not X8)
      local cyc0 = ({ dp = 3, dpx = 4, dpy = 4, abs = 4, absx = 5 })[mode]
      pend = pend + cyc0 + (wide and 1 or 0)
      ea(nil)
      if wide then w(wr16(reg)) else w(format("wr(ea, %s %% 256)", reg)) end
    elseif name == "LDX" or name == "LDY" or name == "CPX" or name == "CPY" then
      local reg = (name == "LDX" or name == "CPX") and "X" or "Y"
      local cyc0 = ({ immx = 2, dp = 3, dpx = 4, dpy = 4, abs = 4, absx = 4, absy = 4 })[mode]
      pend = pend + cyc0 + (X8 and 0 or 1)
      readv(not X8, "r")
      if name == "LDX" or name == "LDY" then
        w(format("%s = v; ", reg) .. nzw("v", not X8))
      else
        w(format("r = %s - v; C = (r >= 0) and 1 or 0; r = r %% %d; ", reg, xmask) .. nzw("r", not X8))
      end
    elseif name == "BIT" then
      local cyc0 = ({ imm = 2, dp = 3, abs = 4, dpx = 4, absx = 4 })[mode]
      pend = pend + cyc0 + (M8 and 0 or 1)
      readv(not M8, "r")
      if M8 then w("Z = (AND[(A % 256) * 256 + v] == 0) and 1 or 0")
      else w("Z = (band16(A, v) == 0) and 1 or 0") end
      if mode ~= "imm" then
        if M8 then w("N = (v >= 128) and 1 or 0; V = (v % 128 >= 64) and 1 or 0")
        else w("N = (v >= 32768) and 1 or 0; V = (v % 32768 >= 16384) and 1 or 0") end
      end
    elseif name == "ASL" or name == "LSR" or name == "ROL" or name == "ROR" or name == "INC" or name == "DEC"
        or name == "TSB" or name == "TRB" then
      local half = M8 and 128 or 32768
      local function op(src)
        if name == "ASL" then return format("r = %s * 2; C = (r >= %d) and 1 or 0; r = r %% %d", src, amask, amask)
        elseif name == "LSR" then return format("C = %s %% 2; r = (%s - C) / 2", src, src)
        elseif name == "ROL" then return format("r = %s * 2 + C; C = (r >= %d) and 1 or 0; r = r %% %d", src, amask, amask)
        elseif name == "ROR" then return format("t = %s %% 2; r = (%s - t) / 2 + C * %d; C = t", src, src, half)
        elseif name == "INC" then return format("r = (%s + 1) %% %d", src, amask)
        else return format("r = (%s + %d) %% %d", src, amask - 1, amask) end
      end
      if mode == "acc" then
        pend = pend + 2
        if M8 then w("v = A % 256; " .. op("v") .. "; A = A - v + r; " .. nz8("r"))
        else w(op("A") .. "; A = r; " .. nz16("r")) end
      else
        pend = pend + RMWC[mode] + (M8 and 0 or 2)
        ea(nil)
        w("v = " .. (M8 and "rd(ea)" or rd16()))
        if name == "TSB" or name == "TRB" then
          local a = M8 and "A % 256" or "A"
          if M8 then w(format("Z = (AND[(%s) * 256 + v] == 0) and 1 or 0", a)) else w("Z = (band16(A, v) == 0) and 1 or 0") end
          if name == "TSB" then
            w(M8 and format("r = OR[(%s) * 256 + v]", a) or "r = bor16(A, v)")
          else
            w(M8 and format("r = AND[v * 256 + 255 - %s]", a) or "r = band16(v, 65535 - A)")
          end
        else
          w(op("v") .. "; " .. nzw("r", not M8))
        end
        if M8 then w("wr(ea, r)") else w(wr16("r")) end
      end
    elseif name == "INX" or name == "DEX" or name == "INY" or name == "DEY" then
      pend = pend + 2
      local reg = (name == "INX" or name == "DEX") and "X" or "Y"
      local d = (name == "INX" or name == "INY") and 1 or (xmask - 1)
      w(format("%s = (%s + %d) %% %d; ", reg, reg, d, xmask) .. nzw(reg, not X8))
    elseif name == "TAX" or name == "TAY" then
      pend = pend + 2
      local reg = name == "TAX" and "X" or "Y"
      if X8 then w(format("%s = A %% 256; ", reg) .. nz8(reg)) else w(format("%s = A; ", reg) .. nz16(reg)) end
    elseif name == "TXA" or name == "TYA" then
      pend = pend + 2
      local reg = name == "TXA" and "X" or "Y"
      if M8 then w(format("t = %s %% 256; A = A - A %% 256 + t; ", reg) .. nz8("t")) else w(format("A = %s; ", reg) .. nz16("A")) end
    elseif name == "TXY" or name == "TYX" then
      pend = pend + 2
      local s, d = (name == "TXY") and "X" or "Y", (name == "TXY") and "Y" or "X"
      w(format("%s = %s; ", d, s) .. nzw(d, not X8))
    elseif name == "TSX" then
      pend = pend + 2
      if X8 then w("X = SP % 256; " .. nz8("X")) else w("X = SP; " .. nz16("X")) end
    elseif name == "TXS" then
      pend = pend + 2
      w(e == 1 and "SP = 256 + X % 256" or "SP = X")
    elseif name == "TCS" then
      pend = pend + 2
      w(e == 1 and "SP = 256 + A % 256" or "SP = A")
    elseif name == "TSC" then
      pend = pend + 2; w("A = SP; " .. nz16("A"))
    elseif name == "TCD" then
      pend = pend + 2; w("D = A; " .. nz16("D"))
    elseif name == "TDC" then
      pend = pend + 2; w("A = D; " .. nz16("A"))
    elseif name == "XBA" then
      pend = pend + 3; w("t = A % 256; A = t * 256 + (A - t) / 256; r = A % 256; " .. nz8("r"))
    elseif name == "CLC" or name == "SEC" or name == "CLI" or name == "SEI" or name == "CLV" or name == "CLD" or name == "SED" then
      pend = pend + 2
      local m = { CLC = "C = 0", SEC = "C = 1", CLI = "I = 0", SEI = "I = 1", CLV = "V = 0", CLD = "DF = 0", SED = "DF = 1" }
      w(m[name])
      if name == "CLD" then df = 0 elseif name == "SED" then df = 1 end
    elseif name == "REP" or name == "SEP" then
      pend = pend + 3
      local val = (name == "SEP") and 1 or 0
      local names = { [1] = "C", [2] = "Z", [4] = "I", [8] = "DF", [16] = "XF", [32] = "MF", [64] = "V", [128] = "N" }
      for b = 0, 7 do
        local bitv = 2 ^ b
        if floor(o / bitv) % 2 == 1 then
          local f = names[bitv]
          if not ((f == "XF" or f == "MF") and e == 1) then
            w(format("%s = %d", f, val))
            if f == "XF" then xf = val elseif f == "MF" then mf = val elseif f == "DF" then df = val end
          end
        end
      end
      if name == "SEP" and floor(o / 16) % 2 == 1 and e == 0 then w("X = X % 256; Y = Y % 256") end
    elseif name == "XCE" then
      pend = pend + 2
      w("t = C; C = E; E = t; if E == 1 then MF = 1; XF = 1; X = X % 256; Y = Y % 256; SP = 256 + SP % 256 end")
      w(ret(npc)); done = true
    elseif name == "NOP" then
      pend = pend + 2
    elseif name == "WDM" then
      pend = pend + 2
    elseif name == "PHA" or name == "PHX" or name == "PHY" then
      local reg = (name == "PHA") and "A" or (name == "PHX") and "X" or "Y"
      local wide = (name == "PHA") and not M8 or (name ~= "PHA" and not X8)
      pend = pend + 3 + (wide and 1 or 0)
      if wide then w(push16(reg)) else w(push8(reg .. " % 256")) end
    elseif name == "PLA" or name == "PLX" or name == "PLY" then
      local reg = (name == "PLA") and "A" or (name == "PLX") and "X" or "Y"
      local wide = (name == "PLA") and not M8 or (name ~= "PLA" and not X8)
      pend = pend + 4 + (wide and 1 or 0)
      if wide then w(pull16(reg) .. "; " .. nz16(reg))
      elseif reg == "A" then w(pull8("v") .. "; A = A - A % 256 + v; " .. nz8("v"))
      else w(pull8(reg) .. "; " .. nz8(reg)) end
    elseif name == "PHP" then
      pend = pend + 3; w(push8(GETP))
    elseif name == "PLP" then
      pend = pend + 4; w(pull8("v") .. "; " .. setP("v")); w(ret(npc)); done = true
    elseif name == "PHB" then
      pend = pend + 3; w(push8("DB"))
    elseif name == "PHK" then
      pend = pend + 3; w(push8("PB"))
    elseif name == "PLB" then
      pend = pend + 4; w(pull8("DB", true) .. "; " .. nz8("DB")); if fixSP then w(fixSP) end
    elseif name == "PHD" then
      pend = pend + 4; w(push16("D", true)); if fixSP then w(fixSP) end
    elseif name == "PLD" then
      pend = pend + 5; w(pull16("D", true) .. "; " .. nz16("D")); if fixSP then w(fixSP) end
    elseif name == "PEA" then
      pend = pend + 5; w(format("t = %d; ", o) .. push16("t", true)); if fixSP then w(fixSP) end
    elseif name == "PEI" then
      pend = pend + 6
      w("if D % 256 ~= 0 then cyc = cyc + 1 end")
      -- PEI reads its pointer without the emulation-mode page wrap (verified against the test suite)
      w(format("p = (D + %d) %% 65536; t = (p + 1) %% 65536", o))
      w("r = rd(p) + rd(t) * 256; " .. push16("r", true)); if fixSP then w(fixSP) end
    elseif name == "PER" then
      pend = pend + 6
      local rel = o >= 32768 and o - 65536 or o
      w(format("r = %d; ", (npc + rel) % 65536) .. push16("r", true)); if fixSP then w(fixSP) end
    elseif BR[name] or name == "BRA" then
      local rel = o >= 128 and o - 256 or o
      local target = (npc + rel) % 65536
      local cross = (e == 1 and floor(target / 256) ~= floor(npc / 256)) and 1 or 0
      pend = pend + 2
      if name == "BRA" then
        pend = pend + 1 + cross
        w(ret(target)); done = true
      else
        w(format("if %s then %s end", BR[name], ret(target, 1 + cross)))
      end
    elseif name == "BRL" then
      pend = pend + 4
      local rel = o >= 32768 and o - 65536 or o
      w(ret((npc + rel) % 65536)); done = true
    elseif name == "JMP" then
      pend = pend + 3; w(ret(o)); done = true
    elseif name == "JML" then
      pend = pend + 4; w(format("PB = %d", floor(o / 65536))); w(ret(o % 65536)); done = true
    elseif name == "JMPI" then
      pend = pend + 5; w(format("t = rd(%d) + rd(%d) * 256", o, (o + 1) % 65536)); w(ret("t")); done = true
    elseif name == "JMPIX" then
      pend = pend + 6
      w(format("p = (%d + X) %% 65536; t = rd(PB * 65536 + p) + rd(PB * 65536 + (p + 1) %% 65536) * 256", o))
      w(ret("t")); done = true
    elseif name == "JMLI" then
      pend = pend + 6
      w(format("t = rd(%d) + rd(%d) * 256; PB = rd(%d)", o, (o + 1) % 65536, (o + 2) % 65536))
      w(ret("t")); done = true
    elseif name == "JSR" then
      pend = pend + 6
      w(format("t = %d; ", (npc + 65535) % 65536) .. push16("t")); w(ret(o)); done = true
    elseif name == "JSRIX" then
      pend = pend + 8
      w(format("r = %d; ", (npc + 65535) % 65536) .. push16("r", true))
      w(format("p = (%d + X) %% 65536; t = rd(PB * 65536 + p) + rd(PB * 65536 + (p + 1) %% 65536) * 256", o))
      if fixSP then w(fixSP) end
      w(ret("t")); done = true
    elseif name == "JSL" then
      pend = pend + 8
      w(push8("PB", true) .. format("; r = %d; ", (npc + 65535) % 65536) .. push16("r", true))
      if fixSP then w(fixSP) end
      w(format("PB = %d", floor(o / 65536))); w(ret(o % 65536)); done = true
    elseif name == "RTS" then
      pend = pend + 6; w(pull16("r")); w(ret("(r + 1) % 65536")); done = true
    elseif name == "RTL" then
      pend = pend + 6; w(pull16("r", true) .. "; " .. pull8("PB", true)); if fixSP then w(fixSP) end
      w(ret("(r + 1) % 65536")); done = true
    elseif name == "RTI" then
      pend = pend + 6 + (e == 0 and 1 or 0)
      w(pull8("v") .. "; " .. setP("v") .. "; " .. pull16("r"))
      if e == 0 then w(pull8("PB")) end
      w(ret("r")); done = true
    elseif name == "BRK" or name == "COP" then
      pend = pend + 7 + (e == 0 and 1 or 0)
      local ret_ = (pc + 2) % 65536
      if e == 0 then
        w(push8("PB") .. format("; t = %d; ", ret_) .. push16("t") .. "; " .. push8(GETP))
      else
        w(format("t = %d; ", ret_) .. push16("t") .. "; " .. push8(GETP))
      end
      local vec = (name == "BRK") and (e == 0 and 0xFFE6 or 0xFFFE) or (e == 0 and 0xFFE4 or 0xFFF4)
      w(format("I = 1; DF = 0; PB = 0; t = rd(%d) + rd(%d) * 256", vec, vec + 1))
      w(ret("t")); done = true
    elseif name == "WAI" or name == "STP" then
      pend = pend + 4
      w(format("halt(%d)", name == "WAI" and 1 or 2)); w(ret(npc)); done = true
    elseif name == "MVN" or name == "MVP" then
      pend = pend + 7
      local dst, src = o % 256, floor(o / 256)
      local step = (name == "MVN") and 1 or (xmask - 1)
      w(format("v = rd(%d + X); wr(%d + Y, v); DB = %d; X = (X + %d) %% %d; Y = (Y + %d) %% %d; A = (A + 65535) %% 65536",
        src * 65536, dst * 65536, dst, step, xmask, step, xmask))
      w(format("if A ~= 65535 then %s end", ret(at)))
      w(ret(npc)); done = true
    else
      error("unhandled opcode " .. name)
    end
    if ram and not done and WRITES[name] and mode ~= "acc" then
      w("if F.smc then F.smc = false; " .. ret(npc) .. " end")
    end
    pc = npc
  end
  if not done then w(ret(pc)) end
  return concat(out, "\n"), lastAddr, count
end
FA.Gen65816 = gen

-- ------------------------------------------------------------------ runtime helpers
local function band16(a, b)
  local al, bl = a % 256, b % 256
  return AND[(a - al) / 256 * 256 + (b - bl) / 256] * 256 + AND[al * 256 + bl]
end
local function bor16(a, b)
  local al, bl = a % 256, b % 256
  return OR[(a - al) / 256 * 256 + (b - bl) / 256] * 256 + OR[al * 256 + bl]
end
local function bxor16(a, b)
  local al, bl = a % 256, b % 256
  return XOR[(a - al) / 256 * 256 + (b - bl) / 256] * 256 + XOR[al * 256 + bl]
end
-- BCD add/subtract (65816 behaviour), digit by digit; returns result, carry, overflow
local function decAdd(a, b, c, digits, sub)
  if sub then b = 16 ^ digits - 1 - b end
  local r = 0
  local res = 0
  local carry = c
  local top = 16 ^ digits
  local unit = 1
  local vflag = 0
  for d = 1, digits do
    local ad = floor(a / unit) % 16 * unit
    local bd = floor(b / unit) % 16 * unit
    local lowmask = unit -- everything below this digit is in `res` (kept as running value)
    res = ad + bd + carry * unit + res % unit
    if sub then
      if res < 10 * unit then res = res - 6 * unit end
    else
      if res > 9 * unit + (unit - 1) then res = res + 6 * unit end
    end
    if d == digits then
      local half = top / 2
      local ab, bb, rb = floor(a / half) % 2, floor(b / half) % 2, floor(res / half) % 2
      vflag = (ab == bb and ab ~= rb) and 1 or 0
    end
    carry = (res >= unit * 16) and 1 or 0
    if sub and res < 0 then carry = 0 end
    unit = unit * 16
  end
  return res % top, carry, vflag
end
-- exact port of the documented nibble algorithm (see DEVNOTES) for 8 and 16 bit
local function dec8(a, b, c, sub)
  if sub then
    b = 255 - b
    local r = a % 16 + b % 16 + c
    if r <= 0x0F then r = r - 6 end
    local cc = (r > 0x0F) and 1 or 0
    r = (a - a % 16) + (b - b % 16) + cc * 16 + r % 16
    local ab, bb, rb = floor(a / 128) % 2, floor(b / 128) % 2, floor(r / 128) % 2
    local vf = (ab == bb and ab ~= rb) and 1 or 0
    if r <= 0xFF then r = r - 0x60 end
    return r % 256, (r > 0xFF) and 1 or 0, vf
  end
  local r = a % 16 + b % 16 + c
  if r > 0x09 then r = r + 6 end
  local cc = (r > 0x0F) and 1 or 0
  r = (a - a % 16) + (b - b % 16) + cc * 16 + r % 16
  local ab, bb, rb = floor(a / 128) % 2, floor(b / 128) % 2, floor(r / 128) % 2
  local vf = (ab == bb and ab ~= rb) and 1 or 0
  if r > 0x9F then r = r + 0x60 end
  return r % 256, (r > 0xFF) and 1 or 0, vf
end
local function dec16(a, b, c, sub)
  local function lowbits(x, m) return x % m end
  if sub then
    b = 65535 - b
    local r = a % 16 + b % 16 + c
    if r <= 0x000F then r = r - 6 end
    local cc = (r > 0x000F) and 1 or 0
    r = (a % 256 - a % 16) + (b % 256 - b % 16) + cc * 16 + r % 16
    if r <= 0x00FF then r = r - 0x60 end
    cc = (r > 0x00FF) and 1 or 0
    r = (a % 4096 - a % 256) + (b % 4096 - b % 256) + cc * 256 + r % 256
    if r <= 0x0FFF then r = r - 0x600 end
    cc = (r > 0x0FFF) and 1 or 0
    r = (a - a % 4096) + (b - b % 4096) + cc * 4096 + r % 4096
    local ab, bb, rb = floor(a / 32768) % 2, floor(b / 32768) % 2, floor(r / 32768) % 2
    local vf = (ab == bb and ab ~= rb) and 1 or 0
    if r <= 0xFFFF then r = r - 0x6000 end
    return r % 65536, (r > 0xFFFF) and 1 or 0, vf
  end
  local r = a % 16 + b % 16 + c
  if r > 0x0009 then r = r + 6 end
  local cc = (r > 0x000F) and 1 or 0
  r = (a % 256 - a % 16) + (b % 256 - b % 16) + cc * 16 + r % 16
  if r > 0x009F then r = r + 0x60 end
  cc = (r > 0x00FF) and 1 or 0
  r = (a % 4096 - a % 256) + (b % 4096 - b % 256) + cc * 256 + r % 256
  if r > 0x09FF then r = r + 0x600 end
  cc = (r > 0x0FFF) and 1 or 0
  r = (a - a % 4096) + (b - b % 4096) + cc * 4096 + r % 4096
  local ab, bb, rb = floor(a / 32768) % 2, floor(b / 32768) % 2, floor(r / 32768) % 2
  local vf = (ab == bb and ab ~= rb) and 1 or 0
  if r > 0x9FFF then r = r + 0x6000 end
  return r % 65536, (r > 0xFFFF) and 1 or 0, vf
end

-- ------------------------------------------------------------------ CPU object
-- rd/wr: bus access (24-bit addresses). peek: side-effect-free read used while compiling.
function FA.New65816(rd, wr, peek, opts)
  opts = opts or {}
  local maxLen = opts.maxLen or 48
  local cpu = { compiled = 0 }
  local st = { A = 0, X = 0, Y = 0, SP = 0x1FF, D = 0, DB = 0, PB = 0, PC = 0, C = 0, Z = 0, I = 1, DF = 0,
               XF = 1, MF = 1, V = 0, N = 0, E = 1, cyc = 0 }
  cpu.st = st
  local cache = {}
  local pages = {}       -- page (addr24 / 256) -> list of cache keys compiled from it
  cpu.codePage = pages   -- the bus checks this on RAM writes and calls cpu.invalidate(page)
  local halted = 0
  local function halt(k) halted = k end
  local F = { smc = false }
  local isRAM = opts.isRAM or function() return true end
  local header = "local rd, wr, floor, AND, OR, XOR, band16, bor16, bxor16, dec8, dec16, halt, F = ...\nreturn function("
    .. REGS .. ")\nlocal ea, p, t, v, r\n"
  local loadstring_ = loadstring or load

  local function compile(key, pb, pc, e, mf, xf, df)
    local body, last = gen(peek, pb, pc, e, mf, xf, df, maxLen, isRAM(pb * 65536 + pc))
    local chunk, err = loadstring_(header .. body .. "\nend", "=65816")
    if not chunk then error(err .. "\n" .. body) end
    local f = chunk(rd, wr, floor, AND, OR, XOR, band16, bor16, bxor16, dec8, dec16, halt, F)
    cache[key] = f
    cpu.compiled = cpu.compiled + 1
    local first = floor((pb * 65536 + pc) / 256)
    local lastp = floor((pb * 65536 + last) / 256)
    if lastp < first then lastp = first end -- wrapped within the bank
    for pg = first, lastp do
      local l = pages[pg]
      if not l then l = {}; pages[pg] = l end
      l[#l + 1] = key
    end
    return f
  end

  function cpu.invalidate(page)
    local l = pages[page]
    if l then
      F.smc = true
      for i = 1, #l do cache[l[i]] = nil end
      pages[page] = nil
    end
  end
  function cpu.flush()
    for k in pairs(cache) do cache[k] = nil end
    for k in pairs(pages) do pages[k] = nil end
  end

  -- interrupt entry (vector addresses for native, emulation)
  local function interrupt(vn, ve)
    local s = st
    local function push(v)
      wr(s.SP, v)
      if s.E == 1 then s.SP = 256 + (s.SP + 255) % 256 else s.SP = (s.SP + 65535) % 65536 end
    end
    if s.E == 0 then push(s.PB) end
    push(floor(s.PC / 256)); push(s.PC % 256)
    local p = s.C + s.Z * 2 + s.I * 4 + s.DF * 8 + s.XF * 16 + s.MF * 32 + s.V * 64 + s.N * 128
    if s.E == 1 then p = p - (p % 32 >= 16 and 16 or 0) end -- B flag clear for hardware interrupts
    push(p)
    s.I, s.DF, s.PB = 1, 0, 0
    local vec = (s.E == 0) and vn or ve
    s.PC = rd(vec) + rd(vec + 1) * 256
    s.cyc = s.cyc + ((s.E == 0) and 8 or 7)
    halted = (halted == 2) and 2 or 0
  end
  cpu.nmiPending = false
  cpu.irqLine = function() return false end
  local T = { now = 0, extra = 0 }
  cpu.T = T -- T.now: cycle count at the start of the running block; T.extra: stall cycles to add (DMA)

  -- idle loops: a block that comes back to its own start with every register unchanged, after
  -- an iteration with no writes and no time-dependent reads (opts.idleBus counts both), would
  -- repeat identically until the next event; nothing changes inside one run() call, so whole
  -- iterations up to the budget are skipped by adding their cycles (cpu.idle = false: off)
  local ib = opts and opts.idleBus
  cpu.idle = ib ~= nil
  local idleStats = { cycles = 0 }
  cpu.idleStats = idleStats
  function cpu.run(budget)
    local s = st
    local target = s.cyc + budget
    local idle = cpu.idle and ib
    local lastKey, lA, lX, lY, lSP, lD, lDB, lC, lZ, lI, lV, lN, lCyc, lW, lVol
    while s.cyc < target do
      -- WAI resumes on any interrupt request, even with interrupts masked (then it just continues)
      if halted == 1 and (cpu.nmiPending or cpu.irqLine()) then halted = 0 end
      if cpu.nmiPending then cpu.nmiPending = false; interrupt(0xFFEA, 0xFFFA)
      elseif s.I == 0 and cpu.irqLine() then interrupt(0xFFEE, 0xFFFE)
      elseif halted ~= 0 then s.cyc = target; break end
      local A, X, Y, SP, D, DB, PB, C, Z, I, DF, XF, MF, V, N, E, cyc =
        s.A, s.X, s.Y, s.SP, s.D, s.DB, s.PB, s.C, s.Z, s.I, s.DF, s.XF, s.MF, s.V, s.N, s.E, s.cyc
      local pc = s.PC
      -- inner loop: stay in locals until an interrupt could be due or the budget runs out
      while cyc < target do
        local key = (PB * 65536 + pc) * 16 + E * 8 + MF * 4 + XF * 2 + DF
        local f = cache[key] or compile(key, PB, pc, E, MF, XF, DF)
        T.now = cyc
        local pc0, pb0 = pc, PB
        A, X, Y, SP, D, DB, PB, C, Z, I, DF, XF, MF, V, N, E, cyc, pc = f(A, X, Y, SP, D, DB, PB, C, Z, I, DF, XF, MF, V, N, E, cyc)
        if T.extra ~= 0 then cyc = cyc + T.extra; T.extra = 0 end
        if halted ~= 0 or cpu.nmiPending or (I == 0 and cpu.irqLine()) then break end
        if idle then
          if pc == pc0 and PB == pb0 then
            local w, vol = ib.writes, ib.volatile
            if lastKey == key and A == lA and X == lX and Y == lY and SP == lSP and D == lD and DB == lDB and C == lC
               and Z == lZ and I == lI and V == lV and N == lN and w == lW and vol == lVol then
              local it = cyc - lCyc
              if it > 0 then
                local k = floor((target - cyc) / it)
                if k > 0 then cyc = cyc + k * it; idleStats.cycles = idleStats.cycles + k * it end
              end
            end
            lastKey, lA, lX, lY, lSP, lD, lDB, lC, lZ, lI, lV, lN, lCyc, lW, lVol = key, A, X, Y, SP, D, DB, C, Z, I, V, N, cyc, w, vol
          else
            lastKey = nil
          end
        end
      end
      s.A, s.X, s.Y, s.SP, s.D, s.DB, s.PB, s.C, s.Z, s.I, s.DF, s.XF, s.MF, s.V, s.N, s.E, s.cyc =
        A, X, Y, SP, D, DB, PB, C, Z, I, DF, XF, MF, V, N, E, cyc
      s.PC = pc
    end
  end

  -- one block from the current state (tests use maxLen = 1)
  function cpu.step()
    local s = st
    local key = (s.PB * 65536 + s.PC) * 16 + s.E * 8 + s.MF * 4 + s.XF * 2 + s.DF
    local f = cache[key] or compile(key, s.PB, s.PC, s.E, s.MF, s.XF, s.DF)
    s.A, s.X, s.Y, s.SP, s.D, s.DB, s.PB, s.C, s.Z, s.I, s.DF, s.XF, s.MF, s.V, s.N, s.E, s.cyc, s.PC =
      f(s.A, s.X, s.Y, s.SP, s.D, s.DB, s.PB, s.C, s.Z, s.I, s.DF, s.XF, s.MF, s.V, s.N, s.E, s.cyc)
  end
  function cpu.halted() return halted end
  -- apply the hardware invariants after loading a state (emulation stack page, 8-bit index regs)
  function cpu.normalize()
    if st.E == 1 then st.SP = 256 + st.SP % 256; st.XF, st.MF = 1, 1 end
    if st.XF == 1 then st.X, st.Y = st.X % 256, st.Y % 256 end
  end
  function cpu.setP(p)
    st.C, st.Z, st.I, st.DF = p % 2, floor(p / 2) % 2, floor(p / 4) % 2, floor(p / 8) % 2
    st.XF, st.MF, st.V, st.N = floor(p / 16) % 2, floor(p / 32) % 2, floor(p / 64) % 2, floor(p / 128)
    if st.E == 1 then st.XF, st.MF = 1, 1 end
  end
  function cpu.getP()
    return st.C + st.Z * 2 + st.I * 4 + st.DF * 8 + st.XF * 16 + st.MF * 32 + st.V * 64 + st.N * 128
  end
  function cpu.reset()
    st.E, st.MF, st.XF, st.I, st.DF, st.D, st.DB, st.PB = 1, 1, 1, 1, 0, 0, 0, 0
    st.SP = 256 + st.SP % 256
    st.X, st.Y = st.X % 256, st.Y % 256
    st.PC = rd(0xFFFC) + rd(0xFFFD) * 256
    halted = 0
  end
  return cpu
end
