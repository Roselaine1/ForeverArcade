-- ForeverArcade screen renderer.
-- WoW can't upload pixels, so each 8-pixel strip of a scanline is drawn with a few textures:
-- one solid "base" colour plus one tinted 8x1 mask (from Media/masks.tga) per extra colour.
-- Only strips the PPU marked dirty are touched, so static screens cost almost nothing.
-- NES framebuffers hold palette indices (0-63); SNES ones hold 15-bit BGR colours.
local ADDON, FA = ...
local floor = math.floor

local MASK = "Interface\\AddOns\\" .. ADDON .. "\\Media\\masks"

-- NES palette (FCEUX default), 64 entries of 0xRRGGBB
local PAL = {
  0x747474, 0x24188C, 0x0000A8, 0x44009C, 0x8C0074, 0xA80010, 0xA40000, 0x7C0800,
  0x402C00, 0x004400, 0x005000, 0x003C14, 0x183C5C, 0x000000, 0x000000, 0x000000,
  0xBCBCBC, 0x0070EC, 0x2038EC, 0x8000F0, 0xBC00BC, 0xE40058, 0xD82800, 0xC84C0C,
  0x887000, 0x009400, 0x00A800, 0x009038, 0x008088, 0x000000, 0x000000, 0x000000,
  0xFCFCFC, 0x3CBCFC, 0x5C94FC, 0xCC88FC, 0xF478FC, 0xFC74B4, 0xFC7460, 0xFC9838,
  0xF0BC3C, 0x80D010, 0x4CDC48, 0x58F898, 0x00E8D8, 0x787878, 0x000000, 0x000000,
  0xFCFCFC, 0xA8E4FC, 0xC4D4FC, 0xD4C8FC, 0xFCC4FC, 0xFCC4D8, 0xFCBCB0, 0xFCD8A8,
  0xFCE4A0, 0xE0FCA0, 0xA8F0BC, 0xB0FCCC, 0x9CFCF0, 0xC4C4C4, 0x000000, 0x000000,
}
local R, G, B = {}, {}, {}
for i = 0, 63 do
  local c = PAL[i + 1]
  R[i] = floor(c / 65536) / 255
  G[i] = (floor(c / 256) % 256) / 255
  B[i] = (c % 256) / 255
end
FA.PaletteRGB = { R, G, B }

local TOP, BOT, POP = {}, {}, {}
for m = 0, 255 do
  TOP[m] = (m * 4 + 1) / 1024
  BOT[m] = (m * 4 + 3) / 1024
  local n, x = 0, m
  for _ = 1, 8 do n = n + x % 2; x = floor(x / 2) end
  POP[m] = n
end
local BITV = { [0] = 128, 64, 32, 16, 8, 4, 2, 1 }
local L5 = {}
for v = 0, 31 do L5[v] = v / 31 end

