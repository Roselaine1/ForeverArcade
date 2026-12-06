-- ForeverArcade cartridge mappers.
-- Each mapper keeps 8 KB PRG slots (prgOff[0..3]) and 1 KB CHR slots (chrOff[0..7]) as offsets
-- into flat 0-based byte tables. All mapper state that matters for save states lives in m.regs (R).
-- Register layouts follow the NESdev wiki hardware documentation.
local _, FA = ...
local floor = math.floor

local S = {}
FA.MapperSetup = S
FA.MapperNames = {}
local function def(nums, name, fn)
  for _, n in ipairs(nums) do S[n] = fn; FA.MapperNames[n] = name end
end
local function bit(v, b) return floor(v / b) % 2 end

-- mirroring codes used everywhere below: 0 = one-screen A, 1 = one-screen B, 2 = vertical, 3 = horizontal
local VH01 = { [0] = 2, 3, 0, 1 } -- the common "0 vert, 1 horiz, 2 1scA, 3 1scB" register layout

function FA.NewMapper(num, info, ppuHook)
  local setup = S[num]
  if not setup then return nil, "Unsupported mapper " .. tostring(num) end
  local m = { number = num, info = info }
  local prg, prgSize = info.prg, info.prgSize
  local chr, chrSize = info.chr, info.chrSize
  m.chrWritable = false
  m.chrRamBase, m.chrRamSize = 0, 0
  if chrSize == 0 then
    local size = (num == 13) and 16384 or 8192
    chr = {}
    for i = 0, size - 1 do chr[i] = 0 end
    chrSize = size
    m.chrWritable = true
    m.chrRamSize = size
  end
  m.prg, m.chr, m.chrSize = prg, chr, chrSize
  m.battery = info.battery
  local prgRam = {}
  m.prgRam = prgRam
  local function allocRam(size)
    for i = 0, size - 1 do prgRam[i] = prgRam[i] or 0 end
    m.prgRamSize = size
  end
  allocRam(8192)
  local prgOff = { [0] = 0, 0, 0, 0 }
  local chrOff = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  m.prgOff, m.chrOff = prgOff, chrOff
  local nPrg8 = prgSize / 8192
  local nChr1 = chrSize / 1024

  local H = { info = info, nPrg8 = nPrg8, nChr1 = nChr1, last8 = nPrg8 - 1, last16 = prgSize / 16384 - 1,
              allocRam = allocRam, prgOff = prgOff, chrOff = chrOff }
  function H.prg8(slot, bank) prgOff[slot] = (bank % nPrg8) * 8192 end
  function H.prg16(slot, bank) H.prg8(slot * 2, bank * 2); H.prg8(slot * 2 + 1, bank * 2 + 1) end
  function H.prg32(bank) H.prg16(0, bank * 2); H.prg16(1, bank * 2 + 1) end
  function H.chr1(slot, bank, tbl) (tbl or chrOff)[slot] = (bank % nChr1) * 1024 end
  function H.chr2(slot, bank, tbl) H.chr1(slot, bank * 2, tbl); H.chr1(slot + 1, bank * 2 + 1, tbl) end
  function H.chr4(half, bank, tbl) for i = 0, 3 do H.chr1(half * 4 + i, bank * 4 + i, tbl) end end
  function H.chr8(bank, tbl) H.chr4(0, bank * 2, tbl); H.chr4(1, bank * 2 + 1, tbl) end
  function H.mirror(mode) if info.mirroring ~= 4 then ppuHook.setMirroring(mode) end end
  function H.setNT(slot, tbl, off, w) ppuHook.setNT(slot, tbl, off, w) end
  function H.ciram(page) return ppuHook.ciram[page] end
  function H.chrNT(slot, bank) ppuHook.setNT(slot, chr, (bank % nChr1) * 1024, false) end
  -- a 1 KB block of $FF appended to CHR, used when a cartridge disables CHR (copy protection)
  function H.deadChr()
    if not m.deadOff then
      m.deadOff = chrSize
      for i = 0, 1023 do chr[chrSize + i] = 0xFF end
    end
    return m.deadOff
  end

  m.regs = {}
  m.irq = function() return false end
  m.write = function() end
  m.apply = function() end
  setup(m, H, m.regs)

  function m.getState()
    local function deep(x)
      if type(x) ~= "table" then return x end
      local c = {}
      for k, val in pairs(x) do c[k] = deep(val) end
      return c
    end
    return deep(m.regs)
  end
  function m.setState(s)
    local R = m.regs
    for k, val in pairs(s) do
      if type(val) == "table" and type(R[k]) == "table" then
        for k2, v2 in pairs(val) do R[k][k2] = v2 end
      else
        R[k] = val
      end
    end
    m.apply()
  end
  return m
end

-- ===================================================================== shared IRQ helpers
-- MMC3-style scanline counter (also TC0690, RAMBO-1 scanline mode).
local function scanlineIrq(m, R)
  R.latch, R.counter, R.reload, R.enabled, R.pending = R.latch or 0, 0, false, false, false
  m.scanline = function()
    if R.counter == 0 or R.reload then
      R.counter = R.latch; R.reload = false
    else
      R.counter = R.counter - 1
    end
    if R.counter == 0 and R.enabled then R.pending = true end
  end
  m.a12 = m.scanline
  m.irq = function() return R.pending end
end

-- Konami VRC4/6/7 IRQ (8-bit counter, scanline prescaler of 341/3 or cycle mode).
local function vrcIrq(m, R)
  R.ilatch, R.icount, R.iA, R.iE, R.iM, R.ipre, R.ipend = 0, 0, 0, 0, 0, 341, false
  local I = {}
  function I.control(v)
    R.iA, R.iE, R.iM = v % 2, bit(v, 2), bit(v, 4)
    R.ipend = false
    if R.iE == 1 then R.icount = R.ilatch; R.ipre = 341 end
  end
  function I.ack() R.ipend = false; R.iE = R.iA end
  local function clockOnce()
    if R.icount == 255 then R.icount = R.ilatch; R.ipend = true
    else R.icount = R.icount + 1 end
  end
  m.cpuClock = function(n)
    if R.iE == 0 then return end
    if R.iM == 1 then
      local steps = n
      while steps > 0 do
        local room = 256 - R.icount
        if steps >= room then steps = steps - room; R.icount = R.ilatch; R.ipend = true
        else R.icount = R.icount + steps; steps = 0 end
      end
    else
      local p = R.ipre - 3 * n
      while p <= 0 do p = p + 341; clockOnce() end
      R.ipre = p
    end
  end
  m.irq = function() return R.ipend end
  return I
end

-- ===================================================================== Nintendo
def({ 0 }, "NROM", function(m, H, R)
  m.apply = function() H.prg16(0, 0); H.prg16(1, H.last16 > 0 and 1 or 0); H.chr8(0) end
end)

