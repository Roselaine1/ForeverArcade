-- ForeverArcade PPU: scanline renderer (loopy scrolling, sprites, sprite 0 hit, left clipping).
-- Output: ppu.fb[0..61439] holds NES colour indices (0-63); ppu.dirty[strip] marks changed
-- 8-pixel strips (strip = y * 32 + floor(x / 8)) and ppu.dirtyRow[y] the rows that have any, so
-- the WoW frontend only looks at what changed.
-- Speed: a line whose inputs (scroll, control bits, the nametable rows and attributes it reads,
-- CHR banks and CHR-RAM, palette, and the sprites on it) are the same as last frame is not
-- redrawn at all; its sprite-0 result is replayed. Sprites are bucketed by line when OAM changes.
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
  local fb, dirty, dirtyRow = {}, {}, {}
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
  for i = 0, 239 do dirtyRow[i] = true end
  ppu.fb, ppu.dirty, ppu.dirtyRow, ppu.oam, ppu.pal = fb, dirty, dirtyRow, oam, pal

  -- change tracking for the line cache: per-row versions of each CIRAM nametable (row 30 = the
  -- attribute bytes), palette / CHR-RAM / mapping versions, per-sprite versions
  local rowVer = {}
  for _, tb in ipairs({ ntA, ntB, ntC, ntD }) do
    local rv = {}
    for r = 0, 31 do rv[r] = 0 end
    rowVer[tb] = rv
  end
  local palVer, chrVer, mapVer = 0, 0, 0
  -- decoded tile rows: ROWS[chrIndex * 8 + palSel] = { [0..7] = palette index or 0 } where palSel
  -- 0-3 are background palettes and 4-7 sprite palettes. CHR-RAM writes drop the rows they touch.
  local ROWS = {}
  local function makeRow(ci, base)
    local lo, hb = BITS[chr[ci] or 0], BITS[chr[ci + 8] or 0]
    local r = {}
    for k = 0, 7 do
      local p = lo[k] + 2 * hb[k]
      r[k] = (p == 0) and 0 or (base + p)
    end
    return r
  end
  local sprVer, oamVer = {}, 0
  for i = 0, 63 do sprVer[i] = 0 end
  local lineA, lineB, lineC, lineD = {}, {}, {}, {}   -- signatures of the last full render per line
  local lineS0 = {}
  local lineSp = {}                                     -- [y] = { n, i1, ver1, i2, ver2, ... }
  for y = 0, 239 do lineSp[y] = { n = 0 } end
  local function forgetLines() for y = 0, 239 do lineA[y] = nil end end
  ppu.stats = { drawn = 0, cached = 0 }
  ppu.nmiOut = nil -- set by NES: function called when an NMI should fire

  function ppu.setMirroring(m)
    if m == 0 then ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntA, ntA, ntA
    elseif m == 1 then ntT[0], ntT[1], ntT[2], ntT[3] = ntB, ntB, ntB, ntB
    elseif m == 2 then ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntB, ntA, ntB -- vertical
    elseif m == 3 then ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntA, ntB, ntB -- horizontal
    else ntT[0], ntT[1], ntT[2], ntT[3] = ntA, ntB, ntC, ntD end         -- four-screen
    for i = 0, 3 do ntO[i] = 0; ntW[i] = true end
    mapVer = mapVer + 1
  end
  -- Point one nametable window at any table (used by MMC5, Namco 163, Sunsoft-4, TxSROM...)
  function ppu.setNT(slot, tbl, off, writable)
    ntT[slot], ntO[slot], ntW[slot] = tbl, off or 0, writable ~= false
    mapVer = mapVer + 1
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
      chrVer = chrVer + 1
      if mapper.chrWrite then mapper.chrWrite(a, val); ROWS = {}
      elseif mapper.chrWritable then
        local io = mapper.ioOff or chrOff
        local ci = io[(a - a % 1024) / 1024] + a % 1024
        if chr[ci] ~= val then
          chr[ci] = val
          local r0 = (a % 16 < 8) and ci or ci - 8
          for k = r0 * 8, r0 * 8 + 7 do ROWS[k] = nil end
        end
      end
    elseif a < 0x3F00 then
      local n = (a - 0x2000) % 4096
      local s = (n - n % 1024) / 1024
      if ntW[s] then
        local tb, o = ntT[s], ntO[s] + n % 1024
        if tb[o] ~= val then
          tb[o] = val
          local rv = rowVer[tb]
          if rv then
            local r = (o % 1024 - o % 32) / 32
            if r > 30 then r = 30 end
            rv[r] = rv[r] + 1
          else mapVer = mapVer + 1 end
        end
      end
    else
      local pi = palIndex(a)
      if pal[pi] ~= val % 64 then pal[pi] = val % 64; palVer = palVer + 1 end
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
      if oam[oamAddr] ~= val then
        oam[oamAddr] = val; oamVer = oamVer + 1
        local si = (oamAddr - oamAddr % 4) / 4
        sprVer[si] = sprVer[si] + 1
      end
      oamAddr = (oamAddr + 1) % 256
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
    for i = 0, 255 do
      local a = (oamAddr + i) % 256
      local val = src[i]
      if oam[a] ~= val then
        oam[a] = val; oamVer = oamVer + 1
        local si = (a - a % 4) / 4
        sprVer[si] = sprVer[si] + 1
      end
    end
  end

  function ppu.renderingEnabled() return mask % 32 >= 8 end
  function ppu.setVBlank()
    inVblank = true
    vbl = 1
    if ctrl >= 128 and ppu.nmiOut then ppu.nmiOut() end
  end
  function ppu.clearFlags() vbl, s0, ovf = 0, 0, 0; inVblank = false end
  function ppu.preRender() if mask % 32 >= 8 then v = t end end

  local bgLine, spLine, spPri = {}, {}, {}
  for i = 0, 255 do bgLine[i] = 0; spLine[i] = 0; spPri[i] = 0 end
  local spDirty, spMin, spMax = false, 0, 255
  local selected = {}

  -- Writes one finished scanline (palette indices in `line`) into fb with diffing.
  local grayPal = {}
  local function commit(y, line)
    local base = y * 256
    local pm = pal
    if mask % 2 == 1 then
      for i = 0, 31 do local c = pal[i]; grayPal[i] = c - c % 16 end
      pm = grayPal
    end
    local any = false
    local d = y * 32
    for x0 = 0, 248, 8 do
      local i = base + x0
      local c0, c1, c2, c3 = pm[line[x0]], pm[line[x0 + 1]], pm[line[x0 + 2]], pm[line[x0 + 3]]
      local c4, c5, c6, c7 = pm[line[x0 + 4]], pm[line[x0 + 5]], pm[line[x0 + 6]], pm[line[x0 + 7]]
      if fb[i] ~= c0 or fb[i + 1] ~= c1 or fb[i + 2] ~= c2 or fb[i + 3] ~= c3 or
         fb[i + 4] ~= c4 or fb[i + 5] ~= c5 or fb[i + 6] ~= c6 or fb[i + 7] ~= c7 then
        fb[i], fb[i + 1], fb[i + 2], fb[i + 3] = c0, c1, c2, c3
        fb[i + 4], fb[i + 5], fb[i + 6], fb[i + 7] = c4, c5, c6, c7
        dirty[d + x0 / 8] = true
        any = true
      end
    end
    if any then dirtyRow[y] = true end
  end

  -- sprites by line, rebuilt when OAM or the sprite height changes
  local bucket = {}
  for y = 0, 239 do bucket[y] = { n = 0 } end
  local bucketVer, bucketTall = -1, nil
  local function buildBuckets(tall)
    for y = 0, 239 do bucket[y].n = 0 end
    local h = tall and 16 or 8
    for i = 0, 63 do
      local top = oam[i * 4] + 1
      for y = top, top + h - 1 do
        if y <= 239 then
          local b = bucket[y]
          local n = b.n + 1
          b[n] = i; b.n = n
        end
      end
    end
    bucketVer, bucketTall = oamVer, tall
  end

  local outLine = {}
  for i = 0, 255 do outLine[i] = 0 end

  function ppu.blankLine(y)
    for i = 0, 255 do outLine[i] = 0 end
    commit(y, outLine)
    lineA[y] = nil
  end

  local function advanceV()
    if mask % 32 < 8 then return end
    -- increment Y (end of line), then copy horizontal bits from t (dot 257)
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

  -- render: false = frame skip (only sprite 0 / overflow matter; lines may be left stale)
  function ppu.renderLine(y, render)
    local showBg = mask % 16 >= 8
    local showSp = mask % 32 >= 16
    local clipBg = mask % 4 < 2
    local clipSp = mask % 8 < 4
    local tall = ctrl % 64 >= 32
    if bucketVer ~= oamVer or bucketTall ~= tall then buildBuckets(tall) end
    local bk = bucket[y]
    if showSp and bk.n > 8 then ovf = 1 end

    -- line cache: same inputs as last frame -> keep last frame's pixels
    local sA, sB, sC, sD
    if not (ppu.noCache or mapper.latch or mapper.bgOff or mapper.spOff or mapper.exAttr or mapper.ioOff) then
      local cy = floor(v / 32) % 32
      local nt = floor(v / 1024) % 4
      local t1, t2 = ntT[nt], ntT[(nt % 2 == 0) and nt + 1 or nt - 1]
      local r1, r2 = rowVer[t1], rowVer[t2]
      if r1 and r2 and ntO[nt] == 0 and ntO[(nt % 2 == 0) and nt + 1 or nt - 1] == 0 then
        sA = v + fx * 32768 + (ctrl % 64 - ctrl % 8) * 32768 + mask * 2097152
        sB = r1[cy] + r1[30] + (r2[cy] + r2[30]) * 3 + palVer * 7 + chrVer * 11 + mapVer * 13
        sC = (chrOff[0] + chrOff[1] * 1024 + chrOff[2] * 1048576 + chrOff[3] * 1073741824) / 1024
        sD = (chrOff[4] + chrOff[5] * 1024 + chrOff[6] * 1048576 + chrOff[7] * 1073741824) / 1024
        if lineA[y] == sA and lineB[y] == sB and lineC[y] == sC and lineD[y] == sD then
          local ls = lineSp[y]
          local n = showSp and (bk.n > 8 and 8 or bk.n) or 0
          local same = ls.n == n
          if same then
            for j = 1, n do
              local i = bk[j]
              if ls[2 * j - 1] ~= i or ls[2 * j] ~= sprVer[i] then same = false; break end
            end
          end
          if same then
            if lineS0[y] then s0 = 1 end
            ppu.stats.cached = ppu.stats.cached + 1
            advanceV()
            return
          end
        end
      end
    end
    -- frame skip: no pixels needed unless sprite 0 is on this line (games time splits on it)
    if render == false and not (showSp and showBg and s0 == 0 and bk.n > 0 and bk[1] == 0) then
      lineA[y] = nil
      advanceV()
      return
    end
    ppu.stats.drawn = ppu.stats.drawn + 1
    local hit0 = false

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
      if not exAttr and not latch then
        -- common case: whole decoded rows from the cache, fully visible tiles copied unchecked
        local rowOff = cy * 32
        for _ = 0, 32 do
          local tbl, o = ntT[nt], ntO[nt]
          local tile = tbl[o + rowOff + cx] or 0
          local attr = tbl[o + attrRow + (cx - cx % 4) / 4] or 0
          local shift = vShift + (floor(cx / 2) % 2) * 2
          local palSel = floor(attr / 2 ^ shift) % 4
          local a = bgBase + tile * 16 + fy
          local ci = bgOff[(a - a % 1024) / 1024] + a % 1024
          local key = ci * 8 + palSel
          local row = ROWS[key]
          if not row then row = makeRow(ci, palSel * 4); ROWS[key] = row end
          if x >= 0 and x <= 248 then
            bgLine[x], bgLine[x + 1], bgLine[x + 2], bgLine[x + 3] = row[0], row[1], row[2], row[3]
            bgLine[x + 4], bgLine[x + 5], bgLine[x + 6], bgLine[x + 7] = row[4], row[5], row[6], row[7]
          else
            for k = 0, 7 do
              local px = x + k
              if px >= 0 and px < 256 then bgLine[px] = row[k] end
            end
          end
          x = x + 8
          cx = cx + 1
          if cx == 32 then cx = 0; nt = nt + ((nt % 2 == 0) and 1 or -1) end
        end
      else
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
      end
      if clipBg then for i = 0, 7 do bgLine[i] = 0 end end
    else
      for i = 0, 255 do bgLine[i] = 0 end
    end

    -- Sprites (from this line's bucket: lowest index first, at most 8)
    if spDirty then for i = spMin, spMax do spLine[i] = 0 end; spDirty = false end
    local anySprite = false
    local sMin, sMax = 256, -1
    local n = 0
    if showSp then
      local h = tall and 16 or 8
      n = bk.n > 8 and 8 or bk.n
      for j = 1, n do selected[j] = bk[j] end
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
        local ci = spOff[(a - a % 1024) / 1024] + a % 1024
        if latch then local tt = (a % 4096 - a % 16) / 16; if tt == 0xFD or tt == 0xFE then latch(a + 8) end end
        local palSel = 4 + at % 4
        local key = ci * 8 + palSel
        local row = ROWS[key]
        if not row then row = makeRow(ci, 16 + (at % 4) * 4); ROWS[key] = row end
        local pri = (at % 64 >= 32) and 1 or 0
        for k = 0, 7 do
          local p = row[flipH and (7 - k) or k]
          local px = sx + k
          if p ~= 0 and px < 256 and not (clipSp and px < 8) then
            spLine[px] = p
            spPri[px] = pri
            anySprite = true
            if px < sMin then sMin = px end
            if px > sMax then sMax = px end
            if i == 0 and showBg and bgLine[px] ~= 0 and px ~= 255 then s0 = 1; hit0 = true end
          end
        end
      end
    end

    spDirty, spMin, spMax = anySprite, sMin, sMax
    -- Compose sprites over the background, only where sprites were drawn
    if anySprite then
      for i = sMin, sMax do
        local sp = spLine[i]
        if sp ~= 0 and (spPri[i] == 0 or bgLine[i] == 0) then bgLine[i] = sp end
      end
    end
    commit(y, bgLine)

    -- remember what this line was drawn from (only when every input could be tracked)
    if sA then
      lineA[y], lineB[y], lineC[y], lineD[y] = sA, sB, sC, sD
      local ls = lineSp[y]
      ls.n = n
      for j = 1, n do local i = selected[j]; ls[2 * j - 1] = i; ls[2 * j] = sprVer[i] end
      lineS0[y] = hit0
    else
      lineA[y] = nil
    end
    advanceV()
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
    for i = 0, 239 do dirtyRow[i] = true end
    for i = 0, 61439 do fb[i] = -1 end
    for i = 0, 63 do sprVer[i] = sprVer[i] + 1 end
    oamVer = oamVer + 1; palVer = palVer + 1; chrVer = chrVer + 1; mapVer = mapVer + 1
    ROWS = {}
    forgetLines()
  end
  function ppu.invalidate()
    for i = 0, 7679 do dirty[i] = true end
    for i = 0, 239 do dirtyRow[i] = true end
    for i = 0, 61439 do fb[i] = -1 end
    ROWS = {}
    forgetLines()
  end
  -- something outside the PPU changed CHR memory (a save state, a mapper) : drop decoded rows
  function ppu.chrChanged() ROWS = {}; chrVer = chrVer + 1; forgetLines() end

  return ppu
end