function FA.NewScreen(parent)
  local scr = CreateFrame("Frame", nil, parent)
  scr:SetSize(256, 240)
  local bg = scr:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 1)

  local strips = {}
  local fast = false
  local cols, masks = {}, {}
  local rgb15 = false   -- false: NES palette indices; true: SNES 15-bit colours
  local yoff, rows = 0, 240

  local function newTex(layer)
    local t = scr:CreateTexture(nil, "ARTWORK", nil, layer)
    t:SetTexture(MASK, "CLAMP", "CLAMP", "NEAREST")
    if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0) end
    t.m, t.c, t.shown = -1, -1, true
    return t
  end

  local function getStrip(s)
    local st = strips[s]
    if not st then st = { n = 0 }; strips[s] = st end
    return st
  end

  local function placeAll()
    for s, st in pairs(strips) do
      local y = floor(s / 32)
      local x0 = (s % 32) * 8
      for j = 1, #st do
        local t = st[j]
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", scr, "TOPLEFT", x0, -(y + yoff))
        t:SetSize(8, fast and 2 or 1)
      end
    end
  end

  local function drawStrip(fb, s, h)
    local y = floor(s / 32)
    local x0 = (s % 32) * 8
    local i0 = y * 256 + x0
    local n = 0
    local blank = rgb15 and 0 or 15
    for k = 0, 7 do
      local c = fb[i0 + k]
      if c < 0 then c = blank end
      local j = 1
      while j <= n and cols[j] ~= c do j = j + 1 end
      if j > n then n = j; cols[j] = c; masks[j] = 0 end
      masks[j] = masks[j] + BITV[k]
    end
    -- the most common colour becomes the full-width base layer
    local best, bp = 1, POP[masks[1]]
    for j = 2, n do if POP[masks[j]] > bp then best, bp = j, POP[masks[j]] end end
    if best ~= 1 then cols[1], cols[best] = cols[best], cols[1]; masks[best] = masks[1] end
    masks[1] = 255
    local st = getStrip(s)
    for j = 1, n do
      local t = st[j]
      if not t then
        t = newTex(j == 1 and 0 or 1)
        t:SetPoint("TOPLEFT", scr, "TOPLEFT", x0, -(y + yoff))
        t:SetSize(8, h)
        st[j] = t
      end
      local m, c = masks[j], cols[j]
      if t.m ~= m then t:SetTexCoord(0, 1, TOP[m], BOT[m]); t.m = m end
      if t.c ~= c then
        if rgb15 then t:SetVertexColor(L5[c % 32], L5[floor(c / 32) % 32], L5[floor(c / 1024)])
        else t:SetVertexColor(R[c], G[c], B[c]) end
        t.c = c
      end
      if not t.shown then t:Show(); t.shown = true end
    end
    for j = n + 1, st.n do
      local t = st[j]
      if t.shown then t:Hide(); t.shown = false end
    end
    st.n = n
  end

  -- Draw every dirty strip. In fast mode only even scanlines are drawn, at double height.
  -- only rows the PPU flagged are looked at (most rows don't change from one frame to the next)
  function scr.draw(ppu)
    local fb, dirty, dirtyRow = ppu.fb, ppu.dirty, ppu.dirtyRow
    local h = fast and 2 or 1
    local count = 0
    for y = 0, rows - 1 do
      if not dirtyRow or dirtyRow[y] then
        if dirtyRow then dirtyRow[y] = false end
        local s0 = y * 32
        local skip = fast and y % 2 == 1
        for s = s0, s0 + 31 do
          if dirty[s] then
            dirty[s] = false
            if not skip then drawStrip(fb, s, h); count = count + 1 end
          end
        end
      end
    end
    return count
  end

  function scr.setFast(on, ppu)
    if on == fast then return end
    fast = on
    for s, st in pairs(strips) do
      if fast and floor(s / 32) % 2 == 1 then
        for j = 1, #st do if st[j].shown then st[j]:Hide(); st[j].shown = false end end
        st.n = 0
      end
    end
    placeAll()
    if ppu then ppu.invalidate() end
  end
  function scr.isFast() return fast end

  -- kind "NES" (240 lines, palette indices) or "SNES" (224 or 239 lines, 15-bit colour).
  -- 224-line pictures are centred in the 240-line area.
  function scr.setSystem(kind, height)
    local wantRgb = kind == "SNES"
    height = height or 240
    local off = floor((240 - height) / 2)
    if wantRgb == rgb15 and height == rows and off == yoff then return false end
    if wantRgb ~= rgb15 then
      for _, st in pairs(strips) do for j = 1, #st do st[j].c = -1 end end
    end
    rgb15, rows, yoff = wantRgb, height, off
    for s, st in pairs(strips) do
      if floor(s / 32) >= rows then
        for j = 1, #st do if st[j].shown then st[j]:Hide(); st[j].shown = false end end
        st.n = 0
      end
    end
    placeAll()
    return true
  end

  function scr.clear()
    for _, st in pairs(strips) do
      for j = 1, #st do if st[j].shown then st[j]:Hide(); st[j].shown = false end end
      st.n = 0
    end
  end

  return scr
end
