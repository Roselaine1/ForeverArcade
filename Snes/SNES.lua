-- ForeverArcade SNES machine: cartridge (LoROM/HiROM/ExHiROM), memory map with lazily materialised
-- ROM pages, WRAM/SRAM, CPU I/O (NMI/IRQ timers, multiply/divide, joypads), DMA and HDMA, the APU side
-- (SPC700 with catch-up scheduling, timers, DSP register file) and a clean-room implementation of the
-- sound CPU's boot upload protocol, so no Nintendo boot ROM is needed.
local _, FA = ...
local floor = math.floor

FA.SBTN = { B = 0x8000, Y = 0x4000, SELECT = 0x2000, START = 0x1000, UP = 0x800, DOWN = 0x400, LEFT = 0x200,
            RIGHT = 0x100, A = 0x80, X = 0x40, L = 0x20, R = 0x10 }

-- rom = { size = n, chunks = { string, ... } } with 4096-byte chunks (copier header already removed)
local function romReader(rom)
  local chunks = rom.chunks
  local cs = rom.chunkSize or 4096
  return function(i)
    local c = chunks[floor(i / cs) + 1]
    if not c then return 0 end
    return c:byte(i % cs + 1) or 0
  end
end

-- Coprocessor chips we can't emulate (chip byte in the header)
local UNSUPPORTED_CHIP = {
  [0x03] = "DSP-1", [0x04] = "DSP-1", [0x05] = "DSP-1", [0x13] = "Super FX", [0x14] = "Super FX", [0x15] = "Super FX",
  [0x1A] = "Super FX", [0x33] = "SA-1", [0x34] = "SA-1", [0x35] = "SA-1", [0x36] = "SA-1", [0x43] = "S-DD1",
  [0x45] = "S-DD1", [0xF3] = "CX4", [0xF5] = "SPC7110", [0xF9] = "SPC7110", [0xE3] = "Super Game Boy",
  [0x25] = "OBC1", [0x55] = "S-RTC", [0xF6] = "ST010",
}

FA.SnesUnsupportedChips = UNSUPPORTED_CHIP

