-- ForeverArcade PPU: scanline renderer (loopy scrolling, sprites, sprite 0 hit, left clipping).
-- Output: ppu.fb[0..61439] holds NES colour indices (0-63); ppu.dirty[strip] marks changed
-- 8-pixel strips (strip = y * 32 + floor(x / 8)) so the WoW frontend only redraws what changed.
local _, FA = ...
local floor = math.floor

-- BITS[b][k] = bit (7-k) of b, so k = 0 is the leftmost pixel.
local BITS = {}
for b = 0, 255 do
  local t = {}
  for k = 0, 7 do t[k] = floor(b / 2 ^ (7 - k)) % 2 end
  BITS[b] = t
end
FA.BITS = BITS

function FA.NewPPU(mapper)
  local ppu = {}
  local chr, chrOff = mapper.chr, mapper.chrOff
  local ntA, ntB, ntC, ntD = {}, {}, {}, {}
  for i = 0, 1023 do ntA[i] = 0; ntB[i] = 0; ntC[i] = 0; ntD[i] = 0 end
  -- Nametable slots: each of the four 1 KB windows at $2000-$2FFF points into a table with an
  -- offset, so mappers can use CIRAM, extra RAM, fill tables or CHR-ROM as nametables.
  local ntT = { [0] = ntA, ntB, ntA, ntB }
  local ntO = { [0] = 0, 0, 0, 0 }
  local ntW = { [0] = true, true, true, true }
  ppu.ntT, ppu.ntO = ntT, ntO
  ppu.ciram = { [0] = ntA, ntB }
  local pal, oam = {}, {}
  for i = 0, 31 do pal[i] = 0x0F end
  for i = 0, 255 do oam[i] = 0 end
  local ctrl, mask = 0, 0
  local vbl, s0, ovf = 0, 0, 0
  local v, t, fx, w = 0, 0, 0, 0
  local readBuf, oamAddr, latch = 0, 0, 0
  local fb, dirty = {}, {}
  local a12 = 0
  local inVblank = true
  -- MMC3 counts rising edges of PPU address line A12. During rendering the NES glue clocks
  -- it once per scanline; outside rendering, CPU-driven $2006/$2007 accesses can toggle it.
  local function checkA12(addr)
    local nb = floor(addr / 4096) % 2
    if nb == 1 and a12 == 0 and ppu.a12Rise and (inVblank or mask % 32 < 8) then ppu.a12Rise() end
    a12 = nb
  end
  for i = 0, 61439 do fb[i] = -1 end
  for i = 0, 7679 do dirty[i] = true end
  ppu.fb, ppu.dirty, ppu.oam, ppu.pal = fb, dirty, oam, pal
  ppu.nmiOut = nil -- set by NES: function called when an NMI should fire

  function ppu.setMirroring(m)
    if m == 0 then ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntA, ntA, ntA
    elseif m == 1 then ntT[0], ntT[1], ntT[2], ntT[3] = ntB, ntB, ntB, ntB
    elseif m == 2 then ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntB, ntA, ntB -- vertical
    elseif m == 3 then ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntA, ntB, ntB -- horizontal
    else ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntB, ntC, ntD end         -- four-screen
    for i = 0, 3 do ntO[i] = 0; ntW[i] = true end
  end
  -- Point one nametable window at any table (used by MMC5, Namco 163, Sunsoft-4, TxSROM...)
  function ppu.setNT(slot, tbl, off, writable)
    ntT[slot], ntO[slot], ntW[slot] = tbl, off or 0, writable ~= false
  end

  local function palIndex(a)
    local p = a % 32
    if p >= 16 and p % 4 == 0 then p = p - 16 end
    return p
  end

  local function vramRead(a)
    a = a % 16384
    if a < 0x2000 then
      local io = mapper.ioOff or chrOff
      return chr[io[(a - a % 1024) / 1024] + a % 1024] or 0
    elseif a < 0x3F00 then
      local n = (a - 0x2000) % 4096
      local s = (n - n % 1024) / 1024
      return ntT[s][ntO[s] + n % 1024] or 0
    end
    return pal[palIndex(a)]
  end
  local function vramWrite(a, val)
    a = a % 16384
    if a < 0x2000 then
      if mapper.chrWrite then mapper.chrWrite(a, val)
      elseif mapper.chrWritable then
        local io = mapper.ioOff or chrOff
        chr[io[(a - a % 1024) / 1024] + a % 1024] = val
      end
    elseif a < 0x3F00 then
      local n = (a - 0x2000) % 4096
      local s = (n - n % 1024) / 1024
      if ntW[s] then ntT[s][ntO[s] + n % 1024] = val end
    else
      pal[palIndex(a)] = val % 64
    end
  end

  function ppu.readReg(r)
    if r == 2 then
      local s = vbl * 128 + s0 * 64 + ovf * 32 + latch % 32
      vbl = 0; w = 0
      latch = s
      return s
    elseif r == 4 then
      latch = oam[oamAddr]
      return latch
    elseif r == 7 then
      local a = v % 16384
      checkA12(a)
      local val
      if a < 0x3F00 then
        val = readBuf; readBuf = vramRead(a)
      else
        val = pal[palIndex(a)]; readBuf = vramRead(a - 0x1000)
      end
      v = (v + ((ctrl % 8 >= 4) and 32 or 1)) % 32768
      checkA12(v)
      latch = val
      return val
    end
    return latch
  end

  function ppu.writeReg(r, val)
    latch = val
    if r == 0 then
      local wasNmi = ctrl >= 128
      ctrl = val
      if mapper.ppuCtrl then mapper.ppuCtrl(val) end
      t = t - (floor(t / 1024) % 4) * 1024 + (val % 4) * 1024
      if not wasNmi and val >= 128 and vbl == 1 and ppu.nmiOut then ppu.nmiOut() end
    elseif r == 1 then
      mask = val
    elseif r == 3 then
      oamAddr = val
    elseif r == 4 then
      oam[oamAddr] = val; oamAddr = (oamAddr + 1) % 256
    elseif r == 5 then
      if w == 0 then
        t = t - t % 32 + (val - val % 8) / 8
        fx = val % 8; w = 1
      else
        t = t % 32 + (floor(t / 1024) % 4) * 1024 + ((val - val % 8) / 8) * 32 + (val % 8) * 4096
        w = 0
      end
    elseif r == 6 then
      if w == 0 then
        t = (val % 64) * 256 + t % 256; w = 1
      else
        t = t - t % 256 + val; v = t; w = 0
        checkA12(v)
      end
    elseif r == 7 then
      checkA12(v)
      vramWrite(v, val)
      v = (v + ((ctrl % 8 >= 4) and 32 or 1)) % 32768
      checkA12(v)
    end
  end

  function ppu.oamDMA(src) -- src: table of 256 bytes (0-based)
    for i = 0, 255 do oam[(oamAddr + i) % 256] = src[i] end
  end

  function ppu.renderingEnabled() return mask % 32 >= 8 end
  function ppu.setVBlank()
    inVblank = true
    vbl = 1
    if ctrl >= 128 and ppu.nmiOut then ppu.nmiOut() end
  end
  function ppu.clearFlags() vbl, s0, ovf = 0, 0, 0; inVblank = false end
  function ppu.preRender() if mask % 32 >= 8 then v = t end end

  local bgLine, spLine, spPri, spZero = {}, {}, {}, {}
  for i = 0, 255 do bgLine[i] = 0; spLine[i] = 0; spPri[i] = 0; spZero[i] = false end
  local selected = {}

  -- Writes one finished scanline (palette indices in `line`) into fb with diffing.
  local function commit(y, line)
    local base = y * 256
    local gray = (mask % 2 == 1)
    for s = 0, 31 do
      local changed = false
      local x0 = s * 8
      for k = x0, x0 + 7 do
        local c = pal[line[k]]
        if gray then c = c - c % 16 end
        local i = base + k
        if fb[i] ~= c then fb[i] = c; changed = true end
      end
      if changed then dirty[y * 32 + s] = true end
    end
  end

  local outLine = {}
  for i = 0, 255 do outLine[i] = 0 end

  function ppu.blankLine(y)
    for i = 0, 255 do outLine[i] = 0 end
    commit(y, outLine)
  end

  function ppu.renderLine(y)
    local showBg = mask % 16 >= 8
    local showSp = mask % 32 >= 16
    local clipBg = mask % 4 < 2
    local clipSp = mask % 8 < 4

    -- Background
    if showBg then
      local cx = v % 32
      local cy = floor(v / 32) % 32
      local nt = floor(v / 1024) % 4
      local fy = floor(v / 4096) % 8
      local bgBase = (ctrl % 32 >= 16) and 0x1000 or 0
      local x = -fx
      local attrRow = 960 + (cy - cy % 4) / 4 * 8
      local vShift = (floor(cy / 2) % 2) * 4
      local bgOff = mapper.bgOff or chrOff
      local exAttr = mapper.exAttr
      local latch = mapper.latch
      for _ = 0, 32 do
        local tbl, o = ntT[nt], ntO[nt]
        local tile = tbl[o + cy * 32 + cx] or 0
        local hi4, lo, hb
        if exAttr then
          -- MMC5 extended attributes: per-tile palette and 4 KB CHR bank from ExRAM
          local e = exAttr[cy * 32 + cx]
          hi4 = floor(e / 64) * 4
          local base = (((e % 64) + mapper.exUpper * 64) * 4096) % mapper.chrSize + tile * 16 + fy
          lo = BITS[chr[base]]
          hb = BITS[chr[base + 8]]
        else
          local attr = tbl[o + attrRow + (cx - cx % 4) / 4] or 0
          local shift = vShift + (floor(cx / 2) % 2) * 2
          hi4 = (floor(attr / 2 ^ shift) % 4) * 4
          local a = bgBase + tile * 16 + fy
          local bank = bgOff[(a - a % 1024) / 1024]
          lo = BITS[chr[bank + a % 1024]]
          hb = BITS[chr[bank + (a + 8) % 1024]]
          if latch and (tile == 0xFD or tile == 0xFE) then latch(a + 8) end
        end
        for k = 0, 7 do
          local px = x + k
          if px >= 0 and px < 256 then
            local p = lo[k] + 2 * hb[k]
            bgLine[px] = (p == 0) and 0 or (hi4 + p)
          end
        end
        x = x + 8
        cx = cx + 1
        if cx == 32 then cx = 0; nt = nt + ((nt % 2 == 0) and 1 or -1) end
      end
      if clipBg then for i = 0, 7 do bgLine[i] = 0 end end
    else
      for i = 0, 255 do bgLine[i] = 0 end
    end

    -- Sprites
    for i = 0, 255 do spLine[i] = 0 end
    local anySprite = false
    if showSp then
      local tall = ctrl % 64 >= 32
      local h = tall and 16 or 8
      local n = 0
      for i = 0, 63 do
        local row = y - (oam[i * 4] + 1)
        if row >= 0 and row < h then
          if n < 8 then n = n + 1; selected[n] = i
          else ovf = 1; break end
        end
      end
      local spBase = (ctrl % 16 >= 8) and 0x1000 or 0
      local spOff = mapper.spOff or chrOff
      local latch = mapper.latch
      for j = n, 1, -1 do
        local i = selected[j]
        local o = i * 4
        local sy, tile, at, sx = oam[o], oam[o + 1], oam[o + 2], oam[o + 3]
        local row = y - (sy + 1)
        local flipV, flipH = at >= 128, at % 128 >= 64
        if flipV then row = h - 1 - row end
        local a
        if tall then
          local tbl = (tile % 2) * 0x1000
          local tt = tile - tile % 2
          if row >= 8 then tt = tt + 1; row = row - 8 end
          a = tbl + tt * 16 + row
        else
          a = spBase + tile * 16 + row
        end
        local bank = spOff[(a - a % 1024) / 1024]
        local lo = BITS[chr[bank + a % 1024]]
        local hb = BITS[chr[bank + (a + 8) % 1024]]
        if latch then local tt = (a % 4096 - a % 16) / 16; if tt == 0xFD or tt == 0xFE then latch(a + 8) end end
        local palBase = 16 + (at % 4) * 4
        local behind = at % 64 >= 32
        for k = 0, 7 do
          local kk = flipH and (7 - k) or k
          local p = lo[kk] + 2 * hb[kk]
          local px = sx + k
          if p ~= 0 and px < 256 and not (clipSp and px < 8) then
            spLine[px] = palBase + p
            spPri[px] = behind and 1 or 0
            spZero[px] = (i == 0)
            anySprite = true
            if i == 0 and showBg and bgLine[px] ~= 0 and px ~= 255 then s0 = 1 end
          end
        end
      end
    end

    -- Compose
    if anySprite then
      for i = 0, 255 do
        local sp = spLine[i]
        local bg = bgLine[i]
        if sp ~= 0 and (spPri[i] == 0 or bg == 0) then outLine[i] = sp else outLine[i] = bg end
      end
      commit(y, outLine)
    else
      commit(y, bgLine)
    end

    -- Advance v: increment Y (end of line), then copy horizontal bits from t (dot 257)
    if mask % 32 >= 8 then
      local fyv = floor(v / 4096) % 8
      if fyv < 7 then
        v = v + 4096
      else
        v = v % 4096
        local cy = floor(v / 32) % 32
        if cy == 29 then
          v = v - cy * 32
          v = (floor(v / 2048) % 2 == 1) and (v - 2048) or (v + 2048)
        elseif cy == 31 then
          v = v - cy * 32
        else
          v = v + 32
        end
      end
      -- horizontal copy: coarse X (bits 0-4) and nametable X (bit 10)
      local keep = v - v % 32 - (floor(v / 1024) % 2) * 1024
      v = keep + t % 32 + (floor(t / 1024) % 2) * 1024
    end
  end

  function ppu.getState()
    local s = { ctrl, mask, vbl, s0, ovf, v, t, fx, w, readBuf, oamAddr, latch }
    local function copy(src, n) local c = {} for i = 0, n - 1 do c[i] = src[i] end return c end
    return { regs = s, ntA = copy(ntA, 1024), ntB = copy(ntB, 1024), ntC = copy(ntC, 1024),
             ntD = copy(ntD, 1024), pal = copy(pal, 32), oam = copy(oam, 256) }
  end
  function ppu.setState(st)
    local s = st.regs
    ctrl, mask, vbl, s0, ovf, v, t, fx, w, readBuf, oamAddr, latch =
      s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8], s[9], s[10], s[11], s[12]
    for i = 0, 1023 do ntA[i] = st.ntA[i]; ntB[i] = st.ntB[i]; ntC[i] = st.ntC[i]; ntD[i] = st.ntD[i] end
    for i = 0, 31 do pal[i] = st.pal[i] end
    for i = 0, 255 do oam[i] = st.oam[i] end
    for i = 0, 7679 do dirty[i] = true end
    for i = 0, 61439 do fb[i] = -1 end
  end
  function ppu.invalidate()
    for i = 0, 7679 do dirty[i] = true end
    for i = 0, 61439 do fb[i] = -1 end
  end

  return ppu
end
