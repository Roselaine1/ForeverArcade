-- ForeverArcade SNES PPU (S-PPU1/S-PPU2): scanline renderer.
-- Techniques: decoded tile-row cache (invalidated per VRAM write), z-buffered layer compositing,
-- per-line change signatures (unchanged lines from the previous frame are not re-rendered),
-- fast per-tile path for normal backgrounds and a per-pixel path for mosaic / hi-res.
-- Output: ppu.fb[0..256*239-1] = 15-bit BGR colours after brightness; ppu.dirty[strip] like the NES PPU.
local _, FA = ...
local floor = math.floor
local BITS = FA.BITS

-- 15-bit colour component tables
local C5R, C5G, C5B = {}, {}, {}
for c = 0, 32767 do C5R[c] = c % 32; C5G[c] = floor(c / 32) % 32; C5B[c] = floor(c / 1024) end
FA.C5R, FA.C5G, FA.C5B = C5R, C5G, C5B
-- brightness: BRT[level][component]
local BRT = {}
for l = 0, 15 do BRT[l] = {} for v = 0, 31 do BRT[l][v] = floor(v * (l + 1) / 16) end end
-- colour math per 5-bit component, indexed a * 32 + b: add, add/2, subtract, subtract/2, average
local OPADD, OPHADD, OPSUB, OPHSUB = {}, {}, {}, {}
for a = 0, 31 do for b = 0, 31 do
  local i = a * 32 + b
  OPADD[i] = math.min(a + b, 31); OPHADD[i] = floor((a + b) / 2)
  OPSUB[i] = math.max(a - b, 0); OPHSUB[i] = floor(math.max(a - b, 0) / 2)
end end
-- tilemap high byte decode: palette, priority, h-flip, v-flip, tile bits 8-9
local HPAL, HPRI, HHF, HVF, HT = {}, {}, {}, {}, {}
for h = 0, 255 do
  HPAL[h] = floor(h / 4) % 8; HPRI[h] = floor(h / 32) % 2 == 1
  HHF[h] = floor(h / 64) % 2 == 1; HVF[h] = h >= 128; HT[h] = (h % 4) * 256
end

-- z (priority) per mode: [layer] = {low, high}; sprites: [prio0..3]
local ZT = {
  [0] = { bg = { { 8, 11 }, { 7, 10 }, { 2, 5 }, { 1, 4 } }, obj = { 3, 6, 9, 12 } },
  [1] = { bg = { { 6, 9 }, { 5, 8 }, { 1, 3 } }, obj = { 2, 4, 7, 10 } },
  [11] = { bg = { { 5, 8 }, { 4, 7 }, { 1, 10 } }, obj = { 2, 3, 6, 9 } }, -- mode 1 with BG3 priority
  [2] = { bg = { { 3, 7 }, { 1, 5 } }, obj = { 2, 4, 6, 8 } },
  [7] = { bg = { { 2, 2 }, { 1, 5 } }, obj = { 1, 3, 4, 5 } },
  [77] = { bg = { { 3, 3 }, { 1, 5 } }, obj = { 2, 4, 6, 7 } },      -- mode 7 EXTBG
}
-- bits per pixel of each BG per mode (0 = layer absent)
local BPP = { [0] = { 2, 2, 2, 2 }, { 4, 4, 2, 0 }, { 4, 4, 0, 0 }, { 8, 4, 0, 0 }, { 8, 2, 0, 0 },
              { 4, 2, 0, 0 }, { 4, 0, 0, 0 }, { 8, 0, 0, 0 } }
local OBJSIZE = { [0] = { 8, 8, 16, 16 }, { 8, 8, 32, 32 }, { 8, 8, 64, 64 }, { 16, 16, 32, 32 },
                  { 16, 16, 64, 64 }, { 32, 32, 64, 64 }, { 16, 32, 32, 64 }, { 16, 32, 32, 32 } }