def({ 1 }, "MMC1", function(m, H, R)
  R.shift, R.count, R.control, R.chr0, R.chr1, R.prg = 0, 0, 0x0C, 0, 0, 0
  local prgSize = H.info.prgSize
  m.apply = function()
    local c = R.control
    H.mirror(({ [0] = 0, 1, 2, 3 })[c % 4])
    local outer = 0
    if prgSize > 262144 then outer = bit(R.chr0, 16) * 16 end
    local pmode = floor(c / 4) % 4
    local p = R.prg % 16
    local banks16 = math.min(prgSize, 262144) / 16384
    if pmode <= 1 then
      H.prg16(0, outer + (p - p % 2) % banks16); H.prg16(1, outer + (p - p % 2) % banks16 + 1)
    elseif pmode == 2 then
      H.prg16(0, outer); H.prg16(1, outer + p % banks16)
    else
      H.prg16(0, outer + p % banks16); H.prg16(1, outer + banks16 - 1)
    end
    if c % 32 >= 16 then H.chr4(0, R.chr0); H.chr4(1, R.chr1)
    else H.chr8((R.chr0 - R.chr0 % 2) / 2) end
  end
  m.write = function(a, v)
    if v >= 128 then
      R.shift, R.count = 0, 0
      R.control = R.control - R.control % 16 + R.control % 4 + 12
      m.apply(); return
    end
    R.shift = R.shift + (v % 2) * 2 ^ R.count
    R.count = R.count + 1
    if R.count == 5 then
      local reg = floor((a - 0x8000) / 0x2000)
      if reg == 0 then R.control = R.shift
      elseif reg == 1 then R.chr0 = R.shift
      elseif reg == 2 then R.chr1 = R.shift
      else R.prg = R.shift end
      R.shift, R.count = 0, 0
      m.apply()
    end
  end
end)

def({ 2 }, "UxROM", function(m, H, R)
  R.bank = 0
  m.apply = function() H.prg16(0, R.bank); H.prg16(1, H.last16); H.chr8(0) end
  m.write = function(a, v) R.bank = v; m.apply() end
end)

def({ 3 }, "CNROM", function(m, H, R)
  R.bank = 0
  m.apply = function() H.prg16(0, 0); H.prg16(1, H.last16 > 0 and 1 or 0); H.chr8(R.bank) end
  m.write = function(a, v) R.bank = v; m.apply() end
end)

def({ 185 }, "CNROM (protected)", function(m, H, R)
  R.bank = 0
  m.apply = function()
    H.prg16(0, 0); H.prg16(1, H.last16 > 0 and 1 or 0)
    if R.bank % 16 ~= 0 and R.bank ~= 0x13 then
      H.chr8(0)
    else
      local d = H.deadChr()
      for i = 0, 7 do m.chrOff[i] = d end
    end
  end
  m.write = function(a, v) R.bank = v; m.apply() end
end)

def({ 13 }, "CPROM", function(m, H, R)
  R.bank = 0
  m.apply = function() H.prg32(0); H.chr4(0, 0); H.chr4(1, R.bank % 4) end
  m.write = function(a, v) R.bank = v; m.apply() end
end)

-- MMC3 core, shared by 4 / 118 / 119. opts.chr(cb) maps the 8 computed 1 KB banks.
local function mmc3(m, H, R, opts)
  R.sel, R.mir = 0, 0
  R.r = { [0] = 0, 2, 4, 5, 6, 7, 0, 1 }
  scanlineIrq(m, R)
  local cb = {}
  m.apply = function()
    local r = R.r
    local last8 = H.last8
    if R.sel % 128 >= 64 then
      H.prg8(0, last8 - 1); H.prg8(1, r[7]); H.prg8(2, r[6]); H.prg8(3, last8)
    else
      H.prg8(0, r[6]); H.prg8(1, r[7]); H.prg8(2, last8 - 1); H.prg8(3, last8)
    end
    local lo, hi = 0, 4
    if R.sel >= 128 then lo, hi = 4, 0 end
    cb[lo], cb[lo + 1] = r[0] - r[0] % 2, r[0] - r[0] % 2 + 1
    cb[lo + 2], cb[lo + 3] = r[1] - r[1] % 2, r[1] - r[1] % 2 + 1
    cb[hi], cb[hi + 1], cb[hi + 2], cb[hi + 3] = r[2], r[3], r[4], r[5]
    if opts and opts.chr then opts.chr(cb) else for i = 0, 7 do H.chr1(i, cb[i]) end end
    if opts and opts.nt then opts.nt(r) else H.mirror(R.mir == 0 and 2 or 3) end
  end
  m.write = function(a, v)
    local even = a % 2 == 0
    if a < 0xA000 then
      if even then R.sel = v else R.r[R.sel % 8] = v end
      m.apply()
    elseif a < 0xC000 then
      if even then R.mir = v % 2; m.apply() end
    elseif a < 0xE000 then
      if even then R.latch = v else R.counter = 0; R.reload = true end
    else
      if even then R.enabled = false; R.pending = false else R.enabled = true end
    end
  end
end

def({ 4 }, "MMC3", function(m, H, R) mmc3(m, H, R) end)

def({ 118 }, "TxSROM", function(m, H, R)
  mmc3(m, H, R, { nt = function(r)
    if R.sel >= 128 then
      for s = 0, 3 do H.setNT(s, H.ciram(bit(r[2 + s], 128)), 0, true) end
    else
      local a, b = bit(r[0], 128), bit(r[1], 128)
      H.setNT(0, H.ciram(a), 0, true); H.setNT(1, H.ciram(a), 0, true)
      H.setNT(2, H.ciram(b), 0, true); H.setNT(3, H.ciram(b), 0, true)
    end
  end })
end)

def({ 119 }, "TQROM", function(m, H, R)
  -- CHR ROM plus 8 KB CHR RAM appended after it; bank bit 6 selects RAM.
  local rom = m.chrSize
  local chr = m.chr
  for i = 0, 8191 do chr[rom + i] = 0 end
  m.chrWritable, m.chrRamBase, m.chrRamSize = true, rom, 8192
  mmc3(m, H, R, { chr = function(cb)
    for i = 0, 7 do
      local b = cb[i]
      if b % 128 >= 64 then m.chrOff[i] = rom + (b % 8) * 1024 else H.chr1(i, b % 64) end
    end
  end })
  m.chrWrite = function(a, val)
    local o = m.chrOff[floor(a / 1024)] + a % 1024
    if o >= rom then chr[o] = val end
  end
end)

