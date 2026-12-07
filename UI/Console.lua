-- The console the TV stands on: an original, generic deck with a cartridge slot on top,
-- a green status display, RESET/PAUSE/SAVE/LOAD buttons, a TURBO switch, two controller
-- ports and a badge with the system's shorthand name ("NES", "SNES").
-- Sizes are design units (see UI/ConsoleArt.lua, drawn by tools/build_console_art.py);
-- the TV (UI/Monitor.lua) says how many window units one design unit is (b).
-- Nothing here runs every frame except while the cartridge moves or a message is shown.
local ADDON, FA = ...
local floor, max, min = math.floor, math.max, math.min

local INK = { beige = { 84, 78, 66 }, charcoal = { 196, 198, 204 }, black = { 176, 178, 184 } }
local BADGE = { beige = { { 96, 90, 76 }, { 235, 228, 205 } }, charcoal = { { 156, 158, 164 }, { 28, 29, 31 } },
                black = { { 128, 130, 136 }, { 8, 8, 10 } } }
local GREEN = { 0.35, 1, 0.47 }
local FONT_TEXT = "Fonts\\ARIALN.TTF"
local FONT_BADGE = "Fonts\\FRIZQT__.TTF"

-- timings (seconds) and distances (design units) of the cartridge
local FADE, DROP, CLUNK, RISE = 0.15, 0.35, 0.08, 0.25
local LIFT = 80