function FA.NewSnesPPU()
  local ppu = {}
  local vram, cgram, oam = {}, {}, {}
  for i = 0, 65535 do vram[i] = 0 end
  for i = 0, 255 do cgram[i] = 0 end
  for i = 0, 543 do oam[i] = 0 end
  ppu.vram, ppu.cgram, ppu.oam = vram, cgram, oam
  local rc2, rc4, rc8 = {}, {}, {}
  local R = { -- registers (everything that affects rendering lives here)
    inidisp = 0x80, obsel = 0, oamadd = 0, oamprio = 0, bgmode = 0, mosaic = 0,
    bgsc = { [0] = 0, 0, 0, 0 }, nba = { [0] = 0, 0, 0, 0 }, hofs = { [0] = 0, 0, 0, 0 }, vofs = { [0] = 0, 0, 0, 0 },
    vmain = 0, vmadd = 0, m7sel = 0, m7a = 0, m7b = 0, m7c = 0, m7d = 0, m7x = 0, m7y = 0, m7hofs = 0, m7vofs = 0,
    cgadd = 0, w12sel = 0, w34sel = 0, wobjsel = 0, wh0 = 0, wh1 = 0, wh2 = 0, wh3 = 0, wbglog = 0, wobjlog = 0,
    tm = 0, ts = 0, tmw = 0, tsw = 0, cgwsel = 0, cgadsub = 0, fixR = 0, fixG = 0, fixB = 0, setini = 0,
  }
  ppu.R = R
  local latch = { bgofs = 0, m7 = 0, oamLow = 0, oamAddr = 0, cgLow = 0, cgFlip = 0, vread = 0, mpy = 0 }
  ppu.latch = latch
  -- change tracking: weighted sum of register values + memory version (see renderLine)
  local regHash, memVer = 0, 0
  local oamVer = 0
  -- finer versions, so a line is redrawn only when what it shows changed: VRAM per 1 KB block
  -- and per 8 KB chunk, each sprite's OAM entry, and CGRAM. They only ever go up, so a positive
  -- weighted sum of the ones a line reads changes whenever any of them does.
  local vblk, vchunk, sprV = {}, {}, {}
  for i = 0, 63 do vblk[i] = 0 end
  for i = 0, 7 do vchunk[i] = 0 end
  for i = 0, 127 do sprV[i] = 0 end
  local cgV = 0
  local W = {}
  local wseed = 12345
  local function weight(name)
    local w = W[name]
    if not w then wseed = (wseed * 1103515245 + 12345) % 2147483648; w = 1 + wseed % 1000003; W[name] = w end
    return w
  end
  local function setReg(name, v)
    local old = R[name]
    if old ~= v then regHash = regHash + (v - old) * weight(name); R[name] = v end
  end
  local function setRegI(tbl, name, i, v)
    local t = R[tbl]
    local old = t[i]
    if old ~= v then regHash = regHash + (v - old) * weight(name .. i); t[i] = v end
  end

  local lines = 224
  local fb, dirty, dirtyRow = {}, {}, {}
  for i = 0, 256 * 239 - 1 do fb[i] = -1 end
  for i = 0, 32 * 239 - 1 do dirty[i] = true end
  for i = 0, 238 do dirtyRow[i] = true end
  ppu.fb, ppu.dirty, ppu.dirtyRow = fb, dirty, dirtyRow
  local lineSig, lineMem = {}, {}
  ppu.rendered, ppu.skipped = 0, 0

  -- ------------------------------------------------------------ VRAM
  local function vremap(a)
    local m = floor(R.vmain / 4) % 4
    if m == 1 then return a - a % 256 + floor((a % 256) / 32) + (a % 32) * 8
    elseif m == 2 then return a - a % 512 + floor((a % 512) / 64) + (a % 64) * 8
    elseif m == 3 then return a - a % 1024 + floor((a % 1024) / 128) + (a % 128) * 8 end
    return a
  end
  local INC = { [0] = 1, 32, 128, 128 }
  local function vwrite(b, v)
    if vram[b] ~= v then
      vram[b] = v
      memVer = memVer + 1
      local k = floor(b / 1024) % 64
      vblk[k] = vblk[k] + 1
      local c = floor(k / 8)
      vchunk[c] = vchunk[c] + 1
      local row = floor((b % 16) / 2)
      rc2[floor(b / 16) * 8 + row] = nil
      rc4[floor(b / 32) * 8 + row] = nil
      rc8[floor(b / 64) * 8 + row] = nil
    end
  end
  ppu.vwrite = vwrite
  local function prefetch()
    local a = vremap(R.vmadd) % 32768
    latch.vread = vram[a * 2] + vram[a * 2 + 1] * 256
  end

  -- ------------------------------------------------------------ register writes ($2100-$2133)
  function ppu.write(reg, v)
    if reg == 0x00 then setReg("inidisp", v)
    elseif reg == 0x01 then setReg("obsel", v)
    elseif reg == 0x02 then setReg("oamadd", R.oamadd - R.oamadd % 256 + v); latch.oamAddr = (R.oamadd % 512) * 2
    elseif reg == 0x03 then
      setReg("oamadd", R.oamadd % 256 + (v % 2) * 256); setReg("oamprio", floor(v / 128)); latch.oamAddr = (R.oamadd % 512) * 2
    elseif reg == 0x04 then
      local a = latch.oamAddr
      if a < 512 then
        if a % 2 == 0 then latch.oamLow = v
        else
          if oam[a - 1] ~= latch.oamLow or oam[a] ~= v then
            oam[a - 1] = latch.oamLow; oam[a] = v; memVer = memVer + 1; oamVer = oamVer + 1
            local sp = floor((a - 1) / 4); sprV[sp] = sprV[sp] + 1
          end
        end
      else
        local i = 512 + a % 32
        if oam[i] ~= v then
          oam[i] = v; memVer = memVer + 1; oamVer = oamVer + 1
          local sp = (i - 512) * 4
          for q = sp, sp + 3 do sprV[q] = sprV[q] + 1 end
        end
      end
      latch.oamAddr = (a + 1) % 544
    elseif reg == 0x05 then setReg("bgmode", v)
    elseif reg == 0x06 then setReg("mosaic", v)
    elseif reg >= 0x07 and reg <= 0x0A then setRegI("bgsc", "bgsc", reg - 7, v)
    elseif reg == 0x0B then setRegI("nba", "nba", 0, v % 16); setRegI("nba", "nba", 1, floor(v / 16))
    elseif reg == 0x0C then setRegI("nba", "nba", 2, v % 16); setRegI("nba", "nba", 3, floor(v / 16))
    elseif reg >= 0x0D and reg <= 0x14 then
      local n = floor((reg - 0x0D) / 2)
      if (reg - 0x0D) % 2 == 0 then
        local p = latch.bgofs
        -- keep 11 bits: the next write takes its low 3 bits from bits 8-10 (the visible scroll is 10 bits)
        setRegI("hofs", "hofs", n, (v * 256 + (p - p % 8) + floor(R.hofs[n] / 256) % 8) % 2048)
        if n == 0 then setReg("m7hofs", (v * 256 + latch.m7) % 8192); latch.m7 = v end
      else
        setRegI("vofs", "vofs", n, (v * 256 + latch.bgofs) % 1024)
        if n == 0 then setReg("m7vofs", (v * 256 + latch.m7) % 8192); latch.m7 = v end
      end
      latch.bgofs = v
    elseif reg == 0x15 then R.vmain = v
    elseif reg == 0x16 then R.vmadd = R.vmadd - R.vmadd % 256 + v; prefetch()
    elseif reg == 0x17 then R.vmadd = R.vmadd % 256 + (v % 128) * 256; prefetch()
    elseif reg == 0x18 then
      local a = vremap(R.vmadd) % 32768
      vwrite(a * 2, v)
      if R.vmain < 128 then R.vmadd = (R.vmadd + INC[R.vmain % 4]) % 32768 end
    elseif reg == 0x19 then
      local a = vremap(R.vmadd) % 32768
      vwrite(a * 2 + 1, v)
      if R.vmain >= 128 then R.vmadd = (R.vmadd + INC[R.vmain % 4]) % 32768 end
    elseif reg == 0x1A then setReg("m7sel", v)
    elseif reg >= 0x1B and reg <= 0x20 then
      local val = v * 256 + latch.m7
      latch.m7 = v
      if reg == 0x1B then setReg("m7a", val) elseif reg == 0x1C then setReg("m7b", val)
      elseif reg == 0x1D then setReg("m7c", val) elseif reg == 0x1E then setReg("m7d", val)
      elseif reg == 0x1F then setReg("m7x", val % 8192) else setReg("m7y", val % 8192) end
    elseif reg == 0x21 then R.cgadd = v; latch.cgFlip = 0
    elseif reg == 0x22 then
      if latch.cgFlip == 0 then latch.cgLow = v; latch.cgFlip = 1
      else
        local c = latch.cgLow + (v % 128) * 256
        if cgram[R.cgadd] ~= c then cgram[R.cgadd] = c; memVer = memVer + 1; cgV = cgV + 1 end
        R.cgadd = (R.cgadd + 1) % 256; latch.cgFlip = 0
      end
    elseif reg == 0x23 then setReg("w12sel", v) elseif reg == 0x24 then setReg("w34sel", v)
    elseif reg == 0x25 then setReg("wobjsel", v) elseif reg == 0x26 then setReg("wh0", v)
    elseif reg == 0x27 then setReg("wh1", v) elseif reg == 0x28 then setReg("wh2", v)
    elseif reg == 0x29 then setReg("wh3", v) elseif reg == 0x2A then setReg("wbglog", v)
    elseif reg == 0x2B then setReg("wobjlog", v) elseif reg == 0x2C then setReg("tm", v)
    elseif reg == 0x2D then setReg("ts", v) elseif reg == 0x2E then setReg("tmw", v)
    elseif reg == 0x2F then setReg("tsw", v) elseif reg == 0x30 then setReg("cgwsel", v)
    elseif reg == 0x31 then setReg("cgadsub", v)
    elseif reg == 0x32 then
      local val = v % 32
      if v % 64 >= 32 then setReg("fixR", val) end
      if v % 128 >= 64 then setReg("fixG", val) end
      if v >= 128 then setReg("fixB", val) end
    elseif reg == 0x33 then setReg("setini", v); lines = (v % 8 >= 4) and 239 or 224
    end
  end

  -- ------------------------------------------------------------ register reads ($2134-$213F)
  local function s16(v) return v >= 32768 and v - 65536 or v end
  local function s8(v) return v >= 128 and v - 256 or v end
  function ppu.read(reg)
    if reg >= 0x34 and reg <= 0x36 then
      local p = (s16(R.m7a) * s8(floor(R.m7b / 256))) % 16777216
      if reg == 0x34 then return p % 256 elseif reg == 0x35 then return floor(p / 256) % 256 end
      return floor(p / 65536)
    elseif reg == 0x38 then
      local a = latch.oamAddr
      local v = (a < 512) and oam[a] or oam[512 + a % 32]
      latch.oamAddr = (a + 1) % 544
      return v
    elseif reg == 0x39 or reg == 0x3A then
      local v = (reg == 0x39) and latch.vread % 256 or floor(latch.vread / 256)
      local incHigh = R.vmain >= 128
      if (reg == 0x39 and not incHigh) or (reg == 0x3A and incHigh) then
        prefetch(); R.vmadd = (R.vmadd + INC[R.vmain % 4]) % 32768
      end
      return v
    elseif reg == 0x3B then
      local c = cgram[R.cgadd]
      if latch.cgFlip == 0 then latch.cgFlip = 1; return c % 256 end
      latch.cgFlip = 0; R.cgadd = (R.cgadd + 1) % 256
      return floor(c / 256)
    elseif reg == 0x3E then return 0x01
    end
    return 0
  end

  -- ------------------------------------------------------------ tile row cache
  local function row2(t, r)
    local key = t * 8 + r
    local c = rc2[key]
    if c then return c end
    local base = t * 16 + r * 2
    local p0, p1 = BITS[vram[base]], BITS[vram[base + 1]]
    c = {}
    for k = 0, 7 do c[k] = p0[k] + 2 * p1[k] end
    rc2[key] = c
    return c
  end
  local function row4(t, r)
    local key = t * 8 + r
    local c = rc4[key]
    if c then return c end
    local base = t * 32 + r * 2
    local p0, p1, p2, p3 = BITS[vram[base]], BITS[vram[base + 1]], BITS[vram[base + 16]], BITS[vram[base + 17]]
    c = {}
    for k = 0, 7 do c[k] = p0[k] + 2 * p1[k] + 4 * p2[k] + 8 * p3[k] end
    rc4[key] = c
    return c
  end
  local function row8(t, r)
    local key = t * 8 + r
    local c = rc8[key]
    if c then return c end
    local base = t * 64 + r * 2
    local p0, p1, p2, p3 = BITS[vram[base]], BITS[vram[base + 1]], BITS[vram[base + 16]], BITS[vram[base + 17]]
    local p4, p5, p6, p7 = BITS[vram[base + 32]], BITS[vram[base + 33]], BITS[vram[base + 48]], BITS[vram[base + 49]]
    c = {}
    for k = 0, 7 do
      c[k] = p0[k] + 2 * p1[k] + 4 * p2[k] + 8 * p3[k] + 16 * p4[k] + 32 * p5[k] + 64 * p6[k] + 128 * p7[k]
    end
    rc8[key] = c
    return c
  end
  local ROW = { [2] = row2, [4] = row4, [8] = row8 }

  -- ------------------------------------------------------------ line buffers
  local mainC, mainZ, mainL = {}, {}, {}
  local mathL = {}
  local subC, subZ, subL = {}, {}, {}
  local maskT = {} -- per-layer window masks for the current line (nil = no window)
  local tmpC, tmpP = {}, {}
  for x = 0, 255 do tmpC[x] = 0; tmpP[x] = 0 end
  for x = 0, 255 do mainC[x] = 0; mainZ[x] = 0; mainL[x] = 6; subC[x] = 0; subZ[x] = 0; subL[x] = 6 end

  -- window: returns a 0..255 table of booleans (true = inside) or nil if the layer has no window
  local function windowMask(sel, logic)
    local w1e, w1i, w2e, w2i = floor(sel / 2) % 2 == 1, sel % 2 == 1, floor(sel / 8) % 2 == 1, floor(sel / 4) % 2 == 1
    if not w1e and not w2e then return nil end
    local m = {}
    local l1, r1, l2, r2 = R.wh0, R.wh1, R.wh2, R.wh3
    for x = 0, 255 do
      local a = (x >= l1 and x <= r1)
      if w1i then a = not a end
      local b = (x >= l2 and x <= r2)
      if w2i then b = not b end
      local v
      if w1e and w2e then
        if logic == 0 then v = a or b elseif logic == 1 then v = a and b
        elseif logic == 2 then v = a ~= b else v = a == b end
      elseif w1e then v = a else v = b end
      m[x] = v
    end
    return m
  end
  local function layerSel(n) -- window select nibble for BG1..4 (n 0-3), OBJ (4), colour (5)
    if n == 0 then return R.w12sel % 16 elseif n == 1 then return floor(R.w12sel / 16)
    elseif n == 2 then return R.w34sel % 16 elseif n == 3 then return floor(R.w34sel / 16)
    elseif n == 4 then return R.wobjsel % 16 end
    return floor(R.wobjsel / 16)
  end
  local function layerLogic(n)
    if n <= 3 then return floor(R.wbglog / 4 ^ n) % 4 end
    if n == 4 then return R.wobjlog % 4 end
    return floor(R.wobjlog / 4) % 4
  end

  -- ------------------------------------------------------------ background (fast per-tile path)
  -- writes colour index (palette entry), z and layer id into C/Z/L where z beats the current value
  local function renderBG(n, bpp, y, zLo, zHi, palBase, C, Z, L, mask)
    local sc = R.bgsc[n]
    local mapBase = floor(sc / 4) * 2048
    local wide, tall = sc % 2 == 1, floor(sc / 2) % 2 == 1
    local big = floor(R.bgmode / 2 ^ (4 + n)) % 2 == 1
    local tsz = big and 16 or 8
    local tileBytes = bpp * 8
    local charTile = (R.nba[n] * 8192) / tileBytes
    local tileMod = 65536 / tileBytes
    local rowf = ROW[bpp]
    local hofs, vofs = R.hofs[n], R.vofs[n]
    local yy = y + vofs
    local mos = R.mosaic
    if floor(mos / 2 ^ n) % 2 == 1 then
      local size = floor(mos / 16) + 1
      yy = (y - (y - 1) % size) + vofs
    end
    local ty = floor(yy / tsz)
    local py = yy % tsz
    local scY = tall and (floor(ty / 32) % 2) or 0
    local rowBase = mapBase + scY * (wide and 4096 or 2048) + (ty % 32) * 64
    local palMul = 2 ^ bpp
    local xx = hofs
    local x = -(xx % tsz)
    local tx = floor(xx / tsz)
    while x < 256 do
      local scX = wide and (floor(tx / 32) % 2) or 0
      local a = (rowBase + scX * 2048 + (tx % 32) * 2) % 65536
      local hb = vram[a + 1]
      local tile = vram[a] + HT[hb]
      local z = HPRI[hb] and zHi or zLo
      local hf = HHF[hb]
      local r = HVF[hb] and (tsz - 1 - py) or py
      local cbase = (bpp == 8) and 0 or (palBase + HPAL[hb] * palMul)
      local lid = n + 1
      local sub = 0
      while sub < tsz do
        local t = tile
        if big then
          local col = sub / 8
          if hf then col = 1 - col end
          t = t + col + (r >= 8 and 16 or 0)
        end
        local rowp = rowf((charTile + t) % tileMod, r % 8)
        local x0 = x + sub
        if x0 >= 0 and x0 <= 248 and not mask then
          if hf then
            for k = 0, 7 do
              local c = rowp[7 - k]
              if c ~= 0 then local px = x0 + k; if z > Z[px] then C[px] = cbase + c; Z[px] = z; L[px] = lid end end
            end
          else
            for k = 0, 7 do
              local c = rowp[k]
              if c ~= 0 then local px = x0 + k; if z > Z[px] then C[px] = cbase + c; Z[px] = z; L[px] = lid end end
            end
          end
        else
          for k = 0, 7 do
            local px = x0 + k
            if px >= 0 and px < 256 then
              local c = rowp[hf and (7 - k) or k]
              if c ~= 0 and z > Z[px] and not (mask and mask[px]) then
                C[px] = cbase + c; Z[px] = z; L[px] = lid
              end
            end
          end
        end
        sub = sub + 8
      end
      x = x + tsz
      tx = tx + 1
    end
  end

  -- per-pixel path: mosaic, hi-res (modes 5/6 sample the 512-wide plane at even pixels)
  local function renderBGSlow(n, bpp, y, zLo, zHi, palBase, C, Z, L, mask, hires, hoff)
    local sc = R.bgsc[n]
    local mapBase = floor(sc / 4) * 2048
    local wide, tall = sc % 2 == 1, floor(sc / 2) % 2 == 1
    local big = floor(R.bgmode / 2 ^ (4 + n)) % 2 == 1
    local tw, th = (big or hires) and 16 or 8, big and 16 or 8
    local tileBytes = bpp * 8
    local charTile = (R.nba[n] * 8192) / tileBytes
    local tileMod = 65536 / tileBytes
    local rowf = ROW[bpp]
    local hofs, vofs = R.hofs[n], R.vofs[n]
    local mos = R.mosaic
    local msize = (floor(mos / 2 ^ n) % 2 == 1) and (floor(mos / 16) + 1) or 1
    local yy = y - (y - 1) % msize
    -- hi-res modes scroll in 512-dot units and, when interlaced, fetch every other line of a 448-line plane
    -- (field 0 is shown; a steady picture redraws far less than alternating fields would)
    if hires and R.setini % 2 == 1 then yy = yy * 2 end
    yy = yy + vofs
    if hires then hofs = hofs * 2 end
    hoff = hoff or 0
    local ty, py = floor(yy / th), yy % th
    local scY = tall and (floor(ty / 32) % 2) or 0
    local rowBase = mapBase + scY * (wide and 4096 or 2048) + (ty % 32) * 64
    local palMul = 2 ^ bpp
    for x = 0, 255 do
      local xx
      if hires then
        local hp = x * 2 + hoff -- mosaic blocks count 512-dot pixels in hi-res modes
        xx = hp - hp % msize + hofs
      else
        xx = x - x % msize + hofs
      end
      local tx, pxi = floor(xx / tw), xx % tw
      local scX = wide and (floor(tx / 32) % 2) or 0
      local a = (rowBase + scX * 2048 + (tx % 32) * 2) % 65536
      local e = vram[a] + vram[a + 1] * 256
      local hf, vf = floor(e / 16384) % 2 == 1, e >= 32768
      local r = vf and (th - 1 - py) or py
      local cx = hf and (tw - 1 - pxi) or pxi
      local t = e % 1024 + floor(cx / 8) + (r >= 8 and 16 or 0)
      local c = rowf((charTile + t) % tileMod, r % 8)[cx % 8]
      if c ~= 0 then
        local z = (floor(e / 8192) % 2 == 1) and zHi or zLo
        if z > Z[x] and not (mask and mask[x]) then
          C[x] = (bpp == 8) and c or (palBase + floor(e / 1024) % 8 * palMul + c); Z[x] = z; L[x] = n + 1
        end
      end
    end
  end

  -- hi-res (modes 5/6) without mosaic: like renderBGSlow, but the tilemap entry is decoded once
  -- per 16-dot tile and the character row once per 8-dot half, instead of for every pixel
  ppu.hiresFast = 0
  local function renderBGHires(n, bpp, y, zLo, zHi, palBase, C, Z, L, mask, hoff)
    ppu.hiresFast = ppu.hiresFast + 1
    local sc = R.bgsc[n]
    local mapBase = floor(sc / 4) * 2048
    local wide, tall = sc % 2 == 1, floor(sc / 2) % 2 == 1
    local big = floor(R.bgmode / 2 ^ (4 + n)) % 2 == 1
    local th = big and 16 or 8
    local tileBytes = bpp * 8
    local charTile = (R.nba[n] * 8192) / tileBytes
    local tileMod = 65536 / tileBytes
    local rowf = ROW[bpp]
    local yy = y
    if R.setini % 2 == 1 then yy = yy * 2 end
    yy = yy + R.vofs[n]
    local xx = (hoff or 0) + R.hofs[n] * 2
    local ty, py = floor(yy / th), yy % th
    local scY = tall and (floor(ty / 32) % 2) or 0
    local rowBase = mapBase + scY * (wide and 4096 or 2048) + (ty % 32) * 64
    local palMul = 2 ^ bpp
    local lid = n + 1
    local curTx, curHalf = nil, nil
    local hf, r, tb, z, cbase, rowp
    for x = 0, 255 do
      local pxi = xx % 16
      local tx = (xx - pxi) / 16
      if tx ~= curTx then
        curTx, curHalf = tx, nil
        local scX = wide and (floor(tx / 32) % 2) or 0
        local a = (rowBase + scX * 2048 + (tx % 32) * 2) % 65536
        local e = vram[a] + vram[a + 1] * 256
        hf = floor(e / 16384) % 2 == 1
        local vf = e >= 32768
        r = vf and (th - 1 - py) or py
        tb = e % 1024 + (r >= 8 and 16 or 0)
        z = (floor(e / 8192) % 2 == 1) and zHi or zLo
        cbase = (bpp == 8) and 0 or (palBase + floor(e / 1024) % 8 * palMul)
      end
      local cx = hf and (15 - pxi) or pxi
      local half = (cx - cx % 8) / 8
      if half ~= curHalf then
        curHalf = half
        rowp = rowf((charTile + tb + half) % tileMod, r % 8)
      end
      local c = rowp[cx % 8]
      if c ~= 0 and z > Z[x] and not (mask and mask[x]) then
        C[x] = cbase + c; Z[x] = z; L[x] = lid
      end
      xx = xx + 2
    end
  end

  -- ------------------------------------------------------------ mode 7
  local function s13(v) return v >= 4096 and v - 8192 or v end
  local function clip10(v) -- the hardware clips the scroll-centre difference to 10 bits + sign
    if v < 0 then return -((-v) % 1024) end
    return v % 1024
  end
  local function renderM7(y, z, C, Z, L, mask, extbg, zLo, zHi)
    local sel = R.m7sel
    local flipX, flipY = sel % 2 == 1, floor(sel / 2) % 2 == 1
    local over = floor(sel / 64)
    local a, b, c, d = s16(R.m7a), s16(R.m7b), s16(R.m7c), s16(R.m7d)
    local cx, cy = s13(R.m7x), s13(R.m7y)
    local hofs, vofs = s13(R.m7hofs), s13(R.m7vofs)
    local yy = flipY and (255 - y) or y
    local dx, dy = clip10(hofs - cx), clip10(vofs - cy)
    local px0 = a * dx + b * dy + b * yy + cx * 256
    local py0 = c * dx + d * dy + d * yy + cy * 256
    px0 = px0 - px0 % 64; py0 = py0 - py0 % 64
    local fx, fy, sa, sc = px0, py0, a, c
    if flipX then fx, fy, sa, sc = px0 + a * 255, py0 + c * 255, -a, -c end
    local wrap = over < 2
    if sc == 0 and wrap and not extbg and not mask and not ppu.slowM7 then
      -- no rotation (the common scaling/perspective case): the whole line reads one map row
      ppu.m7Fast = (ppu.m7Fast or 0) + 1
      local py = ((fy - fy % 256) / 256) % 1024
      local ly = py % 8
      local rowT, lyo = (py - ly) * 32, ly * 16 + 1
      for x = 0, 255 do
        local px = ((fx - fx % 256) / 256) % 1024
        fx = fx + sa
        local lx = px % 8
        local col = vram[vram[rowT + (px - lx) / 4] * 128 + lyo + lx * 2]
        if col ~= 0 and z > Z[x] then C[x] = col; Z[x] = z; L[x] = 1 end
      end
      return
    end
    for x = 0, 255 do
      local px = (fx - fx % 256) / 256
      local py = (fy - fy % 256) / 256
      fx, fy = fx + sa, fy + sc
      local col
      if wrap or (px >= 0 and px < 1024 and py >= 0 and py < 1024) then
        px, py = px % 1024, py % 1024
        local lx, ly = px % 8, py % 8
        col = vram[vram[(py - ly) * 32 + (px - lx) / 4] * 128 + ly * 16 + lx * 2 + 1]
      elseif over == 3 then col = vram[((py % 8) * 8 + px % 8) * 2 + 1]
      else col = 0 end
      if extbg then
        if col % 128 ~= 0 then
          local zz = (col >= 128) and zHi or zLo
          if zz > Z[x] and not (mask and mask[x]) then C[x] = col % 128; Z[x] = zz; L[x] = 2 end
        end
      elseif col ~= 0 and z > Z[x] and not (mask and mask[x]) then
        C[x] = col; Z[x] = z; L[x] = 1
      end
    end
  end

  -- ------------------------------------------------------------ sprites
  -- Sprites are bucketed by scanline whenever OAM or the size setting changes, instead of testing all
  -- 128 entries on every line.
  local spList = {}
  local bucket = {}
  for y = 1, 256 do bucket[y] = { n = 0 } end
  local bVer, bObsel, bOi = -1, -1, nil
  local function buildBuckets(sz, oi)
    for y = 1, 256 do bucket[y].n = 0 end
    for i = 0, 127 do
      local hb = floor(oam[512 + floor(i / 4)] / 4 ^ (i % 4)) % 4
      local large = hb >= 2
      local w, h = large and sz[3] or sz[1], large and sz[4] or sz[2]
      local sx = oam[i * 4] + (hb % 2) * 256
      if sx >= 256 then sx = sx - 512 end
      if sx > -w then
        local sy = oam[i * 4 + 1]
        for r = 0, (oi and h / 2 or h) - 1 do
          local b = bucket[(sy + r) % 256 + 1]
          local k = b.n + 1
          b[k] = i; b.n = k
        end
      end
    end
  end
  local function renderOBJ(y, zt, C, Z, L, mask, prioOut)
    local obsel = R.obsel
    local sz = OBJSIZE[floor(obsel / 32)]
    local base = (obsel % 8) * 16384
    local gap = (floor(obsel / 8) % 4 + 1) * 8192
    local first = (R.oamprio == 1) and floor(latch.oamAddr / 2) % 128 or 0
    local oi = floor(R.setini / 2) % 2 == 1
    if bVer ~= oamVer or bObsel ~= obsel or bOi ~= oi then
      buildBuckets(sz, oi); bVer, bObsel, bOi = oamVer, obsel, oi
    end
    local list = bucket[y]
    local cnt = list.n
    if cnt == 0 then return nil end
    local n = 0
    for j = 1, cnt do
      local i = list[j]
      if i >= first then n = n + 1; spList[n] = i; if n == 32 then break end end
    end
    if first > 0 and n < 32 then
      for j = 1, cnt do
        local i = list[j]
        if i < first then n = n + 1; spList[n] = i; if n == 32 then break end else break end
      end
    end
    -- lower index (in rotation order) is in front: draw back to front
    local xmin, xmax = 256, -1
    for j = n, 1, -1 do
      local i = spList[j]
      local hi = oam[512 + floor(i / 4)]
      local hb = floor(hi / 4 ^ (i % 4)) % 4
      local large = hb >= 2
      local w, h = large and sz[3] or sz[1], large and sz[4] or sz[2]
      local sx = oam[i * 4] + (hb % 2) * 256
      if sx >= 256 then sx = sx - 512 end
      local sy = oam[i * 4 + 1]
      local attr = oam[i * 4 + 3]
      local tile = oam[i * 4 + 2]
      local tbase = base + ((attr % 2 == 1) and gap or 0)
      local pal = 128 + (floor(attr / 2) % 8) * 16
      local prio = floor(attr / 16) % 4
      local hf, vf = floor(attr / 64) % 2 == 1, attr >= 128
      local row = (y - 1 - sy) % 256
      if oi then row = row * 2 end
      if vf then row = h - 1 - row end
      local trow = floor(row / 8)
      local tcol0, trow0 = tile % 16, floor(tile / 16)
      local z = zt[prio + 1]
      local isMath = pal >= 192
      for tc = 0, w / 8 - 1 do
        local col = hf and (w / 8 - 1 - tc) or tc
        local t = ((trow0 + trow) % 16) * 16 + (tcol0 + col) % 16
        local rp = row4(((tbase + t * 32) % 65536) / 32, row % 8)
        local x0 = sx + tc * 8
        if x0 > -8 and x0 < 256 then
          if x0 < xmin then xmin = x0 end
          if x0 + 7 > xmax then xmax = x0 + 7 end
          for k = 0, 7 do
            local px = x0 + k
            if px >= 0 and px < 256 then
              local cc = rp[hf and (7 - k) or k]
              if cc ~= 0 and not (mask and mask[px]) then
                -- sprites in front of each other regardless of BG priority; compare z only against BGs
                tmpC[px] = pal + cc; tmpP[px] = z; prioOut[px] = isMath
              end
            end
          end
        end
      end
    end
    if xmax < 0 then return nil end
    if xmin < 0 then xmin = 0 end
    if xmax > 255 then xmax = 255 end
    return xmin, xmax
  end
  local objMath = {}

  -- ------------------------------------------------------------ compose one scanline (y = 1..lines)
  local function composeScreen(C, Z, L, enabled, winMask, mode, zt, y, hoff)
    for x = 0, 255 do C[x] = 0; Z[x] = 0; L[x] = 6 end
    local bpps = BPP[mode]
    local hires = (mode == 5 or mode == 6)
    for n = 0, 3 do
      local bpp = bpps[n + 1]
      if bpp > 0 and floor(enabled / 2 ^ n) % 2 == 1 then
        local zz = zt.bg[n + 1]
        if mode == 7 then
          if n == 0 then renderM7(y, zz[1], C, Z, L, winMask and winMask[n], false)
          elseif n == 1 and R.setini % 128 >= 64 then renderM7(y, 0, C, Z, L, winMask and winMask[n], true, zz[1], zz[2]) end
        else
          local palBase = (mode == 0) and n * 32 or 0
          local mos = floor(R.mosaic / 2 ^ n) % 2 == 1
          if hires and not mos and not ppu.slowHires then
            renderBGHires(n, bpp, y, zz[1], zz[2], palBase, C, Z, L, winMask and winMask[n], hoff)
          elseif hires or mos then
            renderBGSlow(n, bpp, y, zz[1], zz[2], palBase, C, Z, L, winMask and winMask[n], hires, hoff)
          else
            renderBG(n, bpp, y, zz[1], zz[2], palBase, C, Z, L, winMask and winMask[n])
          end
        end
      end
    end
    if floor(enabled / 16) % 2 == 1 then
      -- tmpP is all zero between calls; only the span the sprites touched is merged and cleared
      local x0, x1 = renderOBJ(y, zt.obj, C, Z, L, winMask and winMask[4], objMath)
      if x0 then
        for x = x0, x1 do
          local z = tmpP[x]
          if z > 0 then
            if z > Z[x] then C[x] = tmpC[x]; Z[x] = z; L[x] = objMath[x] and 5 or 7 end
            tmpP[x] = 0
          end
        end
      end
    end
  end

  -- What line y reads from memory, as one number plus the exact sprite list: CGRAM; for each
  -- shown background its tilemap row's VRAM blocks (or the whole map when mosaic/hi-res/mode 7)
  -- and its character chunks; the sprites on the line with their OAM versions and the sprite
  -- character chunks. Registers are covered by regHash.
  local lineObj = {}
  for r = 0, 238 do lineObj[r] = { n = -1 } end
  local function on(mask, n) return floor(mask / 2 ^ n) % 2 == 1 end
  local function lineMemSig(y)
    local mode = R.bgmode % 8
    local sig = cgV * 7
    local tm, ts = R.tm, R.ts
    if mode == 7 then
      if on(tm, 0) or on(ts, 0) or on(tm, 1) or on(ts, 1) then
        sig = sig + (vchunk[0] + vchunk[1] + vchunk[2] + vchunk[3]) * 13
      end
    else
      local bpps = BPP[mode]
      local hires = mode == 5 or mode == 6
      for n = 0, 3 do
        local bpp = bpps[n + 1]
        if bpp > 0 and (on(tm, n) or on(ts, n)) then
          local sc = R.bgsc[n]
          local mapBase = floor(sc / 4) * 2048
          local wide, tall = sc % 2 == 1, floor(sc / 2) % 2 == 1
          local wt = 17 + n * 4
          if hires or on(R.mosaic, n) then
            for k = 0, (wide and 2 or 1) * (tall and 2 or 1) * 2 - 1 do
              sig = sig + vblk[(floor(mapBase / 1024) + k) % 64] * wt
            end
          else
            local big = floor(R.bgmode / 2 ^ (4 + n)) % 2 == 1
            local tsz = big and 16 or 8
            local ty = floor((y + R.vofs[n]) / tsz)
            local scY = tall and (floor(ty / 32) % 2) or 0
            local rowBase = mapBase + scY * (wide and 4096 or 2048) + (ty % 32) * 64
            sig = sig + vblk[floor(rowBase / 1024) % 64] * wt
            if wide then sig = sig + vblk[floor((rowBase + 2048) / 1024) % 64] * (wt + 1) end
          end
          local c0 = floor(R.nba[n] * 8192 / 8192)
          local cw = 31 + n * 4
          for k = 0, (bpp == 2 and 2 or (bpp == 4 and 4 or 8)) - 1 do sig = sig + vchunk[(c0 + k) % 8] * cw end
        end
      end
    end
    if on(tm, 4) or on(ts, 4) then
      local obsel = R.obsel
      local c0 = (obsel % 8) * 2
      local gap = floor(obsel / 8) % 4 + 1
      sig = sig + (vchunk[c0 % 8] + vchunk[(c0 + 1) % 8]) * 43 + vchunk[(c0 + 1 + gap) % 8] * 47
    end
    return sig
  end
  -- the sprites on line y (same rule as renderOBJ) compared with, then stored into, rec
  local function sameSprites(y, rec)
    local obsel = R.obsel
    local sz = OBJSIZE[floor(obsel / 32)]
    local oi = floor(R.setini / 2) % 2 == 1
    if bVer ~= oamVer or bObsel ~= obsel or bOi ~= oi then
      buildBuckets(sz, oi); bVer, bObsel, bOi = oamVer, obsel, oi
    end
    local first = (R.oamprio == 1) and floor(latch.oamAddr / 2) % 128 or 0
    local list = bucket[y]
    local cnt = list.n
    local same = rec.n == cnt and rec.first == first
    if same then
      for j = 1, cnt do
        local i = list[j]
        if rec[2 * j - 1] ~= i or rec[2 * j] ~= sprV[i] then same = false; break end
      end
    end
    if not same then
      rec.n, rec.first = cnt, first
      for j = 1, cnt do local i = list[j]; rec[2 * j - 1] = i; rec[2 * j] = sprV[i] end
    end
    return same
  end

  local function renderLine(y)
    local row = y - 1
    if row >= lines then return end
    -- skip lines whose inputs are identical to the previous frame
    local mem = lineMemSig(y)
    local objOn = on(R.tm, 4) or on(R.ts, 4)
    local rec = lineObj[row]
    local spritesSame
    if objOn then spritesSame = sameSprites(y, rec) else spritesSame = rec.n == -1; rec.n = -1 end
    if not ppu.noCache and lineSig[row] == regHash and lineMem[row] == mem and spritesSame then
      ppu.skipped = ppu.skipped + 1; return
    end
    lineSig[row], lineMem[row] = regHash, mem
    ppu.rendered = ppu.rendered + 1
    local inidisp = R.inidisp
    local base = row * 256
    local bright = inidisp % 16
    if inidisp >= 128 or bright == 0 then
      for s = 0, 31 do
        local changed = false
        for x = s * 8, s * 8 + 7 do if fb[base + x] ~= 0 then fb[base + x] = 0; changed = true end end
        if changed then dirty[row * 32 + s] = true; dirtyRow[row] = true end
      end
      return
    end
    local mode = R.bgmode % 8
    local zt = ZT[mode]
    if mode == 1 and R.bgmode % 16 >= 8 then zt = ZT[11]
    elseif mode >= 2 and mode <= 6 then zt = ZT[2]
    elseif mode == 7 then zt = (R.setini % 128 >= 64) and ZT[77] or ZT[7] end
    -- windows
    local tmw, tsw = R.tmw, R.tsw
    local winMain, winSub
    if tmw ~= 0 or tsw ~= 0 then
      local m = {}
      for n = 0, 4 do
        local bitv = 2 ^ n
        if floor(tmw / bitv) % 2 == 1 or floor(tsw / bitv) % 2 == 1 then m[n] = windowMask(layerSel(n), layerLogic(n)) end
      end
      winMain, winSub = {}, {}
      for n = 0, 4 do
        local bitv = 2 ^ n
        if floor(tmw / bitv) % 2 == 1 then winMain[n] = m[n] end
        if floor(tsw / bitv) % 2 == 1 then winSub[n] = m[n] end
      end
    end
    -- hi-res (modes 5/6) and pseudo-hi-res put the sub screen on even 512-dots and the main screen on odd
    -- ones; the 256-wide output blends each pair, which is what a TV shows and what games rely on
    local hiresOut = mode == 5 or mode == 6 or floor(R.setini / 8) % 2 == 1
    composeScreen(mainC, mainZ, mainL, R.tm, winMain, mode, zt, y, 1)
    local cgwsel, cgadsub = R.cgwsel, R.cgadsub
    local useSub = floor(cgwsel / 2) % 2 == 1
    local mathOn = cgadsub % 64 ~= 0 and floor(cgwsel / 16) % 4 ~= 3
    if (mathOn and useSub) or hiresOut then composeScreen(subC, subZ, subL, R.ts, winSub, mode, zt, y, 0) end
    -- colour window (for colour math region / forcing black)
    local colWin
    local clipMode, prevMode = floor(cgwsel / 64), floor(cgwsel / 16) % 4
    if (clipMode == 1 or clipMode == 2) or (mathOn and (prevMode == 1 or prevMode == 2)) then
      colWin = windowMask(layerSel(5), layerLogic(5))
    end
    local fixed = R.fixR + R.fixG * 32 + R.fixB * 1024
    local sub_ = cgadsub >= 128
    local half = cgadsub % 128 >= 64
    local direct = cgwsel % 2 == 1 and (mode == 3 or mode == 4 or mode == 7)
    local backdrop = cgram[0]
    local dbase = row * 32
    -- common case: no colour math, no clipping, full brightness. Backdrop pixels hold index 0 = cgram[0].
    if not mathOn and not hiresOut and not direct and bright == 15 and clipMode == 0 then
      for s = 0, 31 do
        local changed = false
        local x0 = s * 8
        for x = x0, x0 + 7 do
          local col = cgram[mainC[x]]
          local i = base + x
          if fb[i] ~= col then fb[i] = col; changed = true end
        end
        if changed then dirty[dbase + s] = true; dirtyRow[row] = true end
      end
      return
    end
    for l = 1, 4 do mathL[l] = floor(cgadsub / 2 ^ (l - 1)) % 2 == 1 end
    mathL[5] = floor(cgadsub / 16) % 2 == 1; mathL[6] = floor(cgadsub / 32) % 2 == 1; mathL[7] = false
    local BR = BRT[bright]
    local opFull = sub_ and (half and OPHSUB or OPSUB) or (half and OPHADD or OPADD)
    local opPlain = sub_ and OPSUB or OPADD
    local anyMath = mathOn and prevMode ~= 3
    for s = 0, 31 do
      local changed = false
      for x = s * 8, s * 8 + 7 do
        local layer = mainL[x]
        local idx = mainC[x]
        local col
        if direct and layer == 1 then
          col = (idx % 8) * 4 + (floor(idx / 8) % 8) * 128 + floor(idx / 64) * 8192
        else col = cgram[idx] end
        local inWin = colWin and colWin[x] or false
        -- force main screen black
        if clipMode ~= 0 and (clipMode == 3 or (clipMode == 1) ~= inWin) then col = 0 end
        if anyMath and mathL[layer] and (prevMode == 0 or (prevMode == 1) == inWin) then
          local other, op = fixed, opFull
          if useSub then
            if subL[x] ~= 6 then other = cgram[subC[x]] else op = opPlain end -- sub backdrop: fixed colour, no halving
          end
          col = op[C5R[col] * 32 + C5R[other]] + op[C5G[col] * 32 + C5G[other]] * 32 + op[C5B[col] * 32 + C5B[other]] * 1024
        end
        if hiresOut then
          local sc = cgram[subC[x]] -- sub backdrop pixels hold index 0 = colour 0 in hi-res
          col = OPHADD[C5R[col] * 32 + C5R[sc]] + OPHADD[C5G[col] * 32 + C5G[sc]] * 32 + OPHADD[C5B[col] * 32 + C5B[sc]] * 1024
        end
        if bright < 15 then col = BR[C5R[col]] + BR[C5G[col]] * 32 + BR[C5B[col]] * 1024 end
        local i = base + x
        if fb[i] ~= col then fb[i] = col; changed = true end
      end
      if changed then dirty[dbase + s] = true; dirtyRow[row] = true end
    end
  end
  ppu.renderLine = renderLine
  function ppu.lines() return lines end
  function ppu.vblank()
    if R.inidisp < 128 then latch.oamAddr = (R.oamadd % 512) * 2 end
  end
  function ppu.invalidate()
    for i = 0, 256 * 239 - 1 do fb[i] = -1 end
    for i = 0, 32 * 239 - 1 do dirty[i] = true end
    for i = 0, 238 do dirtyRow[i] = true end
    for k in pairs(lineSig) do lineSig[k] = nil end
  end
  function ppu.getState()
    local function copy(t, n) local c = {} for i = 0, n - 1 do c[i] = t[i] end return c end
    local regs = {}
    for k, v in pairs(R) do
      if type(v) == "table" then regs[k] = { [0] = v[0], v[1], v[2], v[3] } else regs[k] = v end
    end
    local l = {}
    for k, v in pairs(latch) do l[k] = v end
    return { vram = copy(vram, 65536), cgram = copy(cgram, 256), oam = copy(oam, 544), regs = regs, latch = l }
  end
  function ppu.setState(st)
    for i = 0, 65535 do vram[i] = st.vram[i] end
    for i = 0, 255 do cgram[i] = st.cgram[i] end
    for i = 0, 543 do oam[i] = st.oam[i] end
    oamVer = oamVer + 1
    for k, v in pairs(st.regs) do
      if type(v) == "table" then for i = 0, 3 do R[k][i] = v[i] end else R[k] = v end
    end
    for k, v in pairs(st.latch) do latch[k] = v end
    for k in pairs(rc2) do rc2[k] = nil end
    for k in pairs(rc4) do rc4[k] = nil end
    for k in pairs(rc8) do rc8[k] = nil end
    lines = (R.setini % 8 >= 4) and 239 or 224
    memVer = memVer + 1
    for i = 0, 63 do vblk[i] = vblk[i] + 1 end
    for i = 0, 7 do vchunk[i] = vchunk[i] + 1 end
    for i = 0, 127 do sprV[i] = sprV[i] + 1 end
    cgV = cgV + 1
    regHash = regHash + 1
    ppu.invalidate()
  end
  return ppu
end