def({ 5 }, "MMC5", function(m, H, R)
  H.allocRam(65536)
  R.prgMode, R.chrMode, R.exMode, R.ntMap, R.fillTile, R.fillColor = 3, 3, 0, 0, 0, 0
  R.prg = { [0] = 0, 0, 0, 0, 0xFF } -- $5113-$5117
  R.chrA = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  R.chrB = { [0] = 0, 0, 0, 0 }
  R.upper, R.lastB, R.spr16 = 0, false, false
  R.irqTarget, R.irqEnable, R.pending, R.inFrame = 0, false, false, false
  R.mulA, R.mulB, R.prot1, R.prot2 = 0xFF, 0xFF, 0, 0
  R.exram = {}
  for i = 0, 1023 do R.exram[i] = 0 end
  local fill, zero = {}, {}
  for i = 0, 1023 do fill[i] = 0; zero[i] = 0 end
  local offA = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  local offB = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  local io = m.chrOff
  local prgRam, prg = m.prgRam, m.prg
  m.exUpper = 0

  local function chrA()
    local c, mode = R.chrA, R.chrMode
    for i = 0, 7 do
      if mode == 0 then H.chr1(i, c[7] * 8 + i, offA)
      elseif mode == 1 then H.chr1(i, c[i < 4 and 3 or 7] * 4 + i % 4, offA)
      elseif mode == 2 then H.chr1(i, c[floor(i / 2) * 2 + 1] * 2 + i % 2, offA)
      else H.chr1(i, c[i], offA) end
    end
  end
  local function chrB()
    local c, mode = R.chrB, R.chrMode
    for i = 0, 7 do
      local j = i % 4
      if mode == 0 then H.chr1(i, c[3] * 8 + i, offB)
      elseif mode == 1 then H.chr1(i, c[3] * 4 + j, offB)
      elseif mode == 2 then H.chr1(i, c[floor(j / 2) * 2 + 1] * 2 + j % 2, offB)
      else H.chr1(i, c[j], offB) end
    end
  end
  m.apply = function()
    local p, mode = R.prg, R.prgMode
    if mode == 0 then
      local b = p[4] % 128 - p[4] % 4
      for i = 0, 3 do H.prg8(i, b + i) end
    elseif mode == 1 then
      local b1, b2 = p[2] % 128 - p[2] % 2, p[4] % 128 - p[4] % 2
      H.prg8(0, b1); H.prg8(1, b1 + 1); H.prg8(2, b2); H.prg8(3, b2 + 1)
    elseif mode == 2 then
      local b1 = p[2] % 128 - p[2] % 2
      H.prg8(0, b1); H.prg8(1, b1 + 1); H.prg8(2, p[3] % 128); H.prg8(3, p[4] % 128)
    else
      H.prg8(0, p[1] % 128); H.prg8(1, p[2] % 128); H.prg8(2, p[3] % 128); H.prg8(3, p[4] % 128)
    end
    chrA(); chrB()
    local src = R.lastB and offB or offA
    for i = 0, 7 do io[i] = src[i] end
    if R.spr16 then m.spOff, m.bgOff = offA, offB else m.spOff, m.bgOff = offA, offA end
    for i = 0, 959 do fill[i] = R.fillTile end
    for i = 960, 1023 do fill[i] = R.fillColor * 0x55 end
    for s = 0, 3 do
      local sel = floor(R.ntMap / 4 ^ s) % 4
      if sel <= 1 then H.setNT(s, H.ciram(sel), 0, true)
      elseif sel == 2 then
        if R.exMode <= 1 then H.setNT(s, R.exram, 0, true) else H.setNT(s, zero, 0, false) end
      else H.setNT(s, fill, 0, false) end
    end
    m.exAttr = (R.exMode == 1) and R.exram or nil
    m.exUpper = R.upper % 4
  end
  m.ppuCtrl = function(v)
    local s16 = v % 64 >= 32
    if s16 ~= R.spr16 then R.spr16 = s16; m.apply() end
  end
  m.writeLow = function(a, v)
    if a >= 0x5C00 then
      if R.exMode ~= 3 then R.exram[a - 0x5C00] = v end
      return
    end
    if a == 0x5100 then R.prgMode = v % 4
    elseif a == 0x5101 then R.chrMode = v % 4
    elseif a == 0x5102 then R.prot1 = v % 4
    elseif a == 0x5103 then R.prot2 = v % 4
    elseif a == 0x5104 then R.exMode = v % 4
    elseif a == 0x5105 then R.ntMap = v
    elseif a == 0x5106 then R.fillTile = v
    elseif a == 0x5107 then R.fillColor = v % 4
    elseif a >= 0x5113 and a <= 0x5117 then R.prg[a - 0x5113] = v
    elseif a >= 0x5120 and a <= 0x5127 then R.chrA[a - 0x5120] = v + R.upper * 256; R.lastB = false
    elseif a >= 0x5128 and a <= 0x512B then R.chrB[a - 0x5128] = v + R.upper * 256; R.lastB = true
    elseif a == 0x5130 then R.upper = v % 4
    elseif a == 0x5203 then R.irqTarget = v; return
    elseif a == 0x5204 then R.irqEnable = v >= 128; return
    elseif a == 0x5205 then R.mulA = v; return
    elseif a == 0x5206 then R.mulB = v; return
    else return end
    m.apply()
  end
  m.readLow = function(a)
    if a >= 0x5C00 then
      if R.exMode >= 2 then return R.exram[a - 0x5C00] end
      return 0
    elseif a == 0x5204 then
      local v = (R.pending and 128 or 0) + (R.inFrame and 64 or 0)
      R.pending = false
      return v
    elseif a == 0x5205 then return (R.mulA * R.mulB) % 256
    elseif a == 0x5206 then return floor(R.mulA * R.mulB / 256) end
    return floor(a / 256)
  end
  m.read6 = function(a) return prgRam[(R.prg[0] % 8) * 8192 + a - 0x6000] end
  m.write6 = function(a, v)
    if R.prot1 == 2 and R.prot2 == 1 then prgRam[(R.prg[0] % 8) * 8192 + a - 0x6000] = v end
  end
  m.scanline = function(y)
    if y < 0 then return end
    if y == 0 then R.inFrame = true end
    if y > 0 and R.irqTarget ~= 0 and y == R.irqTarget then R.pending = true end
  end
  m.vblank = function() R.inFrame = false end
  m.irq = function() return R.pending and R.irqEnable end
end)

def({ 9 }, "MMC2", function(m, H, R)
  R.prg, R.c0FD, R.c0FE, R.c1FD, R.c1FE, R.l0, R.l1, R.mir = 0, 0, 0, 0, 0, 0xFE, 0xFE, 0
  local function chr()
    H.chr4(0, R.l0 == 0xFD and R.c0FD or R.c0FE)
    H.chr4(1, R.l1 == 0xFD and R.c1FD or R.c1FE)
  end
  m.apply = function()
    H.prg8(0, R.prg); H.prg8(1, H.last8 - 2); H.prg8(2, H.last8 - 1); H.prg8(3, H.last8)
    chr(); H.mirror(R.mir == 0 and 2 or 3)
  end
  m.write = function(a, v)
    local r = floor(a / 0x1000)
    if r == 0xA then R.prg = v % 16 elseif r == 0xB then R.c0FD = v % 32
    elseif r == 0xC then R.c0FE = v % 32 elseif r == 0xD then R.c1FD = v % 32
    elseif r == 0xE then R.c1FE = v % 32 elseif r == 0xF then R.mir = v % 2 end
    m.apply()
  end
  m.latch = function(a)
    if a == 0x0FD8 then R.l0 = 0xFD elseif a == 0x0FE8 then R.l0 = 0xFE
    elseif a >= 0x1FD8 and a <= 0x1FDF then R.l1 = 0xFD
    elseif a >= 0x1FE8 and a <= 0x1FEF then R.l1 = 0xFE else return end
    chr()
  end
end)

def({ 10 }, "MMC4", function(m, H, R)
  R.prg, R.c0FD, R.c0FE, R.c1FD, R.c1FE, R.l0, R.l1, R.mir = 0, 0, 0, 0, 0, 0xFE, 0xFE, 0
  local function chr()
    H.chr4(0, R.l0 == 0xFD and R.c0FD or R.c0FE)
    H.chr4(1, R.l1 == 0xFD and R.c1FD or R.c1FE)
  end
  m.apply = function() H.prg16(0, R.prg); H.prg16(1, H.last16); chr(); H.mirror(R.mir == 0 and 2 or 3) end
  m.write = function(a, v)
    local r = floor(a / 0x1000)
    if r == 0xA then R.prg = v % 16 elseif r == 0xB then R.c0FD = v % 32
    elseif r == 0xC then R.c0FE = v % 32 elseif r == 0xD then R.c1FD = v % 32
    elseif r == 0xE then R.c1FE = v % 32 elseif r == 0xF then R.mir = v % 2 end
    m.apply()
  end
  m.latch = function(a)
    local lo = a % 0x1000
    local which = a >= 0x1000
    local val
    if lo >= 0x0FD8 and lo <= 0x0FDF then val = 0xFD elseif lo >= 0x0FE8 and lo <= 0x0FEF then val = 0xFE else return end
    if which then R.l1 = val else R.l0 = val end
    chr()
  end
end)

