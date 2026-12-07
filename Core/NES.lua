-- ForeverArcade NES machine: iNES parsing, CPU bus, frame loop, controller, save states.
local _, FA = ...
local floor = math.floor

-- bytes: 0-based table of ROM file bytes (including 16-byte iNES header), n = length
function FA.ParseINES(bytes, n)
  if not (bytes[0] == 78 and bytes[1] == 69 and bytes[2] == 83 and bytes[3] == 26) then
    return nil, "Not an iNES (.nes) file"
  end
  local prgSize = bytes[4] * 16384
  local chrSize = bytes[5] * 8192
  local f6, f7 = bytes[6], bytes[7]
  local mapper = floor(f6 / 16) + floor(f7 / 16) * 16
  -- Old dumps with junk in bytes 12-15 have a bogus high mapper nibble.
  if bytes[12] ~= 0 or bytes[13] ~= 0 or bytes[14] ~= 0 or bytes[15] ~= 0 then
    if floor(f7 / 4) % 4 ~= 2 then mapper = floor(f6 / 16) end
  end
  local trainer = (f6 % 8 >= 4) and 512 or 0
  local mirroring = (f6 % 16 >= 8) and 4 or ((f6 % 2 == 1) and 2 or 3)
  local submapper = 0
  if floor(f7 / 4) % 4 == 2 then -- NES 2.0 header
    mapper = mapper + (bytes[8] % 16) * 256
    submapper = floor(bytes[8] / 16)
  end
  local off = 16 + trainer
  if n < off + prgSize + chrSize then return nil, "ROM file is truncated" end
  local prg = {}
  for i = 0, prgSize - 1 do prg[i] = bytes[off + i] end
  local chr
  if chrSize > 0 then
    chr = {}
    for i = 0, chrSize - 1 do chr[i] = bytes[off + prgSize + i] end
  end
  return {
    mapper = mapper, prg = prg, prgSize = prgSize, chr = chr, chrSize = chrSize,
    mirroring = mirroring, battery = (f6 % 4 >= 2), submapper = submapper,
  }
end

-- Brightness of each NES colour (FCEUX palette), used by the Zapper's light sensor.
local LIGHT = {}
do
  local P = { 0x74,0x24,0x00,0x44,0x8C,0xA8,0xA4,0x7C,0x40,0x00,0x00,0x00,0x18,0,0,0,
              0xBC,0x70,0x38,0x80,0xBC,0xE4,0xD8,0xC8,0x88,0x94,0xA8,0x90,0x80,0,0,0,
              0xFC,0xBC,0x94,0x88,0x78,0x74,0x74,0x98,0xBC,0xD0,0xDC,0xF8,0xE8,0x78,0,0,
              0xFC,0xE4,0xD4,0xC8,0xC4,0xC4,0xBC,0xD8,0xE4,0xFC,0xF0,0xFC,0xFC,0xC4,0,0 }
  -- P holds the max channel per colour (rough luminance); bright = near white
  for i = 0, 63 do LIGHT[i] = (P[i + 1] >= 0xC4 and (i >= 0x20 or i == 0x10)) end
end

-- Buttons bitmask (matches the NES shift order)
FA.BTN = { A = 1, B = 2, SELECT = 4, START = 8, UP = 16, DOWN = 32, LEFT = 64, RIGHT = 128 }

