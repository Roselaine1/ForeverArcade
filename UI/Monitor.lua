-- The TV: Rose's retro monitor casing from Tides Aloft around the game picture.
-- The window (`main`) is the picture: 256x240 units, scaled so one game pixel is exactly
-- n physical pixels (the biggest whole n that fits, or the size picked with the grip).
-- The casing is drawn in "design units" (bz physical pixels each) so it looks the same
-- thickness at any picture size; it shrinks with the picture only when the picture is too
-- narrow for the console under it. Also: power button with the CRT switch-off/on effect,
-- status light, volume knob, scanlines, resize grip and full screen.
local ADDON, FA = ...
local floor, max, min = math.floor, math.max, math.min

FA.BEZEL = {
  side = 54, top = 54, chin = 104, corner = 40, tile = 128, refW = 640, refH = 400,
  button = { x = 40, y = 58, r = 15 }, led = { x = 74, y = 58 }, knob = { x = 190, y = 58 },
  pieces = {
    tl = { x0 = -78, y0 = -78, w = 118, h = 118, u = 0.921875, v = 0.921875 },
    tr = { x0 = 600, y0 = -78, w = 118, h = 118, u = 0.921875, v = 0.921875 },
    top = { x0 = 40, y0 = -78, w = 128, h = 118, u = 1.000000, v = 0.921875 },
    left = { x0 = -78, y0 = 40, w = 118, h = 128, u = 0.921875, v = 1.000000 },
    right = { x0 = 600, y0 = 40, w = 118, h = 128, u = 0.921875, v = 1.000000 },
    bl = { x0 = -78, y0 = 360, w = 208, h = 168, u = 0.812500, v = 0.656250 },
    br = { x0 = 430, y0 = 360, w = 288, h = 168, u = 0.562500, v = 0.656250 },
    bottom = { x0 = 130, y0 = 360, w = 128, h = 168, u = 1.000000, v = 0.656250 },
    plate = { x0 = 252, y0 = 360, w = 136, h = 138, u = 0.531250, v = 0.539062 },
  },
}
local W, H = 256, 240
local INK = { beige = { 0.24, 0.22, 0.19 }, charcoal = { 0.78, 0.79, 0.81 }, black = { 0.72, 0.73, 0.75 } }