def({ 7 }, "AxROM", function(m, H, R)
  R.bank = 0
  m.apply = function() H.prg32(R.bank % 16); H.chr8(0); H.mirror(bit(R.bank, 16)) end
  m.write = function(a, v) R.bank = v; m.apply() end
end)

def({ 34 }, "BNROM / NINA-001", function(m, H, R)
  R.prg, R.c0, R.c1 = 0, 0, 1
  local nina = H.info.chrSize > 8192
  m.apply = function()
    H.prg32(R.prg)
    if nina then H.chr4(0, R.c0); H.chr4(1, R.c1) else H.chr8(0) end
  end
  m.write = function(a, v) if not nina then R.prg = v; m.apply() end end
  m.write6 = function(a, v)
    if nina and a >= 0x7FFD then
      if a == 0x7FFD then R.prg = v % 2 elseif a == 0x7FFE then R.c0 = v % 16 else R.c1 = v % 16 end
      m.apply()
    else
      m.prgRam[a - 0x6000] = v
    end
  end
end)

def({ 64 }, "RAMBO-1", function(m, H, R)
  R.sel, R.mir = 0, 0
  R.r = { [0] = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, [15] = 0 }
  scanlineIrq(m, R)
  R.cycleMode, R.pre = false, 0
  local scan = m.scanline
  m.scanline = function(y) if not R.cycleMode then scan(y) end end
  m.a12 = m.scanline
  m.cpuClock = function(n)
    if not R.cycleMode then return end
    R.pre = R.pre + n
    while R.pre >= 4 do R.pre = R.pre - 4; scan() end
  end
  m.apply = function()
    local r = R.r
    local last8 = H.last8
    if R.sel % 128 >= 64 then
      H.prg8(0, r[15]); H.prg8(1, r[6]); H.prg8(2, r[7])
    else
      H.prg8(0, r[6]); H.prg8(1, r[7]); H.prg8(2, r[15])
    end
    H.prg8(3, last8)
    local inv = R.sel >= 128 and 4 or 0
    if R.sel % 64 >= 32 then
      H.chr1(0 + inv, r[0]); H.chr1(1 + inv, r[8]); H.chr1(2 + inv, r[1]); H.chr1(3 + inv, r[9])
    else
      H.chr2(0 + inv, floor(r[0] / 2)); H.chr2(2 + inv, floor(r[1] / 2))
    end
    local o = 4 - inv
    H.chr1(o, r[2]); H.chr1(o + 1, r[3]); H.chr1(o + 2, r[4]); H.chr1(o + 3, r[5])
    H.mirror(R.mir == 0 and 2 or 3)
  end
  m.write = function(a, v)
    local even = a % 2 == 0
    if a < 0xA000 then
      if even then R.sel = v else R.r[R.sel % 16] = v end
      m.apply()
    elseif a < 0xC000 then
      if even then R.mir = v % 2; m.apply() end
    elseif a < 0xE000 then
      if even then R.latch = v else R.counter = 0; R.reload = true; R.cycleMode = v % 2 == 1; R.pre = 0 end
    else
      if even then R.enabled = false; R.pending = false else R.enabled = true end
    end
  end
end)

-- ===================================================================== Namco
-- Namco 108 family (206 / 76 / 88 / 154 / 95): MMC3 predecessor without IRQ.
local function n108(m, H, R, kind)
  R.sel, R.mir = 0, 0
  R.r = { [0] = 0, 2, 4, 5, 6, 7, 0, 1 }
  m.apply = function()
    local r = R.r
    H.prg8(0, r[6] % 16); H.prg8(1, r[7] % 16); H.prg8(2, H.last8 - 1); H.prg8(3, H.last8)
    if kind == 76 then
      H.chr2(0, r[2]); H.chr2(2, r[3]); H.chr2(4, r[4]); H.chr2(6, r[5])
    else
      local lo, hi = 0, 0
      if kind == 88 or kind == 154 then lo, hi = 0, 0x40 end
      local m0, m1 = r[0] % 64 - r[0] % 2, r[1] % 64 - r[1] % 2
      if kind == 88 or kind == 154 then m0, m1 = r[0] % 64 - r[0] % 2, r[1] % 64 - r[1] % 2 end
      if kind == 95 then m0, m1 = r[0] % 32 - r[0] % 2, r[1] % 32 - r[1] % 2 end
      H.chr1(0, lo + m0); H.chr1(1, lo + m0 + 1); H.chr1(2, lo + m1); H.chr1(3, lo + m1 + 1)
      for i = 0, 3 do
        local b = r[2 + i]
        if kind == 88 or kind == 154 then b = hi + b % 64 end
        if kind == 95 then b = b % 32 end
        H.chr1(4 + i, b)
      end
    end
    if kind == 154 then H.mirror(R.mir) end
    if kind == 95 then
      local a, b = bit(r[0], 32), bit(r[1], 32)
      H.setNT(0, H.ciram(a), 0, true); H.setNT(1, H.ciram(a), 0, true)
      H.setNT(2, H.ciram(b), 0, true); H.setNT(3, H.ciram(b), 0, true)
    end
  end
  m.write = function(a, v)
    if kind == 154 then R.mir = bit(v, 64) end
    if a < 0xA000 then
      if a % 2 == 0 then R.sel = v % 8 else R.r[R.sel] = v % 64 end
    end
    m.apply()
  end
end
def({ 206 }, "Namco 108 / DxROM", function(m, H, R) n108(m, H, R, 206) end)
def({ 76 }, "Namco 109", function(m, H, R) n108(m, H, R, 76) end)
def({ 88 }, "Namco 118", function(m, H, R) n108(m, H, R, 88) end)
def({ 154 }, "Namco 129 (Devil Man)", function(m, H, R) n108(m, H, R, 154) end)
def({ 95 }, "Namco 3425", function(m, H, R) n108(m, H, R, 95) end)

def({ 19, 210 }, "Namco 163", function(m, H, R)
  local is210 = m.number == 210
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  R.nt = { [0] = -1, -1, -1, -1 }
  R.prg = { [0] = 0, 1, H.last8 - 1 }
  R.counter, R.ien, R.pending = 0, false, false
  m.apply = function()
    H.prg8(0, R.prg[0]); H.prg8(1, R.prg[1]); H.prg8(2, R.prg[2]); H.prg8(3, H.last8)
    for i = 0, 7 do H.chr1(i, R.chr[i]) end
    if not is210 then
      for s = 0, 3 do
        local v = R.nt[s]
        if v >= 0xE0 then H.setNT(s, H.ciram(v % 2), 0, true)
        elseif v >= 0 then H.chrNT(s, v) end
      end
    end
  end
  m.write = function(a, v)
    if a < 0xC000 then R.chr[floor((a - 0x8000) / 0x800)] = v
    elseif a < 0xE000 then if not is210 then R.nt[floor((a - 0xC000) / 0x800)] = v end
    elseif a < 0xE800 then R.prg[0] = v % 64
    elseif a < 0xF000 then R.prg[1] = v % 64
    elseif a < 0xF800 then R.prg[2] = v % 64
    else return end
    m.apply()
  end
  if not is210 then
    m.writeLow = function(a, v)
      if a >= 0x5800 then
        R.counter = R.counter % 256 + (v % 128) * 256; R.ien = v >= 128; R.pending = false
      elseif a >= 0x5000 then
        R.counter = R.counter - R.counter % 256 + v; R.pending = false
      end
    end
    m.readLow = function(a)
      if a >= 0x5800 then return floor(R.counter / 256) % 128
      elseif a >= 0x5000 then return R.counter % 256 end
      return 0
    end
    m.cpuClock = function(n)
      if R.ien and R.counter < 0x7FFF then
        R.counter = math.min(R.counter + n, 0x7FFF)
        if R.counter == 0x7FFF then R.pending = true end
      end
    end
    m.irq = function() return R.pending end
  end
end)