function FA.SnesHeader(rom)
  local byte = romReader(rom)
  local best, bestScore
  for _, cand in ipairs({ { 0x7FC0, "lo" }, { 0xFFC0, "hi" }, { 0x40FFC0, "exhi" } }) do
    local h, kind = cand[1], cand[2]
    if h + 0x40 <= rom.size then
      local score = 0
      local mode = byte(h + 0x15)
      local csum = byte(h + 0x1E) + byte(h + 0x1F) * 256
      local comp = byte(h + 0x1C) + byte(h + 0x1D) * 256
      if csum + comp == 0xFFFF then score = score + 4 end
      local m = mode % 16
      if (kind == "lo" and m == 0) or (kind == "hi" and m == 1) or (kind == "exhi" and m == 5) then score = score + 3 end
      if mode >= 0x20 and mode <= 0x3F then score = score + 1 end
      local reset = byte(h + 0x3C) + byte(h + 0x3D) * 256
      if reset >= 0x8000 then score = score + 2 end
      local printable = 0
      for i = 0, 20 do local c = byte(h + i); if c >= 32 and c < 127 then printable = printable + 1 end end
      if printable >= 18 then score = score + 1 end
      local op = byte((h - h % 0x10000) + (reset % 0x8000) + (kind == "lo" and 0 or 0x8000))
      if op == 0x78 or op == 0x18 or op == 0x4C or op == 0x5C or op == 0x9C or op == 0xC2 or op == 0xE2 then score = score + 2 end
      if not bestScore or score > bestScore then best, bestScore = cand, score end
    end
  end
  local h, kind = best[1], best[2]
  local title = {}
  for i = 0, 20 do local c = byte(h + i); title[#title + 1] = (c >= 32 and c < 127) and string.char(c) or " " end
  local chip = byte(h + 0x16)
  local sramK = byte(h + 0x18)
  return {
    mapping = kind, title = (table.concat(title):gsub("%s+$", "")), chip = chip,
    unsupported = UNSUPPORTED_CHIP[chip], fast = byte(h + 0x15) >= 0x30,
    sramSize = (sramK > 0 and sramK <= 8) and 1024 * 2 ^ sramK or 0,
    battery = (chip % 16 == 2) or (chip % 16 == 5) or (chip % 16 == 6),
    pal = byte(h + 0x19) >= 2 and byte(h + 0x19) <= 12,
  }
end

function FA.NewSNES(rom)
  local info = FA.SnesHeader(rom)
  if info.unsupported then return nil, "needs the " .. info.unsupported .. " chip, which isn't supported" end
  local snes = { info = info, kind = "snes", width = 256, fps = info.pal and 50.007 or 60.0988 }
  local romByte = romReader(rom)
  local romSize = rom.size
  -- ------------------------------------------------------------ memory
  local wram, sram = {}, {}
  for i = 0, 131071 do wram[i] = 0 end
  local sramSize = info.sramSize
  for i = 0, math.max(sramSize, 1) - 1 do sram[i] = 0 end
  snes.wram, snes.sram, snes.sramSize, snes.battery = wram, sram, sramSize, info.battery and sramSize > 0
  snes.sramDirty = false
  local pageT, pageO, pageW, romOff = {}, {}, {}, {}
  local romPages = {}
  local function mapRom(idx, off) romOff[idx] = off % romSize end
  local function mapRam(idx, t, off, writable) pageT[idx], pageO[idx], pageW[idx] = t, off, writable end
  for bank = 0, 255 do
    local b = bank % 128
    for p = 0, 7 do
      local idx = bank * 8 + p
      local addr = p * 8192
      if bank == 0x7E or bank == 0x7F then
        mapRam(idx, wram, (bank - 0x7E) * 65536 + addr, true)
      elseif b <= 0x3F and p == 0 then
        mapRam(idx, wram, 0, true)
      elseif info.mapping == "lo" then
        if p >= 4 then mapRom(idx, b * 32768 + (addr - 32768))
        elseif b >= 0x70 and b <= 0x7D and sramSize > 0 then mapRam(idx, sram, ((b - 0x70) * 32768 + addr) % sramSize, true)
        elseif b >= 0x40 then mapRom(idx, b * 32768 + addr % 32768) end
      else -- hi / exhi
        local base = (info.mapping == "exhi" and bank < 0x80) and 0x400000 or 0
        if b >= 0x40 then mapRom(idx, base + (b % 64) * 65536 + addr)
        elseif p >= 4 then mapRom(idx, base + (b % 64) * 65536 + addr)
        elseif p == 3 and b >= 0x20 and sramSize > 0 then mapRam(idx, sram, ((b - 0x20) * 8192) % sramSize, true) end
      end
    end
  end
  -- ROM pages are built from the chunk strings the first time they're touched
  local function romPage(idx)
    local off = romOff[idx]
    if not off then return nil end
    local key = off - off % 8192
    local t = romPages[key]
    if not t then
      t = {}
      for i = 0, 8191 do t[i] = romByte((key + i) % romSize) end
      romPages[key] = t
    end
    pageT[idx], pageO[idx], pageW[idx] = t, off - key, false
    return t
  end

  local ppu = FA.NewSnesPPU()
  snes.ppu = ppu
  local cpu
  local io = { nmitimen = 0, htime = 0x1FF, vtime = 0x1FF, wrmpya = 0xFF, wrdiv = 0xFFFF, rddiv = 0, rdmpy = 0,
               rdnmi = 0, timeup = false, hdmaen = 0, memsel = 0, wmadd = 0, joy = { 0, 0 }, joyShift = { 0, 0 },
               joyLatch = 0, autoJoy = { 0, 0 }, wrio = 0xFF }
  snes.io = io
  local buttons = { 0, 0 }
  function snes.setButtons(b1, b2) buttons[1] = b1 or 0; buttons[2] = b2 or 0 end

  -- ------------------------------------------------------------ timing
  local LINES = info.pal and 312 or 262
  local CPL = 170.5          -- CPU cycles per scanline (1364 master clocks / ~8)
  local SPC_PER_CPU = (1024000 / 60.0988) / (262 * CPL)
  local frameStart, lineStart, lineIdx = 0, 0, 0
  local function hpos() return floor((cpu.T.now - lineStart) * 340 / CPL) end

  -- ------------------------------------------------------------ APU (SPC700 side)
  local aram = {}
  for i = 0, 65535 do aram[i] = 0 end
  local dsp = {}
  for i = 0, 127 do dsp[i] = 0 end
  local apu = { toSpc = { [0] = 0, 0, 0, 0 }, toCpu = { [0] = 0xAA, 0xBB, 0, 0 }, control = 0x80, dspAddr = 0,
                target = { [0] = 0, 0, 0 }, stage = { [0] = 0, 0, 0 }, counter = { [0] = 0, 0, 0 }, lastT = 0,
                hle = "wait_cc", hleAddr = 0, hleIndex = 0, hleLast = 0 }
  snes.apu = apu
  snes.aram, snes.dsp = aram, dsp
  local spc

  -- ------------------------------------------------------------ notes for the WoW sound player
  -- WoW can only play pre-made files, so the DSP isn't mixed here. Instead it reports what it is asked
  -- to play: key-ons (a snapshot of the voice plus an identity for its BRR sample), key-offs, envelope
  -- register changes and FLG (reset/mute). The player in UI/SnesAudio.lua consumes snes.snd each frame.
  local snd = { n = 0 }
  snes.snd = snd
  local aramVer = {}
  for i = 0, 255 do aramVer[i] = 0 end
  local function bumpAll() for i = 0, 255 do aramVer[i] = aramVer[i] + 1 end end
  local sampleCache, sampleCacheN = {}, 0
  local fmt = string.format
  -- walks BRR blocks from addr until the END flag; returns bytes, block count, last header, pages used
  local function walkBRR(addr, bytes, pages)
    local blocks, hdr = 0, 0
    repeat
      hdr = aram[addr]
      for i = 0, 8 do
        local a = (addr + i) % 65536
        bytes[#bytes + 1] = aram[a]
        pages[floor(a / 256)] = true
      end
      addr = (addr + 9) % 65536
      blocks = blocks + 1
    until hdr % 2 == 1 or blocks >= 7281
    return blocks, hdr
  end
  local function hexOf(t)
    local parts = {}
    for i = 1, #t do parts[i] = fmt("%02x", t[i]) end
    return table.concat(parts)
  end
  local function buildSample(start, loopA)
    local main, pg = {}, {}
    local blocks, hdr = walkBRR(start, main, pg)
    local info = { start = start, blocks = blocks, loop = -1 }
    local h1, h2 = 0, 0
    local function feed(b) h1 = (h1 * 31 + b) % 4294967291; h2 = (h2 * 37 + b + 1) % 2147483647 end
    for i = 1, #main do feed(main[i]) end
    if floor(hdr / 2) % 2 == 1 then -- END block has the loop flag: playback continues at loopA
      local d = (loopA - start) % 65536
      if d < blocks * 9 and d % 9 == 0 then
        info.loop = d / 9
        feed(256); feed(info.loop % 256); feed(floor(info.loop / 256))
      else
        local lp = {}
        walkBRR(loopA, lp, pg)
        info.loop = blocks -- loop data follows the main data
        info.loopHex = hexOf(lp)
        feed(257)
        for i = 1, #lp do feed(lp[i]) end
      end
    end
    info.id = fmt("%08x%08x", h1, h2)
    info.hex = hexOf(main)
    info.pages = {}
    for p in pairs(pg) do info.pages[#info.pages + 1] = p; info.pages[#info.pages + 1] = aramVer[p] end
    return info
  end
  local function sampleInfo(srcn)
    local e = dsp[0x5D] * 256 + srcn * 4
    local start = aram[e % 65536] + aram[(e + 1) % 65536] * 256
    local loopA = aram[(e + 2) % 65536] + aram[(e + 3) % 65536] * 256
    local key = start * 65536 + loopA
    local c = sampleCache[key]
    if c then
      local pages = c.pages
      for i = 1, #pages, 2 do
        if aramVer[pages[i]] ~= pages[i + 1] then c = nil; break end
      end
      if c then return c end
    end
    c = buildSample(start, loopA)
    sampleCacheN = sampleCacheN + 1
    if sampleCacheN > 512 then sampleCache = {}; sampleCacheN = 1 end -- games that stream samples
    sampleCache[key] = c
    return c
  end
  snes.sampleInfo = sampleInfo
  local function sndPush(ev)
    local n = snd.n + 1
    if n > 1024 then n = 1 end -- nobody is listening: start over rather than grow
    snd[n] = ev; snd.n = n
  end
  local function signed8(v) return v >= 128 and v - 256 or v end
  local function dspWrite(r, v)
    local reg = r % 16
    if r == 0x4C then
      if v == 0 then return end
      dsp[0x7C] = FA.AND[dsp[0x7C] * 256 + 255 - v]
      local t = spc.cycles()
      local non = dsp[0x3D]
      for vo = 0, 7 do
        if floor(v / 2 ^ vo) % 2 == 1 then
          local b = vo * 16
          local noise = floor(non / 2 ^ vo) % 2 == 1
          sndPush({ k = 1, v = vo, t = t, s = (not noise) and sampleInfo(dsp[b + 4]) or nil, noise = noise,
                    nclk = dsp[0x6C] % 32, p = (dsp[b + 2] + dsp[b + 3] * 256) % 16384,
                    a1 = dsp[b + 5], a2 = dsp[b + 6], g = dsp[b + 7],
                    vl = signed8(dsp[b]), vr = signed8(dsp[b + 1]) })
        end
      end
    elseif r == 0x5C then
      if v == 0 then return end
      local t = spc.cycles()
      for vo = 0, 7 do
        if floor(v / 2 ^ vo) % 2 == 1 then sndPush({ k = 2, v = vo, t = t }) end
      end
    elseif r < 0x80 and (reg == 5 or reg == 7) then
      local b = r - reg
      sndPush({ k = 3, v = b / 16, t = spc.cycles(), a1 = dsp[b + 5], a2 = dsp[b + 6], g = dsp[b + 7] })
    elseif r == 0x6C then
      sndPush({ k = 4, t = spc.cycles(), flg = v })
    end
  end
  local function timers()
    local now = spc.cycles()
    local el = now - apu.lastT
    if el <= 0 then return end
    apu.lastT = now
    for t = 0, 2 do
      if floor(apu.control / 2 ^ t) % 2 == 1 then
        local period = (t == 2) and 16 or 128
        local tgt = apu.target[t]
        if tgt == 0 then tgt = 256 end
        local s = apu.stage[t] + el / period
        local ticks = floor(s / tgt)
        apu.stage[t] = s - ticks * tgt
        apu.counter[t] = (apu.counter[t] + ticks) % 16
      end
    end
  end
  -- for the sound CPU's idle-loop skipping: every write, and every timer-counter read
  local spcBus = { writes = 0, timer = 0 }
  local function rdS(a)
    if a >= 0xF0 and a <= 0xFF then
      if a >= 0xF4 and a <= 0xF7 then return apu.toSpc[a - 0xF4]
      elseif a >= 0xFD then
        spcBus.timer = spcBus.timer + 1
        timers(); local v = apu.counter[a - 0xFD]; apu.counter[a - 0xFD] = 0; return v
      elseif a == 0xF2 then return apu.dspAddr
      elseif a == 0xF3 then
        local r = apu.dspAddr % 128
        if r % 16 == 8 or r % 16 == 9 then return 0 end -- ENVX / OUTX (no sample playback)
        return dsp[r]
      end
      return aram[a]
    end
    if a >= 0xFFC0 and apu.control >= 128 then return 0xEF end -- boot ROM area: halts, see HLE below
    return aram[a]
  end
  local function wrS(a, v)
    spcBus.writes = spcBus.writes + 1
    if a >= 0xF0 and a <= 0xFF then
      if a == 0xF1 then
        timers()
        for t = 0, 2 do
          local was, now = floor(apu.control / 2 ^ t) % 2, floor(v / 2 ^ t) % 2
          if was == 0 and now == 1 then apu.stage[t] = 0; apu.counter[t] = 0 end
        end
        if floor(v / 16) % 2 == 1 then apu.toSpc[0] = 0; apu.toSpc[1] = 0 end
        if floor(v / 32) % 2 == 1 then apu.toSpc[2] = 0; apu.toSpc[3] = 0 end
        apu.control = v
      elseif a == 0xF2 then apu.dspAddr = v
      elseif a == 0xF3 then
        local r = apu.dspAddr
        if r < 128 then
          dsp[r] = v
          local reg = r % 16
          if r == 0x4C or r == 0x5C or r == 0x6C or reg == 5 or reg == 7 then dspWrite(r, v) end
        end
      elseif a >= 0xF4 and a <= 0xF7 then apu.toCpu[a - 0xF4] = v
      elseif a >= 0xFA and a <= 0xFC then timers(); apu.target[a - 0xFA] = v
      end
      aram[a] = v
      return
    end
    if aram[a] ~= v then
      aram[a] = v
      local p = (a - a % 256) / 256
      aramVer[p] = aramVer[p] + 1
    end
  end
  -- the sound-CPU cycle at which the next enabled timer ticks (its counter changes)
  local function nextTimerTick()
    local best = nil
    for t = 0, 2 do
      if floor(apu.control / 2 ^ t) % 2 == 1 then
        local period = (t == 2) and 16 or 128
        local tgt = apu.target[t]
        if tgt == 0 then tgt = 256 end
        -- next increment of this timer's counter (it may already be due: then it's <= now)
        local at = apu.lastT + (tgt - apu.stage[t]) * period
        if not best or at < best then best = at end
      end
    end
    return best
  end
  spc = FA.NewSPC700(rdS, wrS, { bus = spcBus, nextEvent = nextTimerTick })
  snes.spc = spc
  local function hleEnter()
    apu.hle = "wait_cc"
    apu.toCpu[0], apu.toCpu[1] = 0xAA, 0xBB
    for i = 0, 0xEF do aram[i] = 0 end
    aramVer[0] = aramVer[0] + 1
  end
  local function hleJump(addr)
    apu.hle = nil
    spc.setState({ 0, 0, 0, 0xEF, addr, 0x02, spc.cycles(), false })
  end
  -- one step of the boot ROM's upload protocol, driven by what the main CPU has written to the ports
  local function hleStep()
    local p = apu.toSpc
    if apu.hle == "wait_cc" then
      if p[0] == 0xCC then
        apu.toCpu[0] = 0xCC
        apu.hleLast = 0xCC
        local addr = p[2] + p[3] * 256
        if p[1] == 0 then hleJump(addr) else apu.hle = "xfer"; apu.hleAddr = addr; apu.hleIndex = 0 end
      end
    elseif apu.hle == "xfer" then
      local p0 = p[0]
      if p0 ~= apu.hleLast then
        apu.hleLast = p0
        if p0 == apu.hleIndex % 256 then
          wrS((apu.hleAddr + apu.hleIndex) % 65536, p[1])
          apu.toCpu[0] = p0
          apu.hleIndex = apu.hleIndex + 1
        else
          apu.toCpu[0] = p0
          local addr = p[2] + p[3] * 256
          if p[1] == 0 then hleJump(addr) else apu.hleAddr = addr; apu.hleIndex = 0 end
        end
      end
    end
  end
  -- catch-up: run the sound CPU to where the main CPU is now
  local spcBase = 0
  local function spcCatchUp(cpuNow)
    -- whole cycles: the sound CPU's clock stays an integer, so timer arithmetic is exact
    local target = floor(spcBase + (cpuNow - frameStart) * SPC_PER_CPU)
    local cur = spc.cycles()
    if target <= cur then return end
    if apu.hle then
      hleStep()
      if apu.hle then spc.addCycles(target - cur); return end
      cur = spc.cycles()
    end
    spc.run(target - cur)
    if spc.isHalted() then
      local pc = spc.pc()
      if apu.control >= 128 and (pc >= 0xFFC0 or pc == 0) then hleEnter() end
      spc.addCycles(math.max(0, target - spc.cycles()))
    end
  end

  -- ------------------------------------------------------------ DMA / HDMA
  local dma = {}
  for c = 0, 7 do
    dma[c] = { ctl = 0xFF, bbad = 0xFF, a1t = 0xFFFF, a1b = 0xFF, das = 0xFFFF, dasb = 0xFF, a2a = 0xFFFF,
               ntrl = 0xFF, unused = 0xFF, doTransfer = false, active = false }
  end
  snes.dma = dma
  local PATTERN = { [0] = { 0 }, { 0, 1 }, { 0, 0 }, { 0, 0, 1, 1 }, { 0, 1, 2, 3 }, { 0, 1, 0, 1 }, { 0, 0 }, { 0, 0, 1, 1 } }
  local busRead, busWrite, ioRead, ioWrite

  local function runDMA(mask)
    local total = 0
    for c = 0, 7 do
      if floor(mask / 2 ^ c) % 2 == 1 then
        local ch = dma[c]
        local pat = PATTERN[ch.ctl % 8]
        local np = #pat
        local toA = ch.ctl >= 128
        local step = floor(ch.ctl / 8) % 4
        local count = ch.das
        if count == 0 then count = 65536 end
        local bank = ch.a1b * 65536
        local i = 0
        local bb = ch.bbad
        -- fast path: VRAM data port ($2118/$2119) pattern 1, the most common big transfer
        while count > 0 do
          local b = 0x2100 + (bb + pat[i % np + 1]) % 256
          local a = bank + ch.a1t
          if toA then busWrite(a, ioRead(b)) else ioWrite(b, busRead(a)) end
          if step == 0 then ch.a1t = (ch.a1t + 1) % 65536 elseif step == 2 then ch.a1t = (ch.a1t + 65535) % 65536 end
          count = count - 1
          i = i + 1
        end
        ch.das = 0
        total = total + i + 8
      end
    end
    cpu.T.extra = cpu.T.extra + total
  end

  local function hdmaLoad(ch)
    local bank = ch.a1b * 65536
    ch.ntrl = busRead(bank + ch.a2a)
    ch.a2a = (ch.a2a + 1) % 65536
    if ch.ctl % 128 >= 64 then
      ch.das = busRead(bank + ch.a2a) + busRead(bank + (ch.a2a + 1) % 65536) * 256
      ch.a2a = (ch.a2a + 2) % 65536
    end
    if ch.ntrl == 0 then ch.active = false end
    ch.doTransfer = true
  end
  local function hdmaInit()
    for c = 0, 7 do
      local ch = dma[c]
      ch.active = floor(io.hdmaen / 2 ^ c) % 2 == 1
      if ch.active then ch.a2a = ch.a1t; hdmaLoad(ch) end
    end
  end
  local function hdmaRun()
    if io.hdmaen == 0 then return end
    for c = 0, 7 do
      local ch = dma[c]
      if ch.active and floor(io.hdmaen / 2 ^ c) % 2 == 1 then
        if ch.doTransfer then
          local pat = PATTERN[ch.ctl % 8]
          local indirect = ch.ctl % 128 >= 64
          for k = 1, #pat do
            local b = 0x2100 + (ch.bbad + pat[k]) % 256
            local v
            if indirect then v = busRead(ch.dasb * 65536 + ch.das); ch.das = (ch.das + 1) % 65536
            else v = busRead(ch.a1b * 65536 + ch.a2a); ch.a2a = (ch.a2a + 1) % 65536 end
            ioWrite(b, v)
          end
        end
        ch.ntrl = ch.ntrl - 1
        ch.doTransfer = ch.ntrl % 256 >= 128
        if ch.ntrl % 128 == 0 then hdmaLoad(ch) end
      end
    end
  end

  -- ------------------------------------------------------------ I/O registers
  local function readJoy(port)
    local s = io.joyShift[port]
    local bitv = floor(s / 32768) % 2
    io.joyShift[port] = (s * 2) % 65536 + 1
    return bitv
  end
  function ioRead(a)
    local r = a % 65536
    if r >= 0x2134 and r <= 0x213F then
      if r == 0x2137 then io.ophct = hpos(); io.opvct = lineIdx; return 0 end
      if r == 0x213C then io.hflip = not io.hflip; return io.hflip and (io.ophct or 0) % 256 or floor((io.ophct or 0) / 256) end
      if r == 0x213D then io.vflip = not io.vflip; return io.vflip and (io.opvct or 0) % 256 or floor((io.opvct or 0) / 256) end
      if r == 0x213F then io.hflip, io.vflip = false, false; return info.pal and 0x13 or 0x03 end -- bit 4: 50 Hz console
      return ppu.read(r - 0x2100)
    elseif r >= 0x2140 and r <= 0x217F then
      spcCatchUp(cpu.T.now)
      return apu.toCpu[(r - 0x2140) % 4]
    elseif r == 0x2180 then
      local v = wram[io.wmadd]; io.wmadd = (io.wmadd + 1) % 131072; return v
    elseif r == 0x4016 then return readJoy(1) + 0x40
    elseif r == 0x4017 then return readJoy(2) + 0x1C + 0x40
    -- unused bits read back the last value on the data bus ("open bus"); with absolute addressing
    -- that's the register's high address byte ($42), which games' BIT $4210 polling relies on (V flag)
    elseif r == 0x4210 then local v = io.rdnmi + 0x42; io.rdnmi = 0; return v
    elseif r == 0x4211 then local v = (io.timeup and 0x80 or 0) + 0x42; io.timeup = false; return v
    elseif r == 0x4212 then
      local v = 0
      local vEnd = ppu.lines()
      if lineIdx > vEnd then v = v + 128 end
      local h = hpos()
      if h >= 274 or h < 1 then v = v + 64 end
      if lineIdx > vEnd and lineIdx <= vEnd + 3 and io.nmitimen % 2 == 1 then v = v + 1 end
      return v + 0x02
    elseif r == 0x4213 then return io.wrio
    elseif r == 0x4214 then return io.rddiv % 256 elseif r == 0x4215 then return floor(io.rddiv / 256)
    elseif r == 0x4216 then return io.rdmpy % 256 elseif r == 0x4217 then return floor(io.rdmpy / 256)
    elseif r >= 0x4218 and r <= 0x421F then
      local k = r - 0x4218
      local pad = floor(k / 2) + 1
      local v = (pad <= 2) and io.autoJoy[pad] or 0
      return (k % 2 == 0) and v % 256 or floor(v / 256)
    elseif r >= 0x4300 and r <= 0x437F then
      local ch = dma[floor((r - 0x4300) / 16)]
      local k = r % 16
      if k == 0 then return ch.ctl elseif k == 1 then return ch.bbad
      elseif k == 2 then return ch.a1t % 256 elseif k == 3 then return floor(ch.a1t / 256)
      elseif k == 4 then return ch.a1b elseif k == 5 then return ch.das % 256
      elseif k == 6 then return floor(ch.das / 256) elseif k == 7 then return ch.dasb
      elseif k == 8 then return ch.a2a % 256 elseif k == 9 then return floor(ch.a2a / 256)
      elseif k == 10 then return ch.ntrl % 256 end
      return ch.unused
    end
    return floor(r / 256) -- open bus approximation
  end
  function ioWrite(a, v)
    local r = a % 65536
    if r >= 0x2100 and r <= 0x2133 then ppu.write(r - 0x2100, v)
    elseif r >= 0x2140 and r <= 0x217F then
      spcCatchUp(cpu.T.now)
      apu.toSpc[(r - 0x2140) % 4] = v
    elseif r == 0x2180 then wram[io.wmadd] = v; io.wmadd = (io.wmadd + 1) % 131072
    elseif r == 0x2181 then io.wmadd = io.wmadd - io.wmadd % 256 + v
    elseif r == 0x2182 then io.wmadd = floor(io.wmadd / 65536) * 65536 + v * 256 + io.wmadd % 256
    elseif r == 0x2183 then io.wmadd = (v % 2) * 65536 + io.wmadd % 65536
    elseif r == 0x4016 then
      local l = v % 2
      if l == 1 or io.joyLatch == 1 then io.joyShift[1], io.joyShift[2] = buttons[1], buttons[2] end
      io.joyLatch = l
    elseif r == 0x4200 then
      local was = io.nmitimen
      io.nmitimen = v
      if v >= 128 and was < 128 and io.rdnmi >= 128 then cpu.nmiPending = true end
      if floor(v / 16) % 4 == 0 then io.timeup = false end
    elseif r == 0x4201 then io.wrio = v
    elseif r == 0x4202 then io.wrmpya = v
    elseif r == 0x4203 then io.rdmpy = io.wrmpya * v; io.rddiv = v
    elseif r == 0x4204 then io.wrdiv = io.wrdiv - io.wrdiv % 256 + v
    elseif r == 0x4205 then io.wrdiv = io.wrdiv % 256 + v * 256
    elseif r == 0x4206 then
      if v == 0 then io.rddiv = 0xFFFF; io.rdmpy = io.wrdiv
      else io.rddiv = floor(io.wrdiv / v); io.rdmpy = io.wrdiv % v end
    elseif r == 0x4207 then io.htime = io.htime - io.htime % 256 + v
    elseif r == 0x4208 then io.htime = io.htime % 256 + (v % 2) * 256
    elseif r == 0x4209 then io.vtime = io.vtime - io.vtime % 256 + v
    elseif r == 0x420A then io.vtime = io.vtime % 256 + (v % 2) * 256
    elseif r == 0x420B then runDMA(v)
    elseif r == 0x420C then io.hdmaen = v
    elseif r == 0x420D then io.memsel = v
    elseif r >= 0x4300 and r <= 0x437F then
      local ch = dma[floor((r - 0x4300) / 16)]
      local k = r % 16
      if k == 0 then ch.ctl = v elseif k == 1 then ch.bbad = v
      elseif k == 2 then ch.a1t = ch.a1t - ch.a1t % 256 + v elseif k == 3 then ch.a1t = ch.a1t % 256 + v * 256
      elseif k == 4 then ch.a1b = v elseif k == 5 then ch.das = ch.das - ch.das % 256 + v
      elseif k == 6 then ch.das = ch.das % 256 + v * 256 elseif k == 7 then ch.dasb = v
      elseif k == 8 then ch.a2a = ch.a2a - ch.a2a % 256 + v elseif k == 9 then ch.a2a = ch.a2a % 256 + v * 256
      elseif k == 10 then ch.ntrl = v else ch.unused = v end
    end
  end

  -- ------------------------------------------------------------ CPU bus
  local codePage
  -- counts for the CPUs' idle-loop skipping: every write, and every read whose value or side
  -- effect depends on time or changes state ($2137-$21FF ports, joypad serial, $4212 status)
  local idleBus = { writes = 0, volatile = 0 }
  function busRead(a)
    local r = a % 8192
    local idx = (a - r) / 8192
    local t = pageT[idx]
    if t then return t[pageO[idx] + r] end
    t = romPage(idx)
    if t then return t[pageO[idx] + r] end
    local bank = floor(a / 65536) % 128
    if bank <= 0x3F and r < 8192 and idx % 8 >= 1 and idx % 8 <= 2 then
      local io_ = a % 65536
      if (io_ >= 0x2137 and io_ <= 0x21FF) or io_ == 0x4016 or io_ == 0x4017 or io_ == 0x4212 then
        idleBus.volatile = idleBus.volatile + 1
      end
      return ioRead(a)
    end
    return floor((a % 65536) / 256)
  end
  function busWrite(a, v)
    idleBus.writes = idleBus.writes + 1
    local r = a % 8192
    local idx = (a - r) / 8192
    local t = pageT[idx]
    if t then
      if pageW[idx] then
        local o = pageO[idx] + r
        t[o] = v
        if t == wram then
          local pg = floor(a / 256)
          if codePage[pg] then cpu.invalidate(pg) end
          if o < 8192 then -- low WRAM is mirrored in banks $00-$3F and $7E
            local p2 = floor((0x7E0000 + o) / 256)
            if p2 ~= pg and codePage[p2] then cpu.invalidate(p2) end
            local p3 = floor(o / 256)
            if p3 ~= pg and codePage[p3] then cpu.invalidate(p3) end
          end
        elseif t == sram then
          snes.sramDirty = true
        end
      end
      return
    end
    if romOff[idx] then return end
    local bank = floor(a / 65536) % 128
    if bank <= 0x3F and idx % 8 >= 1 and idx % 8 <= 2 then ioWrite(a, v) end
  end
  local function isRAM(a)
    local idx = floor(a / 8192)
    return pageT[idx] == wram or pageT[idx] == sram
  end
  cpu = FA.New65816(busRead, busWrite, busRead, { maxLen = rom.maxLen or 48, isRAM = isRAM, idleBus = idleBus })
  codePage = cpu.codePage
  snes.cpu = cpu
  snes.read, snes.write = busRead, busWrite
  cpu.irqLine = function() return io.timeup end
  cpu.reset()

  -- ------------------------------------------------------------ frame loop
  local lineTarget = 0
  local function runTo(t)
    local st = cpu.st
    if t > st.cyc then cpu.run(t - st.cyc) end
  end
  local function runLine(line)
    lineIdx = line
    lineStart = lineTarget
    local budget = CPL
    local endT = lineTarget + budget
    local nm = io.nmitimen
    local vIrq, hIrq = floor(nm / 32) % 2 == 1, floor(nm / 16) % 2 == 1
    if vIrq and not hIrq and line == io.vtime then io.timeup = true end
    if hIrq and (not vIrq or line == io.vtime) and io.htime < 340 then
      local ht = lineTarget + io.htime * budget / 340
      runTo(ht)
      io.timeup = true
    end
    runTo(endT)
    lineTarget = endT
  end

  function snes.frame(render)
    local st = cpu.st
    frameStart = lineTarget
    spcBase = spc.cycles()
    io.rdnmi = 0
    hdmaInit()
    runLine(0)
    hdmaRun()
    local vEnd = ppu.lines()
    for line = 1, vEnd do
      if render ~= false then ppu.renderLine(line) end
      runLine(line)
      hdmaRun()
    end
    -- vertical blank
    io.rdnmi = 0x80
    if io.nmitimen >= 128 then cpu.nmiPending = true end
    ppu.vblank()
    if io.nmitimen % 2 == 1 then
      for p = 1, 2 do
        local b = buttons[p]
        io.autoJoy[p] = b
        io.joyShift[p] = 0xFFFF
      end
    end
    for line = vEnd + 1, LINES - 1 do runLine(line) end
    spcCatchUp(lineTarget)
    timers()
  end
  function snes.reset()
    cpu.reset()
    hleEnter()
    spc.setState({ 0, 0, 0, 0xEF, 0xFFC0, 0, spc.cycles(), false })
  end

  -- ------------------------------------------------------------ save states
  local function copy(t, n) local c = {} for i = 0, n - 1 do c[i] = t[i] end return c end
  local function deep(x)
    if type(x) ~= "table" then return x end
    local c = {}
    for k, v in pairs(x) do c[k] = deep(v) end
    return c
  end
  function snes.getState()
    local cst = {}
    for k, v in pairs(cpu.st) do cst[k] = v end
    return {
      cpu = cst, wram = copy(wram, 131072), sram = copy(sram, math.max(sramSize, 1)), ppu = ppu.getState(),
      io = deep(io), dma = deep(dma), aram = copy(aram, 65536), dsp = copy(dsp, 128), apu = deep(apu),
      spc = spc.getState(), lineTarget = lineTarget,
    }
  end
  function snes.setState(s)
    for k, v in pairs(s.cpu) do cpu.st[k] = v end
    for i = 0, 131071 do wram[i] = s.wram[i] end
    for i = 0, math.max(sramSize, 1) - 1 do sram[i] = s.sram[i] or 0 end
    ppu.setState(s.ppu)
    for k, v in pairs(s.io) do io[k] = deep(v) end
    for c = 0, 7 do for k, v in pairs(s.dma[c]) do dma[c][k] = v end end
    for i = 0, 65535 do aram[i] = s.aram[i] end
    bumpAll()
    for i = 0, 127 do dsp[i] = s.dsp[i] end
    for k, v in pairs(s.apu) do apu[k] = deep(v) end
    spc.setState(s.spc)
    lineTarget = s.lineTarget
    cpu.flush()
  end
  -- shared interface with the NES machine
  snes.fb, snes.dirty = ppu.fb, ppu.dirty
  function snes.height() return ppu.lines() end
  return snes
end