function FA.NewNES(bytes, n)
  local info, err = FA.ParseINES(bytes, n)
  if not info then return nil, err end
  local nes = { info = info }
  local ppuProxy = { setMirroring = function() end, setNT = function() end, ciram = {} }
  local mapper, merr = FA.NewMapper(info.mapper, info, ppuProxy)
  if not mapper then return nil, merr end
  local ppu = FA.NewPPU(mapper)
  ppuProxy.setMirroring = ppu.setMirroring
  ppuProxy.setNT = ppu.setNT
  ppuProxy.ciram = ppu.ciram
  ppu.setMirroring(info.mirroring)
  mapper.apply()
  nes.ppu, nes.mapper = ppu, mapper

  local ram = {}
  for i = 0, 2047 do ram[i] = 0 end
  local apu = FA.NewAPU()
  nes.apu = apu
  local apuWrite, apuStatus = apu.write, apu.status
  nes.ram = ram
  local prg, prgOff, prgRam = mapper.prg, mapper.prgOff, mapper.prgRam
  local prgRamSize = mapper.prgRamSize
  local readLow, writeLow = mapper.readLow, mapper.writeLow
  local read6, write6 = mapper.read6, mapper.write6
  local readReg, writeReg = ppu.readReg, ppu.writeReg
  local buttons, shift, strobe = 0, 0, 0
  local buttons2, shift2 = 0, 0
  local zapper = { on = false, x = -1, y = -1, trigger = false }
  nes.zapper = zapper
  local curLine = 0
  local fbRef
  nes.sramDirty = false
  local cpu
  local dmaBuf = {}
  -- for the CPU's block recompiler: ROM bytes without side effects, a cache key that names the
  -- physical ROM bytes (bank switching changes it), and a count of reads that change state
  -- each time ($2007, controllers, mapper read hooks), which stops idle-loop skipping
  local jb = { ram = ram, volatile = 0 }
  function jb.codeByte(pc)
    local q = pc - 0x8000
    local r = q % 8192
    return prg[prgOff[(q - r) / 8192] + r]
  end
  function jb.codeKey(pc)
    local q = pc - 0x8000
    local r = q % 8192
    return pc * 4194304 + prgOff[(q - r) / 8192] + r
  end

  local function read(a)
    if a < 0x2000 then
      return ram[a % 2048]
    elseif a >= 0x8000 then
      local q = a - 0x8000
      local r = q % 8192
      return prg[prgOff[(q - r) / 8192] + r]
    elseif a < 0x4000 then
      local r = a % 8
      if r == 7 then jb.volatile = jb.volatile + 1 end
      return readReg(r)
    elseif a >= 0x6000 then
      if read6 then jb.volatile = jb.volatile + 1; return read6(a) end
      return prgRam[a - 0x6000]
    elseif a == 0x4016 then
      jb.volatile = jb.volatile + 1
      local b
      if strobe == 1 then b = buttons % 2
      else b = shift % 2; shift = (shift - b) / 2 + 128 end
      return 64 + b
    elseif a == 0x4017 then
      jb.volatile = jb.volatile + 1
      if zapper.on then
        local light = false
        local zx, zy = zapper.x, zapper.y
        if zx >= 0 and zy >= 0 and curLine >= zy and curLine < zy + 26 then
          local fb = fbRef
          for dy = -1, 1 do
            for dx = -1, 1 do
              local px, py = zx + dx, zy + dy
              if px >= 0 and px < 256 and py >= 0 and py < 240 then
                local c = fb[py * 256 + px]
                if c >= 0 and LIGHT[c] then light = true end
              end
            end
          end
        end
        return 64 + (zapper.trigger and 16 or 0) + (light and 0 or 8)
      end
      local b
      if strobe == 1 then b = buttons2 % 2
      else b = shift2 % 2; shift2 = (shift2 - b) / 2 + 128 end
      return 64 + b
    elseif a == 0x4015 then
      return apuStatus()
    elseif a >= 0x4020 and readLow then
      jb.volatile = jb.volatile + 1
      return readLow(a)
    end
    return (a - a % 256) / 256
  end

  local function write(a, v)
    if a < 0x2000 then
      ram[a % 2048] = v
    elseif a >= 0x8000 then
      mapper.write(a, v)
    elseif a < 0x4000 then
      writeReg(a % 8, v)
    elseif a == 0x4014 then
      local base = v * 256
      for i = 0, 255 do dmaBuf[i] = read(base + i) end
      ppu.oamDMA(dmaBuf)
      cpu.stall = cpu.stall + 513 + (cpu.cycles() % 2)
    elseif a < 0x4014 or a == 0x4015 or a == 0x4017 then
      apuWrite(a, v)
    elseif a == 0x4016 then
      local ns = v % 2
      if strobe == 1 and ns == 0 then shift = buttons; shift2 = buttons2 end
      strobe = ns
      if strobe == 1 then shift = buttons; shift2 = buttons2 end
    elseif a >= 0x6000 then
      if write6 then
        write6(a, v); nes.sramDirty = true
      elseif prgRam[a - 0x6000] ~= v then
        prgRam[a - 0x6000] = v; nes.sramDirty = true
      end
    elseif a >= 0x4020 and writeLow then
      writeLow(a, v)
    end
  end

  cpu = FA.NewCPU(read, write, jb)
  nes.cpu = cpu
  ppu.nmiOut = function() cpu.nmiPending = true end
  fbRef = ppu.fb
  ppu.a12Rise = mapper.a12
  cpu.irqLine = mapper.irq
  cpu.reset()

  function nes.setButtons(b, b2) buttons = b; buttons2 = b2 or 0 end

  local lineAcc = 0
  local cpuClock = mapper.cpuClock
  local function runLine()
    lineAcc = lineAcc + 341
    local n = floor(lineAcc / 3)
    lineAcc = lineAcc - n * 3
    nes.debt = (nes.debt or 0) + n
    local used = cpu.run(nes.debt)
    nes.debt = nes.debt - used
    if cpuClock then cpuClock(used) end
  end

  -- Runs one full frame (262 scanlines). render=false skips pixel work for frame skipping
  -- but still draws lines with sprite 0 so games that wait on its hit keep correct timing.
  function nes.frame(render)
    local scan = mapper.scanline
    for y = 0, 239 do
      curLine = y
      if ppu.renderingEnabled() then
        ppu.renderLine(y, render)
        if scan then scan(y) end
      elseif render ~= false then
        ppu.blankLine(y)
      end
      if y == 0 or y == 65 or y == 131 or y == 196 then apu.clockStep() end
      runLine()
    end
    curLine = 240
    runLine() -- 240 post-render
    if mapper.vblank then mapper.vblank() end
    ppu.setVBlank()
    for _ = 241, 260 do runLine() end
    ppu.clearFlags()
    ppu.preRender()
    if scan and ppu.renderingEnabled() then scan(-1) end
    runLine()
  end

  function nes.reset()
    cpu.reset()
  end
  nes.read, nes.write = read, write -- used by tests and debugging
  function nes._setLine(y) curLine = y end

  function nes.getState()
    local r = {}
    for i = 0, 2047 do r[i] = ram[i] end
    local pr = {}
    for i = 0, prgRamSize - 1 do pr[i] = prgRam[i] end
    local st = { cpu = cpu.getState(), ram = r, prgRam = pr, ppu = ppu.getState(),
                 mapper = mapper.getState(), debt = nes.debt or 0, lineAcc = lineAcc, apu = apu.getState() }
    if mapper.chrWritable then
      local c = {}
      for i = 0, mapper.chrRamSize - 1 do c[i] = mapper.chr[mapper.chrRamBase + i] end
      st.chrRam = c
    end
    return st
  end
  function nes.setState(st)
    cpu.setState(st.cpu)
    for i = 0, 2047 do ram[i] = st.ram[i] end
    for i = 0, prgRamSize - 1 do prgRam[i] = st.prgRam[i] or 0 end
    if st.chrRam and mapper.chrWritable then
      for i = 0, mapper.chrRamSize - 1 do mapper.chr[mapper.chrRamBase + i] = st.chrRam[i] or 0 end
      if ppu.chrChanged then ppu.chrChanged() end
    end
    mapper.setState(st.mapper)
    if st.apu then apu.setState(st.apu) end
    ppu.setState(st.ppu)
    nes.debt, lineAcc = st.debt, st.lineAcc
  end

  return nes
end