-- ===================================================================== Konami
-- VRC2/VRC4 address decoding: returns register 0-3 within each $x000 page.
local VRC24 = {
  [21] = function(a) return bit(a, 0x02) + bit(a, 0x40) + 2 * (bit(a, 0x04) + bit(a, 0x80)) end, -- VRC4a / VRC4c
  [22] = function(a) return bit(a, 0x02) + 2 * bit(a, 0x01) end,                                 -- VRC2a
  [23] = function(a) return bit(a, 0x01) + bit(a, 0x04) + 2 * (bit(a, 0x02) + bit(a, 0x08)) end, -- VRC2b/4f, VRC4e
  [25] = function(a) return bit(a, 0x02) + bit(a, 0x08) + 2 * (bit(a, 0x01) + bit(a, 0x04)) end, -- VRC2c/4b, VRC4d
}
def({ 21, 22, 23, 25 }, "Konami VRC2/VRC4", function(m, H, R)
  local decode = VRC24[m.number]
  local vrc2a = m.number == 22
  R.p0, R.p1, R.swap, R.mir = 0, 0, 0, 0
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  local I = vrcIrq(m, R)
  if vrc2a then m.cpuClock = nil; m.irq = function() return false end end
  m.apply = function()
    local last8 = H.last8
    if R.swap == 1 then H.prg8(0, last8 - 1); H.prg8(2, R.p0) else H.prg8(0, R.p0); H.prg8(2, last8 - 1) end
    H.prg8(1, R.p1); H.prg8(3, last8)
    for i = 0, 7 do H.chr1(i, vrc2a and floor(R.chr[i] / 2) or R.chr[i]) end
    if vrc2a then H.mirror(R.mir % 2 == 0 and 2 or 3) else H.mirror(VH01[R.mir % 4]) end
  end
  m.write = function(a, v)
    local page = floor(a / 0x1000)
    local r = math.min(decode(a), 3)
    if page == 8 then R.p0 = v % 32
    elseif page == 9 then
      if vrc2a or r <= 1 then R.mir = v % 4 elseif r == 2 then R.swap = bit(v, 2) end
    elseif page == 0xA then R.p1 = v % 32
    elseif page >= 0xB and page <= 0xE then
      local i = (page - 0xB) * 2 + floor(r / 2)
      local c = R.chr[i]
      if r % 2 == 0 then c = c - c % 16 + v % 16 else c = c % 16 + (v % 32) * 16 end
      R.chr[i] = c
    elseif page == 0xF and not vrc2a then
      if r == 0 then R.ilatch = R.ilatch - R.ilatch % 16 + v % 16
      elseif r == 1 then R.ilatch = R.ilatch % 16 + (v % 16) * 16
      elseif r == 2 then I.control(v) else I.ack() end
      return
    end
    m.apply()
  end
end)

def({ 24, 26 }, "Konami VRC6", function(m, H, R)
  local swapA = m.number == 26
  R.p16, R.p8, R.ctl = 0, 0, 0
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  local I = vrcIrq(m, R)
  m.apply = function()
    H.prg16(0, R.p16 % 16); H.prg8(2, R.p8 % 32); H.prg8(3, H.last8)
    local c, mode = R.chr, R.ctl % 4
    if mode == 0 then
      for i = 0, 7 do H.chr1(i, c[i]) end
    elseif mode == 1 then
      for i = 0, 3 do H.chr1(i * 2, c[i] - c[i] % 2); H.chr1(i * 2 + 1, c[i] - c[i] % 2 + 1) end
    else
      for i = 0, 3 do H.chr1(i, c[i]) end
      H.chr1(4, c[4] - c[4] % 2); H.chr1(5, c[4] - c[4] % 2 + 1)
      H.chr1(6, c[5] - c[5] % 2); H.chr1(7, c[5] - c[5] % 2 + 1)
    end
    H.mirror(VH01[floor(R.ctl / 4) % 4])
  end
  m.write = function(a, v)
    local r = a % 4
    if swapA then r = bit(a, 2) + 2 * bit(a, 1) end
    local page = floor(a / 0x1000)
    if page == 8 then R.p16 = v
    elseif page == 0xB and r == 3 then R.ctl = v
    elseif page == 0xC then R.p8 = v
    elseif page == 0xD then R.chr[r] = v
    elseif page == 0xE then R.chr[4 + r] = v
    elseif page == 0xF then
      if r == 0 then R.ilatch = v elseif r == 1 then I.control(v) elseif r == 2 then I.ack() end
      return
    else return end
    m.apply()
  end
end)

def({ 85 }, "Konami VRC7", function(m, H, R)
  R.p = { [0] = 0, 1, 2 }
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  R.mir = 0
  local I = vrcIrq(m, R)
  m.apply = function()
    H.prg8(0, R.p[0]); H.prg8(1, R.p[1]); H.prg8(2, R.p[2]); H.prg8(3, H.last8)
    for i = 0, 7 do H.chr1(i, R.chr[i]) end
    H.mirror(VH01[R.mir % 4])
  end
  m.write = function(a, v)
    local page = floor(a / 0x1000)
    local odd = (a % 0x20) >= 8 -- A3 (VRC7b) or A4 (VRC7a)
    if page == 8 then R.p[odd and 1 or 0] = v % 64
    elseif page == 9 then if odd then return end; R.p[2] = v % 64
    elseif page >= 0xA and page <= 0xD then R.chr[(page - 0xA) * 2 + (odd and 1 or 0)] = v
    elseif page == 0xE then if odd then R.ilatch = v; return end; R.mir = v % 4
    elseif page == 0xF then if odd then I.ack() else I.control(v) end; return
    else return end
    m.apply()
  end
end)

def({ 73 }, "Konami VRC3", function(m, H, R)
  R.prg, R.latch, R.counter, R.A, R.E, R.M, R.pending = 0, 0, 0, 0, 0, 0, false
  m.apply = function() H.prg16(0, R.prg % 8); H.prg16(1, H.last16); H.chr8(0) end
  m.write = function(a, v)
    local page = floor(a / 0x1000)
    if page >= 8 and page <= 0xB then
      local sh = 16 ^ (page - 8)
      R.latch = R.latch - (floor(R.latch / sh) % 16) * sh + (v % 16) * sh
    elseif page == 0xC then
      R.A, R.E, R.M = v % 2, bit(v, 2), bit(v, 4); R.pending = false
      if R.E == 1 then R.counter = R.latch end
    elseif page == 0xD then R.pending = false; R.E = R.A
    elseif page == 0xF then R.prg = v; m.apply() end
  end
  m.cpuClock = function(n)
    if R.E == 0 then return end
    if R.M == 1 then
      local lo, hi = R.counter % 256, R.counter - R.counter % 256
      local nl = lo + n
      while nl > 255 do nl = nl - 256 + R.latch % 256; R.pending = true end
      R.counter = hi + nl
    else
      local c = R.counter + n
      while c > 65535 do c = c - 65536 + R.latch; R.pending = true end
      R.counter = c
    end
  end
  m.irq = function() return R.pending end
end)