function FA.NewConsole(main, M, db)
  local A = FA.CONSOLE_ART
  local D = A.dir
  local C = { on = {}, parts = {}, b = 1 }
  local parts = C.parts
  local L0 = main:GetFrameLevel()
  local b, px1 = 1, 1
  local hidden = false
  local DW = 0                      -- deck body width (window units)
  local SLOT_LINE = 8               -- where the cartridge disappears into the slot (design units below the deck top)
  local CART_X = A.slotX + (A.slotW - A.parts.cart.w) / 2

  local function colour() local c = db.casing or "beige"; if c == "off" then c = "beige" end; return c end
  local function rgb(c) return c[1] / 255, c[2] / 255, c[3] / 255 end
  local function texFor(t, name)
    local p = A.parts[name]
    t:SetTexture(D .. name)
    t:SetTexCoord(0, p.w * A.texel / p.tw, 0, p.h * A.texel / p.th)
  end

  -- the deck: a frame that stands right under the TV's chin; it dips a pixel on a clunk
  local con = CreateFrame("Frame", nil, main)
  con:SetFrameLevel(L0 + 8)
  parts.deck = con
  local dip = 0
  local deckTex = {}
  parts.deckTex = deckTex

  local function anchorDeck()
    con:ClearAllPoints()
    con:SetPoint("TOPLEFT", main, "TOPLEFT", -A.overhang * b, -(240 + A.below * b) - dip * px1)
    con:SetSize(DW, A.deckH * b)
  end

  local slotTex = con:CreateTexture(nil, "ARTWORK", nil, 1)
  local slotBtn = CreateFrame("Button", nil, con)
  slotBtn:SetFrameLevel(con:GetFrameLevel() + 3)
  parts.slot = slotBtn
  local function games() if C.on.games then C.on.games() end end
  slotBtn:SetScript("OnClick", games)

  local display = con:CreateTexture(nil, "ARTWORK", nil, 1)
  local dispFrame = CreateFrame("Frame", nil, con)
  dispFrame:SetFrameLevel(con:GetFrameLevel() + 2)
  parts.display = dispFrame
  display:SetAllPoints(dispFrame)
  local dispText = dispFrame:CreateFontString(nil, "OVERLAY")
  dispText:SetFont(FONT_TEXT, 13)
  dispText:SetJustifyH("LEFT")
  dispText:SetTextColor(GREEN[1], GREEN[2], GREEN[3], 1)
  parts.displayText = dispText

  local badge = con:CreateFontString(nil, "OVERLAY")
  badge:SetFont(FONT_BADGE, 16)
  badge:SetJustifyH("RIGHT")
  parts.badge = badge

  -- cartridge: drawn over the deck, cut off at the slot line
  local cartF = CreateFrame("Button", nil, con)
  cartF:SetFrameLevel(con:GetFrameLevel() + 1)
  cartF:SetScript("OnClick", games)
  local cart = cartF:CreateTexture(nil, "ARTWORK")
  parts.cart = cart
  local cartLabel = cartF:CreateFontString(nil, "OVERLAY")
  cartLabel:SetFont(FONT_BADGE, 10)
  cartLabel:SetTextColor(0.98, 0.9, 0.47, 1)
  parts.cartLabel = cartLabel
  local cartTitle, cartY = nil, -A.cartRest   -- top of the cartridge, design units below the deck top
  C.cartY = cartY

  local function placeCart()
    C.cartY = cartY
    if not cartTitle then cartF:Hide(); return end
    local p = A.parts.cart
    local vis = min(p.h, SLOT_LINE - cartY)
    if vis <= 0 then cartF:Hide(); return end
    cartF:Show()
    cartF:ClearAllPoints()
    cartF:SetPoint("TOPLEFT", con, "TOPLEFT", CART_X * b, -cartY * b)
    cartF:SetSize(p.w * b, p.h * b)
    cart:SetTexture(D .. "cart")
    cart:SetTexCoord(0, p.w * A.texel / p.tw, 0, vis * A.texel / p.th)
    cart:ClearAllPoints()
    cart:SetPoint("TOPLEFT", cartF, "TOPLEFT", 0, 0)
    cart:SetSize(p.w * b, vis * b)
    cartLabel:SetFont(FONT_BADGE, max(4, 10 * b))
    cartLabel:ClearAllPoints()
    cartLabel:SetPoint("CENTER", cartF, "TOPLEFT", p.w / 2 * b, -40 * b)
    cartLabel:SetWidth((p.w - 30) * b)
    cartLabel:SetShown(cartY + 58 <= SLOT_LINE)
  end

  -- buttons, switch and ports
  local function label(parent, text)
    local f = con:CreateFontString(nil, "OVERLAY")
    f:SetFont(FONT_TEXT, 7)
    f:SetText(text)
    f.part = parent
    return f
  end
  local labels = {}
  local function tip(f, text)
    f:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(text, nil, nil, nil, nil, true); GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  local paused = false
  local function makeButton(key, text, tipText)
    local bt = CreateFrame("Button", nil, con)
    bt:SetFrameLevel(con:GetFrameLevel() + 3)
    local t = bt:CreateTexture(nil, "ARTWORK")
    t:SetAllPoints()
    bt.tex = t
    bt.down = false
    bt:SetScript("OnMouseDown", function(self) self.down = true; C.skin() end)
    bt:SetScript("OnMouseUp", function(self) self.down = false; C.skin() end)
    bt:SetScript("OnClick", function() if C.on[key] then C.on[key]() end end)
    tip(bt, tipText)
    parts[key] = bt
    labels[#labels + 1] = label(bt, text)
    return bt
  end
  tip(slotBtn, "Cartridge slot: pick a game.")
  tip(cartF, "Pick another game.")
  makeButton("reset", "RESET", "Reset: restart the game, like the console's reset button.")
  makeButton("pause", "PAUSE", "Pause or resume.")
  makeButton("save", "SAVE", "Save state: keep the game exactly as it is now (F5).")
  makeButton("load", "LOAD", "Load the last save state (F9).")
  parts.pauseTex = parts.pause.tex

  local turbo = CreateFrame("Button", nil, con)
  turbo:SetFrameLevel(con:GetFrameLevel() + 3)
  local turboTex = turbo:CreateTexture(nil, "ARTWORK"); turboTex:SetAllPoints()
  parts.turbo, parts.turboTex = turbo, turboTex
  turbo:SetScript("OnClick", function() if C.on.turbo then C.on.turbo() end end)
  tip(turbo, "Turbo: draw every other line (doubled). Use it if a game runs slowly.")
  labels[#labels + 1] = label(turbo, "TURBO")
  local turboOn = false

  local plugs = {}
  local function makePort(key, n, tipText)
    local pt = CreateFrame("Button", nil, con)
    pt:SetFrameLevel(con:GetFrameLevel() + 3)
    local t = pt:CreateTexture(nil, "ARTWORK"); t:SetAllPoints()
    pt.tex = t
    local plug = pt:CreateTexture(nil, "OVERLAY", nil, 2)
    plugs[key] = plug
    pt:SetScript("OnClick", function() if C.on[key] then C.on[key]() end end)
    tip(pt, tipText)
    parts[key] = pt
    labels[#labels + 1] = label(pt, tostring(n))
    return pt
  end
  makePort("port1", 1, "Port 1: player 1 (keyboard or gamepad).")
  makePort("port2", 2, "Port 2: click to plug in a second controller (two players), or the light gun for NES games.")
  parts.plug1, parts.plug2 = plugs.port1, plugs.port2
  local port2 = "empty"

  -- on-screen messages (full screen, or with the casing off)
  local osdF = CreateFrame("Frame", nil, main)
  osdF:SetAllPoints(main)
  osdF:SetFrameLevel(L0 + 5)
  local osd = osdF:CreateFontString(nil, "OVERLAY")
  osd:SetFont(FONT_BADGE, 12, "OUTLINE")
  osd:SetTextColor(GREEN[1], GREEN[2], GREEN[3], 1)
  osd:SetShadowColor(0, 0, 0, 1); osd:SetShadowOffset(1, -1)
  osd:SetJustifyH("LEFT")
  osd:SetPoint("TOPLEFT", main, "TOPLEFT", 8, -8)
  osd:Hide()
  parts.osd = osd

  function C.skin()
    local c = colour()
    for _, k in ipairs({ "reset", "pause", "save", "load" }) do
      local bt = parts[k]
      local down = bt.down or (k == "pause" and paused)
      texFor(bt.tex, c .. (down and "_button_down" or "_button_up"))
    end
    texFor(turboTex, c .. (turboOn and "_turbo_on" or "_turbo_off"))
    texFor(parts.port1.tex, c .. "_port")
    texFor(parts.port2.tex, c .. "_port")
    texFor(plugs.port1, "plug_pad")
    if port2 == "empty" then plugs.port2:Hide() else plugs.port2:Show(); texFor(plugs.port2, port2 == "gun" and "plug_gun" or "plug_pad") end
    texFor(slotTex, c .. "_slot")
    texFor(display, c .. "_display")
    local ink = INK[c]
    for _, f in ipairs(labels) do f:SetTextColor(rgb(ink)) end
    local bc = BADGE[c]
    badge:SetTextColor(rgb(bc[1])); badge:SetShadowColor(bc[2][1] / 255, bc[2][2] / 255, bc[2][3] / 255, 1)
  end

  -- lay everything out for window units per design unit `bb` (called by the TV)
  function C.layout(n, bb)
    b, px1 = bb, 1 / n
    C.b = b
    hidden = not M.casingOn()
    con:SetShown(not hidden)
    if hidden then
      -- hidden frames get no updates: finish a moving cartridge now so its game still starts
      if C.finish then C.finish() end
      return
    end
    DW = 256 + 2 * A.overhang * b
    anchorDeck()
    local c = colour()
    -- deck body: left cap, tiled middle, right cap (the right cap carries the shadow)
    local p = A.parts[c .. "_deck"]
    local cap, mid, H = A.cap, A.mid, A.deckH + A.shadow
    local total = DW + 4 * b
    local k = 0
    local function piece(x, w, u0, u1)
      k = k + 1
      local t = deckTex[k]
      if not t then t = con:CreateTexture(nil, "BACKGROUND", nil, -4); deckTex[k] = t end
      t:SetTexture(D .. c .. "_deck")
      t:SetTexCoord(u0 * A.texel / p.tw, u1 * A.texel / p.tw, 0, H * A.texel / p.th)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", con, "TOPLEFT", x, 0)
      t:SetSize(w, H * b)
      t:Show()
    end
    piece(0, cap * b, 0, cap)
    local x, stop = cap * b, total - cap * b
    while x < stop - 0.001 do
      local w = min(mid * b, stop - x)
      piece(x, w, cap, cap + w / b)
      x = x + w
    end
    piece(stop, cap * b, cap + mid, cap * 2 + mid)
    for i = k + 1, #deckTex do deckTex[i]:Hide() end
    -- slot and display
    slotTex:ClearAllPoints(); slotTex:SetPoint("TOPLEFT", con, "TOPLEFT", A.slotX * b, -3 * b)
    slotTex:SetSize(A.slotW * b, 10 * b)
    slotBtn:ClearAllPoints(); slotBtn:SetPoint("TOPLEFT", con, "TOPLEFT", A.slotX * b, 0)
    slotBtn:SetSize(A.slotW * b, 15 * b)
    dispFrame:ClearAllPoints(); dispFrame:SetPoint("TOPLEFT", con, "TOPLEFT", A.displayX * b, -A.displayY * b)
    dispFrame:SetSize(184 * b, 34 * b)
    dispText:SetFont(FONT_TEXT, max(4, 13 * b))
    dispText:ClearAllPoints(); dispText:SetPoint("LEFT", dispFrame, "LEFT", 10 * b, 0)
    dispText:SetWidth(164 * b)
    -- right-hand cluster, measured from the deck's right edge
    local right = DW / b
    local function at(f, cx, w, h)
      f:ClearAllPoints()
      f:SetPoint("CENTER", con, "TOPLEFT", cx * b, -A.partY * b)
      f:SetSize(w * b, h * b)
    end
    badge:SetFont(FONT_BADGE, max(5, 16 * b))
    badge:SetShadowOffset(0.8 * b, -0.8 * b)
    badge:ClearAllPoints(); badge:SetPoint("RIGHT", con, "TOPLEFT", (right - 24) * b, -A.partY * b)
    badge:SetSize(52 * b, 20 * b)
    local x2 = right - 24 - 52 - 18
    at(parts.port2, x2, 24, 18)
    at(parts.port1, x2 - 30, 24, 18)
    at(parts.turbo, x2 - 30 - 38, 30, 16)
    local bx = x2 - 30 - 38 - 40
    for _, key in ipairs({ "load", "save", "pause", "reset" }) do
      at(parts[key], bx, 36, 20); bx = bx - A.spacing
    end
    for _, f in ipairs(labels) do
      f:SetFont(FONT_TEXT, max(4, 7 * b))
      f:ClearAllPoints()
      local cx = select(4, f.part:GetPoint(1)) or 0
      if f.part == parts.port1 or f.part == parts.port2 then cx = cx - 6 * b end   -- clear of the plug's cable
      f:SetPoint("CENTER", con, "TOPLEFT", cx, -A.labelY * b)
    end
    for key, plug in pairs(plugs) do
      plug:ClearAllPoints()
      plug:SetPoint("TOP", parts[key], "CENTER", 0, 6 * b)
      plug:SetSize(18 * b, 34 * b)
    end
    C.skin()
    placeCart()
  end
  M.layoutHook = function(n, bb) C.layout(n, bb) end

  -- ------------------------------------------------------------ state shown on the hardware
  local base, flashLeft = "", 0
  local timer = CreateFrame("Frame", nil, con:GetParent())
  local function osdMode() return hidden or M.isFull() or not M.casingOn() end
  function C.setDisplay(text)
    base = text or ""
    if flashLeft <= 0 then dispText:SetText(base) end
  end
  function C.flash(text, secs)
    flashLeft = secs or 2.5
    if osdMode() then osd:SetText(text); osd:Show() else dispText:SetText(text) end
    timer:SetScript("OnUpdate", function(_, el)
      flashLeft = flashLeft - el
      if flashLeft <= 0 then
        timer:SetScript("OnUpdate", nil)
        osd:Hide()
        dispText:SetText(base)
      end
    end)
  end
  function C.setBadge(text) badge:SetText(text or "") end
  function C.setTurbo(on) turboOn = on and true or false; C.skin() end
  function C.setPaused(on) paused = on and true or false; C.skin() end
  function C.setPort2(state) port2 = state or "empty"; C.skin() end

  -- ------------------------------------------------------------ the cartridge
  local anim, pending = nil, nil   -- pending: the moving cartridge's callback
  local function setDip(v)
    if dip ~= v then dip = v; if not hidden then anchorDeck() end end
  end
  function C.cartTitle() return cartTitle end
  function C.animating() return anim ~= nil end
  function C.setCart(title)
    cartTitle = title
    cartY = -A.cartRest
    cartF:SetAlpha(1)
    cartLabel:SetText(title or "")
    placeCart()
  end
  function C.cancel()
    cartF:SetScript("OnUpdate", nil)
    anim, pending = nil, nil
    setDip(0)
    C.setCart(cartTitle)
  end
  -- jump a moving cartridge to its end and run its callback
  function C.finish()
    if not anim then return end
    local was, cb = anim, pending
    C.cancel()
    if was == "eject" then C.setCart(nil) end
    if cb then cb() end
  end
  local function instant() return db.effects == false or M.isFull() or hidden end
  local function clunkSound()
    if db.sound ~= false and PlaySound and SOUNDKIT then
      pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856, FA.SOUND_CHANNEL)
    end
  end

  function C.insert(title, onLanded)
    C.cancel()
    cartTitle = title
    cartLabel:SetText(title or "")
    if instant() then
      C.setCart(title)
      if onLanded then onLanded() end
      return
    end
    local rest = -A.cartRest
    local t = 0
    anim, pending = "insert", onLanded
    cartY = rest - LIFT; cartF:SetAlpha(0); placeCart()
    cartF:SetScript("OnUpdate", function(_, el)
      if db.effects == false or M.isFull() then   -- switched off mid-way: land now
        C.cancel(); if onLanded then onLanded() end; return
      end
      t = t + el
      if t < FADE then
        cartF:SetAlpha(t / FADE)
      elseif t < FADE + DROP then
        cartF:SetAlpha(1)
        local u = (t - FADE) / DROP
        cartY = rest - LIFT + LIFT * u * u
      elseif t < FADE + DROP + CLUNK then
        if cartY ~= rest then cartY = rest; clunkSound() end
        setDip(1)
      else
        cartF:SetScript("OnUpdate", nil)
        anim, pending = nil, nil
        cartY = rest
        setDip(0)
        placeCart()
        if onLanded then onLanded() end
        return
      end
      placeCart()
    end)
  end

  function C.eject(onGone)
    C.cancel()
    if not cartTitle or instant() then
      C.setCart(nil)
      if onGone then onGone() end
      return
    end
    local rest = -A.cartRest
    local t = 0
    anim, pending = "eject", onGone
    cartF:SetScript("OnUpdate", function(_, el)
      t = t + el
      local u = min(1, t / RISE)
      cartY = rest - LIFT * (1 - (1 - u) * (1 - u))
      cartF:SetAlpha(1 - u)
      placeCart()
      if u >= 1 then
        cartF:SetScript("OnUpdate", nil)
        anim, pending = nil, nil
        C.setCart(nil)
        if onGone then onGone() end
      end
    end)
  end

  return C
end