function FA.NewMonitor(main, opts)
  local BZ = FA.BEZEL
  local P = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Monitor\\"
  local KNOB = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Console\\"
  local db = opts.db
  local M = { parts = { casing = {} }, n = 1, b = 1, led = "play" }
  local casing = M.parts.casing
  local pieces, tiles = {}, {}
  local px1 = 1
  local L0 = main:GetFrameLevel()

  local casingF = CreateFrame("Frame", nil, main)      -- above the picture: rounded screen corners
  casingF:SetAllPoints(main)
  casingF:SetFrameLevel(L0 + 6)
  local fxF = CreateFrame("Frame", nil, main)          -- scanlines, between picture and casing
  fxF:SetAllPoints(main)
  fxF:SetFrameLevel(L0 + 5)

  local function colour() local c = db.casing or "beige"; return c end
  local function casingOn() return colour() ~= "off" and not db.fullscreen end
  M.casingOn = casingOn

  -- whole n and the casing's design-unit size (physical px) for the current settings
  local function choose(full)
    local pw, ph = GetPhysicalScreenSize()
    pw, ph = pw or 1920, ph or 1080
    local bz = ph / 1080 * 1.1
    local n
    if full then
      n = max(1, floor(min(pw / W, ph / H)))
    else
      local on = colour() ~= "off"
      local bw = on and BZ.side * 2 * bz or 0
      local bh = on and (BZ.top + BZ.chin + (opts.extraBottom or 0)) * bz or 0
      local fit = max(1, floor(min((pw * 0.96 - bw) / W, (ph * 0.94 - bh) / H)))
      M.maxN = fit
      local mode = db.pixelScale or "auto"
      if mode == "auto" then n = fit else n = max(1, min(fit, floor(tonumber(mode) or 1))) end
      if opts.minWidth and W * n / bz < opts.minWidth then bz = W * n / opts.minWidth end
    end
    return n, bz, pw, ph
  end

  local function q(v) return floor(v / px1 + 0.5) * px1 end
  local function place(t, name, x, y, w, h)
    local pc = BZ.pieces[name]
    t:SetTexture(P .. colour() .. "_" .. name, nil, nil, "LINEAR")
    t:SetTexCoord(0, pc.u, 0, pc.v)
    t:ClearAllPoints()
    local x0, y0 = q(x), q(y)
    t:SetPoint("TOPLEFT", main, "TOPLEFT", x0, -y0)
    t:SetSize(max(px1, q(x + w) - x0), max(px1, q(y + h) - y0))
    t:Show()
  end
  local function tex(sub)
    local t = casingF:CreateTexture(nil, "BACKGROUND", nil, sub or -6)
    return t
  end

  local function layoutCasing()
    for _, t in pairs(casing) do t:Hide() end
    local on = casingOn()
    M.parts.power:SetShown(on); M.parts.led:SetShown(on); M.parts.knob:SetShown(on)
    M.parts.plateText:SetShown(on); M.parts.grip:SetShown(on)
    M.parts.grip2:SetShown(not on and not db.fullscreen)
    if not on then return end
    local b = M.b
    local pc = BZ.pieces
    local function piece(name, x, y)
      if not pieces[name] then pieces[name] = tex(name == "plate" and -5 or -6); casing[name] = pieces[name] end
      place(pieces[name], name, x, y, pc[name].w * b, pc[name].h * b)
    end
    local function rx(name) return W + (pc[name].x0 - BZ.refW) * b end
    local function by(name) return H + (pc[name].y0 - BZ.refH) * b end
    piece("tl", pc.tl.x0 * b, pc.tl.y0 * b)
    piece("tr", rx("tr"), pc.tr.y0 * b)
    piece("bl", pc.bl.x0 * b, by("bl"))
    piece("br", rx("br"), by("br"))
    local n = 0
    local function strip(name, x0, y0, length, horiz)
      local step = q(BZ.tile * b)
      x0, y0, length = q(x0), q(y0), q(length)
      local pos = 0
      local p = pc[name]
      while pos < length - 0.01 do
        n = n + 1
        local t = tiles[n]
        if not t then t = tex(); tiles[n] = t; casing["tile" .. n] = t end
        local len = min(step, length - pos)
        local frac = len / step
        if horiz then
          place(t, name, x0 + pos, y0, len, p.h * b)
          t:SetTexCoord(0, frac * p.u, 0, p.v)
        else
          place(t, name, x0, y0 + pos, p.w * b, len)
          t:SetTexCoord(0, p.u, 0, frac * p.v)
        end
        pos = pos + len
      end
    end
    strip("top", BZ.corner * b, pc.top.y0 * b, W - 2 * BZ.corner * b, true)
    strip("left", pc.left.x0 * b, BZ.corner * b, H - 2 * BZ.corner * b, false)
    strip("right", rx("right"), BZ.corner * b, H - 2 * BZ.corner * b, false)
    local bx0, bx1 = (pc.bl.x0 + pc.bl.w) * b, rx("br")
    strip("bottom", bx0, by("bottom"), bx1 - bx0, true)
    piece("plate", W / 2 - pc.plate.w * b / 2, by("plate"))
    -- nameplate, power button, light, knob, grip
    local cy = -(H + BZ.button.y * b)
    local t = M.parts.plateText
    t:SetFont("Fonts\\ARIALN.TTF", max(4, 9 * b))
    local ink = INK[colour()] or INK.beige
    t:SetTextColor(ink[1], ink[2], ink[3], 1)
    t:ClearAllPoints(); t:SetPoint("CENTER", main, "TOPLEFT", W / 2, cy)
    local bt = M.parts.power
    bt:ClearAllPoints(); bt:SetSize(BZ.button.r * 2 * b, BZ.button.r * 2 * b)
    bt:SetPoint("CENTER", main, "TOPLEFT", BZ.button.x * b, cy)
    local led = M.parts.led
    led:ClearAllPoints(); led:SetSize(32 * b, 32 * b)
    led:SetPoint("CENTER", main, "TOPLEFT", BZ.led.x * b, cy)
    local k = M.parts.knob
    k:ClearAllPoints(); k:SetSize(32 * b, 32 * b)
    k:SetPoint("CENTER", main, "TOPLEFT", W - BZ.knob.x * b, cy)
    local g = M.parts.grip
    g:ClearAllPoints(); g:SetSize(16 * b, 16 * b)
    g:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", (BZ.side - 18) * b, -(BZ.chin - 18) * b)
  end

  -- keep the window on whole physical pixels
  function M.snap()
    if db.fullscreen then return end
    local l, t = main:GetLeft(), main:GetTop()
    if not l then return end
    main:ClearAllPoints()
    main:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", floor(l + 0.5), floor(t + 0.5))
  end
  -- remember where the window is (UIParent units, so it survives size changes)
  function M.savePos()
    if db.fullscreen then return end
    local l, t = main:GetLeft(), main:GetTop()
    if not l then return end
    local k = main:GetEffectiveScale() / UIParent:GetEffectiveScale()
    db.winPos = { l * k, t * k }
  end

  function M.apply()
    local full = db.fullscreen and true or false
    local n, bz, pw, ph = choose(full)
    M.n = n
    px1 = 1 / n
    M.b = bz / n
    local eff = n / (ph / 768)
    main:SetScale(eff / UIParent:GetEffectiveScale())
    local k = UIParent:GetEffectiveScale() / main:GetEffectiveScale()
    if full then
      main:SetFrameStrata("FULLSCREEN_DIALOG")
      main:SetClampedToScreen(false)
      main:SetHitRectInsets(0, 0, 0, 0)
      main:SetClampRectInsets(0, 0, 0, 0)
      main:ClearAllPoints()
      main:SetPoint("TOPLEFT", UIParent, "TOPLEFT", floor((pw / n - W) / 2), -floor((ph / n - H) / 2))
      M.parts.backdrop:Show()
    else
      M.parts.backdrop:Hide()
      main:SetFrameStrata("HIGH")
      main:SetClampedToScreen(true)
      local b = M.b
      local on = colour() ~= "off"
      local below = on and (BZ.chin + (opts.extraBottom or 0)) * b or 0
      local side, top = on and BZ.side * b or 0, on and BZ.top * b or 0
      main:SetHitRectInsets(-side, -side, -top, -below)
      main:SetClampRectInsets(-side, side, top, -below)
      main:ClearAllPoints()
      local p = db.winPos
      if p then
        main:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1] * k, p[2] * k)
      else
        main:SetPoint("CENTER", UIParent, "CENTER", 0, (below - top) / 2)
      end
      M.snap()
    end
    layoutCasing()
    M.setScanlines(db.scanlines)
    if M.layoutHook then M.layoutHook(n, M.b) end
    return n, M.b
  end

  -- status light
  function M.setLED(state)
    M.led = state
    local led = M.parts.led
    if state == "off" then led:SetVertexColor(0.2, 0.2, 0.2, 0.4)
    elseif state == "pause" then led:SetVertexColor(1, 0.65, 0.1, 1)
    else led:SetVertexColor(0.3, 1, 0.35, 1) end
  end

  -- CRT switch-off: the picture collapses to a bright line, then a dot (and back for on)
  local crt = CreateFrame("Frame", nil, main)
  crt:SetAllPoints(main)
  crt:SetFrameLevel(L0 + 5)
  crt.top = crt:CreateTexture(nil, "OVERLAY", nil, 1); crt.top:SetColorTexture(0, 0, 0, 1)
  crt.bot = crt:CreateTexture(nil, "OVERLAY", nil, 1); crt.bot:SetColorTexture(0, 0, 0, 1)
  crt.line = crt:CreateTexture(nil, "OVERLAY", nil, 3); crt.line:SetColorTexture(1, 1, 1, 1)
  crt.glow = crt:CreateTexture(nil, "OVERLAY", nil, 2); crt.glow:SetTexture(P .. "led"); crt.glow:SetBlendMode("ADD")
  crt:Hide()
  M.parts.crt = crt
  local function crtDraw(p)   -- p: 0 = full picture ... 1 = black
    local open = H * max(0, 1 - p / 0.55)
    local lineW = W * (p < 0.55 and 1 or max(0, 1 - (p - 0.55) / 0.35))
    crt.top:ClearAllPoints(); crt.top:SetPoint("TOPLEFT"); crt.top:SetPoint("TOPRIGHT"); crt.top:SetHeight(max(0.01, (H - open) / 2))
    crt.bot:ClearAllPoints(); crt.bot:SetPoint("BOTTOMLEFT"); crt.bot:SetPoint("BOTTOMRIGHT"); crt.bot:SetHeight(max(0.01, (H - open) / 2))
    crt.line:ClearAllPoints(); crt.line:SetPoint("CENTER"); crt.line:SetSize(max(0.01, lineW), max(px1, min(open, 3 * px1)))
    crt.line:SetAlpha(p < 0.9 and 1 or max(0, (1 - p) * 10))
    crt.glow:ClearAllPoints(); crt.glow:SetPoint("CENTER"); crt.glow:SetSize(max(1, lineW * 0.15 + 20), 40)
    crt.glow:SetAlpha(p > 0.5 and p < 0.95 and 0.8 or 0)
    if p >= 1 then crt.top:SetHeight(H / 2); crt.bot:SetHeight(H / 2) end
  end
  local crtT, crtLED
  function M.busy() return crtT ~= nil end
  function M.crt(off, done)
    if db.effects == false then
      if off then crtDraw(1); crt:Show() else crt:Hide() end
      if done then done() end
      return
    end
    crt:Show()
    if not crtT then crtLED = M.led end
    crtT = 0
    M.setLED("off")
    local dur = off and 0.45 or 0.35
    crtDraw(off and 0 or 1)
    crt:SetScript("OnUpdate", function(_, el)
      crtT = crtT + el
      local t = min(1, crtT / dur)
      crtDraw(off and t or (1 - t))
      if t >= 1 then
        crt:SetScript("OnUpdate", nil)
        crtT = nil
        if not off then crt:Hide() end
        M.setLED(crtLED or "play")
        if done then done() end
      end
    end)
  end
  -- stop an effect where it is (the picture shows again)
  function M.crtCancel()
    crt:SetScript("OnUpdate", nil); crt:Hide()
    if crtT then crtT = nil; M.setLED(crtLED or "play") end
  end
  function M.powerOff()
    if crtT then return end
    M.crt(true, function() main:Hide(); crt:Hide(); if opts.onPower then opts.onPower() end end)
  end

  -- scanlines over the picture
  local scan = fxF:CreateTexture(nil, "OVERLAY", nil, 7)
  scan:SetAllPoints(main)
  scan:Hide()
  M.parts.scan = scan
  function M.setScanlines(on)
    if on then
      scan:SetTexture(P .. "scanlines", "REPEAT", "REPEAT", "NEAREST")
      scan:SetTexCoord(0, W / 8, 0, H / 8)
      scan:Show()
    else
      scan:Hide()
    end
  end

  -- black behind the picture in full screen
  local backdrop = main:CreateTexture(nil, "BACKGROUND", nil, -8)
  backdrop:SetColorTexture(0, 0, 0, 1)
  backdrop:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
  backdrop:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0)
  backdrop:Hide()
  M.parts.backdrop = backdrop

  function M.isFull() return db.fullscreen and true or false end
  function M.setFullscreen(on)
    on = on and true or false
    if on == M.isFull() then return end
    if on then M.savePos() end
    db.fullscreen = on or nil
    M.apply()
  end

  -- controls on the casing
  local function tip(f, text)
    f:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(text, nil, nil, nil, nil, true); GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  local power = CreateFrame("Button", nil, main)
  power:SetFrameLevel(L0 + 12)
  power.hl = power:CreateTexture(nil, "HIGHLIGHT")
  power.hl:SetAllPoints(); power.hl:SetTexture(P .. "led"); power.hl:SetBlendMode("ADD"); power.hl:SetVertexColor(1, 1, 1, 0.25)
  power:SetScript("OnClick", function() M.powerOff() end)
  tip(power, "Power: switch off. The game pauses and keeps its save.")
  M.parts.power = power

  local led = casingF:CreateTexture(nil, "ARTWORK", nil, 1)
  led:SetTexture(P .. "led"); led:SetBlendMode("ADD")
  M.parts.led = led
  M.setLED("play")

  local plateText = casingF:CreateFontString(nil, "OVERLAY")
  plateText:SetFont("Fonts\\ARIALN.TTF", 9)
  plateText:SetText("FOREVER ARCADE")
  plateText:SetShadowColor(1, 1, 1, 0.35); plateText:SetShadowOffset(0.5, -0.5)
  M.parts.plateText = plateText

  -- volume knob: scroll or drag to turn it, click to mute
  local knob = CreateFrame("Button", nil, main)
  knob:SetFrameLevel(L0 + 12)
  local knobTex = knob:CreateTexture(nil, "ARTWORK")
  knobTex:SetAllPoints()
  knobTex:SetTexture(KNOB .. "knob")
  M.parts.knobTex = knobTex
  knob:EnableMouseWheel(true)
  knob:SetScript("OnMouseWheel", function(_, delta) if opts.onKnobTurn then opts.onKnobTurn(delta * 0.05) end end)
  knob:SetScript("OnMouseDown", function(self)
    local _, y0 = GetCursorPosition()
    local start = opts.knobLevel and opts.knobLevel() or 0
    self.dragged = false
    self:SetScript("OnUpdate", function()
      local _, y = GetCursorPosition()
      local _, ph = GetPhysicalScreenSize()
      local dy = (y - y0) * (ph or 1080) / 768          -- physical pixels moved up
      if not self.dragged and math.abs(dy) < 3 then return end
      self.dragged = true
      if opts.onKnobSet then opts.onKnobSet(start + dy / 200) end
    end)
  end)
  knob:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
  knob:SetScript("OnClick", function(self)
    if self.dragged then self.dragged = false; return end
    if opts.onKnob then opts.onKnob() end
  end)
  tip(knob, "Volume: scroll or drag up/down to turn it. Click to mute.")
  M.parts.knob = knob
  -- the pointer turns from 7 o'clock (silent or muted) to 5 o'clock (full)
  function M.setKnob(on, level)
    local v = on and (level or 1) or 0
    knobTex:SetRotation(math.rad((0.5 - v) * 270))
  end
  M.setKnob(true, 0.8)

  -- resize grip: drag to a whole picture size; double-click for the biggest that fits
  local function makeGrip()
    local g = CreateFrame("Button", nil, main)
    g:SetFrameLevel(L0 + 12)
    g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    g:SetAlpha(0.6)
    g:SetScript("OnMouseDown", function(self)
      M.savePos()
      self:SetScript("OnUpdate", function()
        local cx = GetCursorPosition()
        local _, ph = GetPhysicalScreenSize()
        local k = (ph or 1080) / 768
        local left = main:GetLeft() * main:GetEffectiveScale() * k
        local want = (cx * k - left) / W
        local n = max(1, min(M.maxN or 1, floor(want + 0.5)))
        if n ~= M.n then db.pixelScale = n; M.apply() end
      end)
    end)
    g:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil); M.savePos() end)
    g:SetScript("OnDoubleClick", function() db.pixelScale = "auto"; M.apply() end)
    tip(g, "Drag to resize (the picture stays sharp). Double-click for the biggest size that fits.")
    return g
  end
  M.parts.grip = makeGrip()
  local g2 = makeGrip()
  g2:SetSize(16, 16)
  g2:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 0)
  M.parts.grip2 = g2

  -- moving the window: drag the casing (the picture itself is the game's click area)
  main:SetMovable(true)
  main:EnableMouse(true)
  main:RegisterForDrag("LeftButton")
  main:SetScript("OnDragStart", function(self) if not db.fullscreen then self:StartMoving() end end)
  main:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); M.snap(); M.savePos() end)
  main:SetScript("OnMouseUp", function(self, button) if button == "RightButton" and opts.onMenu then opts.onMenu(self) end end)
  return M
end