def({ 75 }, "Konami VRC1", function(m, H, R)
  R.p = { [0] = 0, 1, 2 }
  R.c0, R.c1, R.ctl = 0, 0, 0
  m.apply = function()
    H.prg8(0, R.p[0]); H.prg8(1, R.p[1]); H.prg8(2, R.p[2]); H.prg8(3, H.last8)
    H.chr4(0, R.c0 % 16 + bit(R.ctl, 2) * 16); H.chr4(1, R.c1 % 16 + bit(R.ctl, 4) * 16)
    H.mirror(R.ctl % 2 == 0 and 2 or 3)
  end
  m.write = function(a, v)
    local page = floor(a / 0x1000)
    if page == 8 then R.p[0] = v % 16 elseif page == 9 then R.ctl = v
    elseif page == 0xA then R.p[1] = v % 16 elseif page == 0xC then R.p[2] = v % 16
    elseif page == 0xE then R.c0 = v elseif page == 0xF then R.c1 = v else return end
    m.apply()
  end
end)

-- ===================================================================== Sunsoft
def({ 184 }, "Sunsoft-1", function(m, H, R)
  R.v = 0
  m.apply = function()
    H.prg16(0, 0); H.prg16(1, H.last16 > 0 and 1 or 0)
    H.chr4(0, R.v % 8); H.chr4(1, floor(R.v / 16) % 8 + 4)
  end
  m.write6 = function(a, v) R.v = v; m.apply() end
end)

def({ 89 }, "Sunsoft-2 (89)", function(m, H, R)
  R.v = 0
  m.apply = function()
    H.prg16(0, floor(R.v / 16) % 8); H.prg16(1, H.last16)
    H.chr8(floor(R.v / 128) * 8 + R.v % 8); H.mirror(bit(R.v, 8))
  end
  m.write = function(a, v) R.v = v; m.apply() end
end)

def({ 93 }, "Sunsoft-2 (93)", function(m, H, R)
  R.v = 0
  m.apply = function() H.prg16(0, floor(R.v / 16) % 8); H.prg16(1, H.last16); H.chr8(0) end
  m.write = function(a, v) R.v = v; m.apply() end
end)

def({ 67 }, "Sunsoft-3", function(m, H, R)
  R.chr = { [0] = 0, 0, 0, 0 }
  R.prg, R.mir, R.counter, R.en, R.toggle, R.pending = 0, 0, 0, false, 0, false
  m.apply = function()
    H.prg16(0, R.prg % 16); H.prg16(1, H.last16)
    for i = 0, 3 do H.chr2(i * 2, R.chr[i]) end
    H.mirror(VH01[R.mir % 4])
  end
  m.write = function(a, v)
    local k = a - a % 0x800
    if k == 0x8000 then R.pending = false; return
    elseif k == 0x8800 then R.chr[0] = v elseif k == 0x9800 then R.chr[1] = v
    elseif k == 0xA800 then R.chr[2] = v elseif k == 0xB800 then R.chr[3] = v
    elseif k == 0xC800 then
      if R.toggle == 0 then R.counter = R.counter % 256 + v * 256 else R.counter = R.counter - R.counter % 256 + v end
      R.toggle = 1 - R.toggle; return
    elseif k == 0xD800 then R.en = bit(v, 16) == 1; R.toggle = 0; return
    elseif k == 0xE800 then R.mir = v
    elseif k == 0xF800 then R.prg = v
    else return end
    m.apply()
  end
  m.cpuClock = function(n)
    if not R.en then return end
    local c = R.counter - n
    if c < 0 then c = c + 65536; R.en = false; R.pending = true end
    R.counter = c
  end
  m.irq = function() return R.pending end
end)

def({ 68 }, "Sunsoft-4", function(m, H, R)
  R.chr = { [0] = 0, 0, 0, 0 }
  R.nt = { [0] = 0, 0 }
  R.ctl, R.prg = 0, 0
  local LAYOUT = { [0] = { 0, 1, 0, 1 }, { 0, 0, 1, 1 }, { 0, 0, 0, 0 }, { 1, 1, 1, 1 } }
  m.apply = function()
    H.prg16(0, R.prg % 16); H.prg16(1, H.last16)
    for i = 0, 3 do H.chr2(i * 2, R.chr[i]) end
    local mm = R.ctl % 4
    if bit(R.ctl, 16) == 1 then
      local lay = LAYOUT[mm]
      for s = 0, 3 do H.chrNT(s, R.nt[lay[s + 1]] % 128 + 128) end
    else
      H.mirror(VH01[mm])
    end
  end
  m.write = function(a, v)
    local page = floor(a / 0x1000)
    if page >= 8 and page <= 0xB then R.chr[page - 8] = v
    elseif page == 0xC then R.nt[0] = v elseif page == 0xD then R.nt[1] = v
    elseif page == 0xE then R.ctl = v elseif page == 0xF then R.prg = v end
    m.apply()
  end
end)

def({ 69 }, "Sunsoft FME-7", function(m, H, R)
  R.cmd, R.p6, R.mir = 0, 0, 0
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  R.p = { [0] = 0, 1, 2 }
  R.ien, R.cen, R.counter, R.pending = false, false, 0, false
  local prg, prgRam = m.prg, m.prgRam
  m.apply = function()
    H.prg8(0, R.p[0]); H.prg8(1, R.p[1]); H.prg8(2, R.p[2]); H.prg8(3, H.last8)
    for i = 0, 7 do H.chr1(i, R.chr[i]) end
    H.mirror(VH01[R.mir % 4])
  end
  m.write = function(a, v)
    if a < 0xA000 then R.cmd = v % 16; return end
    if a >= 0xC000 then return end
    local c = R.cmd
    if c <= 7 then R.chr[c] = v
    elseif c == 8 then R.p6 = v
    elseif c <= 0xB then R.p[c - 9] = v % 64
    elseif c == 0xC then R.mir = v
    elseif c == 0xD then R.ien = v % 2 == 1; R.cen = v >= 128; R.pending = false; return
    elseif c == 0xE then R.counter = R.counter - R.counter % 256 + v; return
    else R.counter = R.counter % 256 + v * 256; return end
    m.apply()
  end
  m.read6 = function(a)
    local v = R.p6
    if v % 128 >= 64 then
      if v >= 128 then return prgRam[a - 0x6000] end
      return floor(a / 256)
    end
    return prg[((v % 64) % H.nPrg8) * 8192 + a - 0x6000]
  end
  m.write6 = function(a, v)
    if R.p6 % 128 >= 64 and R.p6 >= 128 then prgRam[a - 0x6000] = v end
  end
  m.cpuClock = function(n)
    if not R.cen then return end
    local c = R.counter - n
    if c < 0 then c = c % 65536; if R.ien then R.pending = true end end
    R.counter = c
  end
  m.irq = function() return R.pending end
end)

-- ===================================================================== Bandai / Jaleco / Irem / Taito
def({ 16, 159 }, "Bandai FCG", function(m, H, R)
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  R.prg, R.mir, R.en, R.latch, R.counter, R.pending = 0, 0, false, 0, 0, false
  m.apply = function()
    H.prg16(0, R.prg % 16); H.prg16(1, H.last16)
    for i = 0, 7 do H.chr1(i, R.chr[i]) end
    H.mirror(VH01[R.mir % 4])
  end
  local function reg(a, v)
    local r = a % 16
    if r <= 7 then R.chr[r] = v
    elseif r == 8 then R.prg = v
    elseif r == 9 then R.mir = v
    elseif r == 0xA then R.en = v % 2 == 1; R.pending = false; R.counter = R.latch; return
    elseif r == 0xB then R.latch = R.latch - R.latch % 256 + v; R.counter = R.counter - R.counter % 256 + v; return
    elseif r == 0xC then R.latch = R.latch % 256 + v * 256; R.counter = R.counter % 256 + v * 256; return
    else return end
    m.apply()
  end
  m.write = reg
  m.write6 = function(a, v) reg(a, v) end
  m.read6 = function(a) return 0 end
  m.cpuClock = function(n)
    if not R.en then return end
    local c = R.counter
    local nc = c - n
    if c > 0 and nc <= 0 then R.pending = true end
    R.counter = nc % 65536
  end
  m.irq = function() return R.pending end
end)

def({ 18 }, "Jaleco SS88006", function(m, H, R)
  R.p = { [0] = 0, 0, 0 }
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  R.mir, R.reload, R.counter, R.en, R.size, R.pending = 0, 0, 0, false, 0xFFFF, false
  local MIR = { [0] = 3, 2, 0, 1 }
  m.apply = function()
    H.prg8(0, R.p[0]); H.prg8(1, R.p[1]); H.prg8(2, R.p[2]); H.prg8(3, H.last8)
    for i = 0, 7 do H.chr1(i, R.chr[i]) end
    H.mirror(MIR[R.mir % 4])
  end
  local function nib(old, v, hi) if hi then return old % 16 + (v % 16) * 16 end return old - old % 16 + v % 16 end
  m.write = function(a, v)
    local page, r = floor(a / 0x1000), a % 4
    if page == 8 then
      local i = floor(r / 2); R.p[i] = nib(R.p[i], v, r % 2 == 1)
    elseif page == 9 then
      if r <= 1 then R.p[2] = nib(R.p[2], v, r == 1) else return end
    elseif page >= 0xA and page <= 0xD then
      local i = (page - 0xA) * 2 + floor(r / 2); R.chr[i] = nib(R.chr[i], v, r % 2 == 1)
    elseif page == 0xE then
      local sh = 16 ^ r
      R.reload = R.reload - (floor(R.reload / sh) % 16) * sh + (v % 16) * sh; return
    elseif page == 0xF then
      if r == 0 then R.pending = false; R.counter = R.reload
      elseif r == 1 then
        R.en = v % 2 == 1; R.pending = false
        if bit(v, 8) == 1 then R.size = 0xF elseif bit(v, 4) == 1 then R.size = 0xFF
        elseif bit(v, 2) == 1 then R.size = 0xFFF else R.size = 0xFFFF end
      elseif r == 2 then R.mir = v; m.apply() end
      return
    end
    m.apply()
  end
  m.cpuClock = function(n)
    if not R.en then return end
    local mod = R.size + 1
    local low = R.counter % mod
    local nl = low - n
    if nl < 0 then R.pending = true; nl = nl % mod end
    R.counter = R.counter - low + nl
  end
  m.irq = function() return R.pending end
end)

def({ 32 }, "Irem G-101", function(m, H, R)
  R.p0, R.p1, R.mode, R.mir = 0, 1, 0, 0
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  m.apply = function()
    if R.mode == 1 then H.prg8(0, H.last8 - 1); H.prg8(2, R.p0) else H.prg8(0, R.p0); H.prg8(2, H.last8 - 1) end
    H.prg8(1, R.p1); H.prg8(3, H.last8)
    for i = 0, 7 do H.chr1(i, R.chr[i]) end
    H.mirror(R.mir == 0 and 2 or 3)
  end
  m.write = function(a, v)
    local page = floor(a / 0x1000)
    if page == 8 then R.p0 = v % 32
    elseif page == 9 then R.mir = v % 2; R.mode = bit(v, 2)
    elseif page == 0xA then R.p1 = v % 32
    elseif page == 0xB then R.chr[a % 8] = v else return end
    m.apply()
  end
end)

def({ 65 }, "Irem H3001", function(m, H, R)
  R.p = { [0] = 0, 1, 0xFE }
  R.chr = { [0] = 0, 0, 0, 0, 0, 0, 0, 0 }
  R.mir, R.en, R.reload, R.counter, R.pending = 0, false, 0, 0, false
  m.apply = function()
    H.prg8(0, R.p[0]); H.prg8(1, R.p[1]); H.prg8(2, R.p[2]); H.prg8(3, H.last8)
    for i = 0, 7 do H.chr1(i, R.chr[i]) end
    H.mirror(R.mir == 0 and 2 or 3)
  end
  m.write = function(a, v)
    local page = floor(a / 0x1000)
    if page == 8 then R.p[0] = v
    elseif page == 9 then
      local r = a % 8
      if r == 1 then R.mir = bit(v, 128)
      elseif r == 3 then R.en = v >= 128; R.pending = false; return
      elseif r == 4 then R.counter = R.reload; R.pending = false; return
      elseif r == 5 then R.reload = R.reload % 256 + v * 256; return
      elseif r == 6 then R.reload = R.reload - R.reload % 256 + v; return
      else return end
    elseif page == 0xA then R.p[1] = v
    elseif page == 0xB then R.chr[a % 8] = v
    elseif page == 0xC then R.p[2] = v else return end
    m.apply()
  end
  m.cpuClock = function(n)
    if not R.en or R.counter <= 0 then return end
    R.counter = R.counter - n
    if R.counter <= 0 then R.counter = 0; R.pending = true; R.en = false end
  end
  m.irq = function() return R.pending end
end)

local function taito(m, H, R, irq)
  R.p0, R.p1, R.mir = 0, 1, 0
  R.c2 = { [0] = 0, 1 }
  R.c1 = { [0] = 4, 5, 6, 7 }
  if irq then scanlineIrq(m, R) end
  m.apply = function()
    H.prg8(0, R.p0); H.prg8(1, R.p1); H.prg8(2, H.last8 - 1); H.prg8(3, H.last8)
    H.chr2(0, R.c2[0]); H.chr2(2, R.c2[1])
    for i = 0, 3 do H.chr1(4 + i, R.c1[i]) end
    H.mirror(R.mir == 0 and 2 or 3)
  end
  m.write = function(a, v)
    local page, r = floor(a / 0x2000) * 2, a % 4
    if page == 8 then
      if r == 0 then R.p0 = v % 64; if not irq then R.mir = bit(v, 64) end
      elseif r == 1 then R.p1 = v % 64
      else R.c2[r - 2] = v end
    elseif page == 0xA then R.c1[r] = v
    elseif page == 0xC and irq then
      if r == 0 then R.latch = (255 - v) elseif r == 1 then R.counter = 0; R.reload = true
      elseif r == 2 then R.enabled = true else R.enabled = false; R.pending = false end
      return
    elseif page == 0xE and irq then R.mir = bit(v, 64)
    else return end
    m.apply()
  end
end
def({ 33 }, "Taito TC0190", function(m, H, R) taito(m, H, R, false) end)
def({ 48 }, "Taito TC0690", function(m, H, R) taito(m, H, R, true) end)

def({ 80, 207 }, "Taito X1-005", function(m, H, R)
  local nt207 = m.number == 207
  R.c2 = { [0] = 0, 2 }
  R.c1 = { [0] = 4, 5, 6, 7 }
  R.p = { [0] = 0, 1, H.last8 - 1 }
  R.mir = 0
  R.ram = {}
  for i = 0, 127 do R.ram[i] = 0 end
  m.apply = function()
    H.prg8(0, R.p[0]); H.prg8(1, R.p[1]); H.prg8(2, R.p[2]); H.prg8(3, H.last8)
    H.chr1(0, R.c2[0] - R.c2[0] % 2); H.chr1(1, R.c2[0] - R.c2[0] % 2 + 1)
    H.chr1(2, R.c2[1] - R.c2[1] % 2); H.chr1(3, R.c2[1] - R.c2[1] % 2 + 1)
    for i = 0, 3 do H.chr1(4 + i, R.c1[i]) end
    if nt207 then
      local a, b = bit(R.c2[0], 128), bit(R.c2[1], 128)
      H.setNT(0, H.ciram(a), 0, true); H.setNT(1, H.ciram(a), 0, true)
      H.setNT(2, H.ciram(b), 0, true); H.setNT(3, H.ciram(b), 0, true)
    else
      H.mirror(R.mir == 0 and 3 or 2)
    end
  end
  m.write6 = function(a, v)
    if a >= 0x7F00 then R.ram[a % 128] = v; return end
    if a < 0x7EF0 then return end
    local r = a - 0x7EF0
    if r <= 1 then R.c2[r] = nt207 and v or v % 128
    elseif r <= 5 then R.c1[r - 2] = v
    elseif r <= 7 then R.mir = v % 2
    elseif r <= 9 then return
    elseif r <= 0xB then R.p[0] = v
    elseif r <= 0xD then R.p[1] = v
    else R.p[2] = v end
    m.apply()
  end
  m.read6 = function(a)
    if a >= 0x7F00 then return R.ram[a % 128] end
    return floor(a / 256)
  end
end)

def({ 82 }, "Taito X1-017", function(m, H, R)
  R.c2 = { [0] = 0, 2 }
  R.c1 = { [0] = 4, 5, 6, 7 }
  R.p = { [0] = 0, 1, 2 }
  R.ctl = 0
  local prgRam = m.prgRam
  m.apply = function()
    H.prg8(0, R.p[0]); H.prg8(1, R.p[1]); H.prg8(2, R.p[2]); H.prg8(3, H.last8)
    local a, b = 0, 4
    if bit(R.ctl, 2) == 1 then a, b = 4, 0 end
    local x, y = R.c2[0] - R.c2[0] % 2, R.c2[1] - R.c2[1] % 2
    H.chr1(a, x); H.chr1(a + 1, x + 1); H.chr1(a + 2, y); H.chr1(a + 3, y + 1)
    for i = 0, 3 do H.chr1(b + i, R.c1[i]) end
    H.mirror(R.ctl % 2 == 0 and 3 or 2)
  end
  m.write6 = function(a, v)
    if a < 0x7EF0 or a > 0x7EFC then
      if a < 0x7400 then prgRam[a - 0x6000] = v end
      return
    end
    local r = a - 0x7EF0
    if r <= 1 then R.c2[r] = v
    elseif r <= 5 then R.c1[r - 2] = v
    elseif r == 6 then R.ctl = v
    elseif r <= 9 then return
    else R.p[r - 0xA] = floor(v / 4) end
    m.apply()
  end
  m.read6 = function(a) if a < 0x7400 then return prgRam[a - 0x6000] end return floor(a / 256) end
end)

-- ===================================================================== simple discrete boards
local function simple(nums, name, onWrite, where)
  def(nums, name, function(m, H, R)
    R.v = 0
    m.apply = function() onWrite(H, R.v, m) end
    if where == 6 then m.write6 = function(a, v) R.v = v; m.apply() end
    elseif where == 7 then m.write6 = function(a, v) if a >= 0x7000 then R.v = v; m.apply() end end
    else m.write = function(a, v) R.v = v; m.apply() end end
  end)
end
simple({ 11 }, "Color Dreams", function(H, v) H.prg32(v % 4); H.chr8(floor(v / 16)) end)
simple({ 66 }, "GxROM", function(H, v) H.prg32(floor(v / 16) % 4); H.chr8(v % 4) end)
simple({ 38 }, "Bit Corp. (38)", function(H, v) H.prg32(v % 4); H.chr8(floor(v / 4) % 4) end, 7)
simple({ 87 }, "Jaleco/Konami (87)", function(H, v) H.prg16(0, 0); H.prg16(1, H.last16 > 0 and 1 or 0); H.chr8((v % 2) * 2 + bit(v, 2)) end, 6)
simple({ 140 }, "Jaleco JF-11/14", function(H, v) H.prg32(floor(v / 16) % 4); H.chr8(v % 16) end, 6)
simple({ 70 }, "Bandai (70)", function(H, v) H.prg16(0, floor(v / 16)); H.prg16(1, H.last16); H.chr8(v % 16) end)
simple({ 152 }, "Bandai (152)", function(H, v) H.prg16(0, floor(v / 16) % 8); H.prg16(1, H.last16); H.chr8(v % 16); H.mirror(bit(v, 128)) end)
simple({ 94 }, "Capcom (94)", function(H, v) H.prg16(0, floor(v / 4) % 8); H.prg16(1, H.last16); H.chr8(0) end)
simple({ 180 }, "Nichibutsu (180)", function(H, v) H.prg16(0, 0); H.prg16(1, v % 8); H.chr8(0) end)
simple({ 97 }, "Irem TAM-S1", function(H, v) H.prg16(0, H.last16); H.prg16(1, v % 16); H.chr8(0) end)
simple({ 78 }, "Irem / Jaleco (78)", function(H, v, m)
  H.prg16(0, v % 8); H.prg16(1, H.last16); H.chr8(floor(v / 16))
  if H.info.submapper == 1 then H.mirror(bit(v, 8)) else H.mirror(bit(v, 8) == 1 and 2 or 3) end
end)

def({ 71 }, "Camerica", function(m, H, R)
  R.bank, R.mir = 0, -1
  m.apply = function()
    H.prg16(0, R.bank); H.prg16(1, H.last16); H.chr8(0)
    if R.mir >= 0 then H.mirror(R.mir) end
  end
  m.write = function(a, v)
    if a >= 0xC000 then R.bank = v; m.apply()
    elseif a >= 0x9000 and a < 0xA000 then R.mir = bit(v, 16); m.apply() end
  end
end)

def({ 232 }, "Camerica Quattro", function(m, H, R)
  R.outer, R.inner = 0, 0
  m.apply = function() H.prg16(0, R.outer * 4 + R.inner); H.prg16(1, R.outer * 4 + 3); H.chr8(0) end
  m.write = function(a, v)
    if a < 0xC000 then R.outer = floor(v / 8) % 4 else R.inner = v % 4 end
    m.apply()
  end
end)

def({ 79, 113 }, "AVE NINA-03/06", function(m, H, R)
  local is113 = m.number == 113
  R.v = 0
  m.apply = function()
    local v = R.v
    if is113 then
      H.prg32(floor(v / 8) % 8); H.chr8(v % 8 + bit(v, 64) * 8); H.mirror(v >= 128 and 2 or 3)
    else
      H.prg32(bit(v, 8)); H.chr8(v % 8)
    end
  end
  m.writeLow = function(a, v) if bit(a, 256) == 1 then R.v = v; m.apply() end end
end)
