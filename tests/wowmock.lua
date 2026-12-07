-- WoW UI API mock: enough to load Forever Arcade and drive it like the real client.
-- Frames lay out like the client: anchors, sizes and scales resolve to screen positions
-- ("base units" are units at effective scale 1: the screen is 768 of them tall), so layout
-- can be tested (MOCK.rect gives physical pixels) and drawn (tests/wowshot.py).
local noop = function() end
local frames = {}
MOCK = { frames = frames, textures = {}, fonts = {}, calls = 0, addons = {}, chat = {}, made = 0,
         screen = { pw = 1920, ph = 1080, ui = 1 } }

local Object = {}
local function newObject(kind, parent)
  MOCK.made = MOCK.made + 1
  local o = { _kind = kind, _parent = parent, _scripts = {}, _shown = true, _w = 0, _h = 0, _points = {},
              _anch = {}, _alpha = 1, _order = MOCK.made }
  return setmetatable(o, Object)
end
Object.__index = function(self, k)
  local m = rawget(Object, k)
  if m then return m end
  if type(k) == "string" and k:sub(1, 1) == "_" then return nil end
  if type(k) == "string" and k:sub(1, 1):match("%u") == nil then return nil end
  return function() MOCK.calls = MOCK.calls + 1 end
end
function Object:SetScript(n, f) self._scripts[n] = f end
function Object:GetScript(n) return self._scripts[n] end
function Object:HookScript(n, f)
  local old = self._scripts[n]
  self._scripts[n] = old and function(...) old(...); f(...) end or f
end
function Object:Show() local was = self._shown; self._shown = true; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end; MOCK.calls = MOCK.calls + 1 end
function Object:Hide() local was = self._shown; self._shown = false; if was and self._scripts.OnHide then self._scripts.OnHide(self) end; MOCK.calls = MOCK.calls + 1 end
function Object:SetShown(s) if s then self:Show() else self:Hide() end end
function Object:IsShown() return self._shown end
function Object:IsVisible()
  local o = self
  while o do if not o._shown then return false end; o = o._parent end
  return true
end
function Object:SetSize(w, h) self._w, self._h = w, h or w; MOCK.calls = MOCK.calls + 1 end
function Object:SetWidth(w) self._w = w end
function Object:SetHeight(h) self._h = h end
function Object:GetParent() return self._parent end
function Object:SetParent(p) self._parent = p end

-- ---------------------------------------------------------------- layout
local XP = { TOPLEFT = "L", LEFT = "L", BOTTOMLEFT = "L", TOP = "C", CENTER = "C", BOTTOM = "C",
             TOPRIGHT = "R", RIGHT = "R", BOTTOMRIGHT = "R" }
local YP = { TOPLEFT = "T", TOP = "T", TOPRIGHT = "T", LEFT = "C", CENTER = "C", RIGHT = "C",
             BOTTOMLEFT = "B", BOTTOM = "B", BOTTOMRIGHT = "B" }

function Object:SetPoint(p, rel, rp, x, y)
  if type(rel) == "number" then rel, rp, x, y = nil, nil, rel, rp
  elseif type(rp) == "number" then rp, x, y = nil, rp, x end
  if type(rel) == "string" then rel = _G[rel] end
  rel = rel or self._parent
  rp = rp or p
  local a = self._anch[p]
  if not a then
    a = { p, 0, 0 }
    self._anch[p] = a
    self._points[#self._points + 1] = a
  end
  a[2], a[3], a.rel, a.rp = x or 0, y or 0, rel, rp
  MOCK.calls = MOCK.calls + 1
end
function Object:SetAllPoints(rel)
  self:ClearAllPoints()
  rel = rel or self._parent
  self:SetPoint("TOPLEFT", rel, "TOPLEFT", 0, 0)
  self:SetPoint("BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0)
end
function Object:ClearAllPoints() self._points = {}; self._anch = {} end
function Object:GetNumPoints() return #self._points end
function Object:GetPoint(i)
  local a = self._points[i or 1]
  if not a then return "CENTER", nil, "CENTER", 0, 0 end
  return a[1], a.rel, a.rp, a[2], a[3]
end

function Object:SetScale(s) self._scale = s end
function Object:GetScale() return self._scale or 1 end
function Object:GetEffectiveScale()
  if self._kind == "Texture" or self._kind == "FontString" then return self._parent:GetEffectiveScale() end
  if self == UIParent then return MOCK.screen.ui end
  local p = self._parent
  return (self._scale or 1) * (p and p:GetEffectiveScale() or 1)
end

local function textSize(o)
  local size = (o._font and o._font[2]) or 12
  local s = tostring(o._text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local lines, longest = 1, 0
  for line in (s .. "\n"):gmatch("(.-)\n") do
    longest = math.max(longest, #line); lines = lines + 1
  end
  return longest * size * 0.55, (lines - 1) * size * 1.15
end

-- absolute rect in base units: left, bottom, right, top (nil when unplaced)
local function absRect(o, depth)
  depth = (depth or 0) + 1
  if depth > 60 then error("anchor loop") end
  local S = MOCK.screen
  if o == UIParent or (o._kind ~= "Texture" and o._kind ~= "FontString" and not o._parent and #o._points == 0) then
    if o == UIParent then return 0, 0, 768 * S.pw / S.ph, 768 end
  end
  if #o._points == 0 then return nil end
  local e = o:GetEffectiveScale()
  local w, h = o._w or 0, o._h or 0
  if o._kind == "FontString" and (w == 0 or h == 0) then
    local tw, th = textSize(o)
    if w == 0 then w = tw end
    if h == 0 then h = th end
  end
  w, h = w * e, h * e
  local xs, ys = {}, {}
  for _, a in ipairs(o._points) do
    local rel = a.rel or UIParent
    local l, b, r, t = absRect(rel, depth)
    if not l then return nil end
    local rx = (XP[a.rp] == "L" and l) or (XP[a.rp] == "R" and r) or (l + r) / 2
    local ry = (YP[a.rp] == "B" and b) or (YP[a.rp] == "T" and t) or (b + t) / 2
    xs[XP[a[1]]] = rx + a[2] * e
    ys[YP[a[1]]] = ry + a[3] * e
  end
  local L, R, B, T
  if xs.L and xs.R then L, R = xs.L, xs.R
  elseif xs.L then L, R = xs.L, xs.L + w
  elseif xs.R then L, R = xs.R - w, xs.R
  else L = (xs.C or 0) - w / 2; R = L + w end
  if ys.B and ys.T then B, T = ys.B, ys.T
  elseif ys.B then B, T = ys.B, ys.B + h
  elseif ys.T then B, T = ys.T - h, ys.T
  else B = (ys.C or 0) - h / 2; T = B + h end
  return L, B, R, T
end
MOCK.absRect = absRect
function Object:GetLeft() local l = absRect(self); return l and l / self:GetEffectiveScale() end
function Object:GetRight() local l, b, r = absRect(self); return r and r / self:GetEffectiveScale() end
function Object:GetBottom() local l, b = absRect(self); return b and b / self:GetEffectiveScale() end
function Object:GetTop() local l, b, r, t = absRect(self); return t and t / self:GetEffectiveScale() end
function Object:GetCenter()
  local l, b, r, t = absRect(self)
  if not l then return nil end
  local e = self:GetEffectiveScale()
  return (l + r) / 2 / e, (b + t) / 2 / e
end
function Object:GetWidth()
  if self == UIParent then local l, b, r = absRect(self); return r / self:GetEffectiveScale() end
  local a = self._anch
  if (a.TOPLEFT or a.LEFT or a.BOTTOMLEFT) and (a.TOPRIGHT or a.RIGHT or a.BOTTOMRIGHT) then
    local l, b, r = absRect(self); if l then return (r - l) / self:GetEffectiveScale() end
  end
  return self._w
end
function Object:GetHeight()
  if self == UIParent then local l, b, r, t = absRect(self); return t / self:GetEffectiveScale() end
  local a = self._anch
  if (a.TOPLEFT or a.TOP or a.TOPRIGHT) and (a.BOTTOMLEFT or a.BOTTOM or a.BOTTOMRIGHT) then
    local l, b, r, t = absRect(self); if l then return (t - b) / self:GetEffectiveScale() end
  end
  return self._h
end
function Object:GetSize() return self:GetWidth(), self:GetHeight() end
-- physical pixels: left, bottom, width, height
function MOCK.rect(o)
  local l, b, r, t = absRect(o)
  if not l then return nil end
  local k = MOCK.screen.ph / 768
  return l * k, b * k, (r - l) * k, (t - b) * k
end
function MOCK.setScreen(pw, ph, ui)
  MOCK.screen.pw, MOCK.screen.ph, MOCK.screen.ui = pw, ph, ui or 1
end
function GetPhysicalScreenSize() return MOCK.screen.pw, MOCK.screen.ph end
function Object:IsMouseOver()
  local l, b, r, t = absRect(self)
  if not l or not self:IsVisible() then return false end
  local cx, cy = MOCK.cursor[1], MOCK.cursor[2]
  return cx >= l and cx <= r and cy >= b and cy <= t
end

-- ---------------------------------------------------------------- strata, levels, alpha
function Object:SetFrameStrata(s) self._strata = s end
function Object:GetFrameStrata()
  local o = self
  while o do if o._strata then return o._strata end; o = o._parent end
  return "MEDIUM"
end
function Object:SetFrameLevel(n) self._level = n end
function Object:GetFrameLevel()
  if self._level then return self._level end
  local p = self._parent
  if not p or p == UIParent then return 1 end
  return p:GetFrameLevel() + 1
end
function Object:SetAlpha(a) self._alpha = a end
function Object:GetAlpha() return self._alpha end
function Object:GetEffectiveAlpha()
  local a, o = 1, self
  while o do a = a * (o._alpha or 1); o = o._parent end
  return a
end
function Object:SetDrawLayer(layer, sub) self._layer = layer; self._sub = sub or self._sub end
function Object:GetDrawLayer() return self._layer, self._sub end
function Object:SetHitRectInsets(l, r, t, b) self._hit = { l, r, t, b } end
function Object:SetClampRectInsets(l, r, t, b) self._clampIn = { l, r, t, b } end
function Object:SetClampedToScreen(on) self._clamped = on end
function Object:SetResizeBounds(a, b, c, d) self._bounds = { a, b, c, d } end
function Object:SetMovable(on) self._movable = on end
function Object:SetResizable(on) self._resizable = on end
function Object:EnableMouse(on) self._mouse = on end
function Object:RegisterForClicks(...) self._clicks = { ... } end
function Object:RegisterForDrag(...) self._drag = { ... } end
function Object:StartMoving() self._moving = true end
function Object:StopMovingOrSizing() self._moving = false end

-- ---------------------------------------------------------------- regions
function Object:CreateTexture(name, layer, tmpl, sub)
  local t = newObject("Texture", self); t._layer = layer or "ARTWORK"; t._sub = sub or 0
  table.insert(MOCK.textures, t); return t
end
function Object:CreateFontString(name, layer, tmpl)
  local f = newObject("FontString", self); f._layer = layer or "ARTWORK"; f._sub = 0; f._tmpl = tmpl
  table.insert(MOCK.fonts, f); return f
end
function Object:SetText(s)
  -- like the client: a font string made without a template needs SetFont before text
  if self._kind == "FontString" and not self._font and not self._tmpl and s ~= nil and s ~= "" then
    error("FontString:SetText(): Font not set", 2)
  end
  self._text = s
end
function Object:GetText() return self._text end
function Object:SetFont(path, size, flags) self._font = { path, size, flags }; return true end
function Object:GetFont() local f = self._font or {}; return f[1], f[2], f[3] end
function Object:SetTextColor(r, g, b, a) self._tcol = { r, g, b, a or 1 } end
function Object:SetJustifyH(j) self._justH = j end
function Object:SetJustifyV(j) self._justV = j end
function Object:SetShadowColor(r, g, b, a) self._shadow = { r, g, b, a or 1 } end
function Object:SetShadowOffset(x, y) self._shadowOff = { x, y } end
function Object:GetStringWidth() local w = textSize(self); return w end
function Object:SetTexture(p, wh, wv, filter) self._tex = p; self._color = nil; self._filter = filter; MOCK.calls = MOCK.calls + 1 end
function Object:GetTexture() return self._tex end
function Object:SetColorTexture(r, g, b, a) self._color = { r, g, b, a or 1 }; self._tex = nil end
function Object:SetTexCoord(...)
  local n = select("#", ...)
  if n == 8 then
    local ulx, uly, llx, lly, urx, ury, lrx, lry = ...
    self._tc = { ulx, urx, uly, lly }
  else
    local l, r, t, b = ...
    self._tc = { l, r, t, b }
  end
  MOCK.calls = MOCK.calls + 1
end
function Object:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a or 1 }; MOCK.calls = MOCK.calls + 1 end
function Object:SetBlendMode(m) self._blend = m end
function Object:SetRotation(r) self._rot = r end
function Object:EnableKeyboard(on) self._kb = on end
function Object:SetPropagateKeyboardInput(on) self._prop = on end
function Object:RegisterEvent(e) self._events = self._events or {}; self._events[e] = true end
function Object:Click(button) if self._scripts.OnClick then self._scripts.OnClick(self, button or "LeftButton") end end
function Object:SetNormalTexture(p) self._normal = p end
function Object:SetPushedTexture(p) self._pushed = p end
function Object:SetHighlightTexture(p) self._highlight = p end

function CreateFrame(kind, name, parent, template)
  local f = newObject(kind, parent)
  f._name = name; f._template = template
  if template == "BasicFrameTemplateWithInset" then f.TitleText = f:CreateFontString() end
  table.insert(frames, f)
  if name then _G[name] = f end
  return f
end
UIParent = CreateFrame("Frame", "UIParent")
Minimap = CreateFrame("Frame", "Minimap", UIParent)
Minimap:SetSize(140, 140); Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -20)
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
GameTooltip_Hide = noop
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(MOCK.chat, m) end }
UISpecialFrames = {}
SlashCmdList = {}
function InCombatLockdown() return MOCK.combat == true end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CopyTable(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
tinsert = table.insert
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function strsplit(sep, s)
  local out = {}
  for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
  return unpack(out)
end
math.atan2 = math.atan2 or math.atan
C_AddOns = {
  GetNumAddOns = function() return #MOCK.addons end,
  GetAddOnInfo = function(i) local a = MOCK.addons[i]; return a and a.name end,
  GetAddOnMetadata = function(name, field)
    for _, a in ipairs(MOCK.addons) do if a.name == name then return a.meta[field] end end
  end,
  IsAddOnLoaded = function(name) for _, a in ipairs(MOCK.addons) do if a.name == name then return a.loaded end end end,
  LoadAddOn = function(name)
    for _, a in ipairs(MOCK.addons) do
      if a.name == name then a.load(); a.loaded = true; return true end
    end
    return false, "MISSING"
  end,
}
function MOCK.fire(event, ...)
  for _, f in ipairs(frames) do
    if f._events and f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end
-- run every shown frame's OnUpdate once (dt seconds)
function MOCK.tick(dt)
  MOCK.now = MOCK.now + dt
  local list = {}
  for _, f in ipairs(frames) do if f._scripts.OnUpdate and f:IsVisible() then list[#list + 1] = f end end
  for _, f in ipairs(list) do if f._scripts.OnUpdate then f._scripts.OnUpdate(f, dt) end end
end

MOCK.sounds, MOCK.stops, MOCK.now, MOCK.uisounds = {}, 0, 0, {}
local nextHandle = 0
MOCK.soundChannels, MOCK.uisoundChannels = {}, {}
function PlaySoundFile(path, channel)
  nextHandle = nextHandle + 1
  table.insert(MOCK.sounds, path)
  table.insert(MOCK.soundChannels, channel or "SFX")
  return true, nextHandle
end
function PlaySound(id, channel)
  table.insert(MOCK.uisounds, id); table.insert(MOCK.uisoundChannels, channel or "SFX")
  return true
end
SOUNDKIT = { IG_MAINMENU_OPTION_CHECKBOX_ON = 856, U_CHAT_SCROLL_BUTTON = 1115 }
function StopSound(h, fade) MOCK.stops = MOCK.stops + 1 end
function GetTime() return MOCK.now end

-- cursor in base units (effective scale 1), bottom-left origin, like GetCursorPosition
MOCK.cursor = { 0, 0 }
function GetCursorPosition() return MOCK.cursor[1], MOCK.cursor[2] end
function MOCK.setCursorPhysical(x, y)
  local k = 768 / MOCK.screen.ph
  MOCK.cursor[1], MOCK.cursor[2] = x * k, y * k
end
function Object:EnableGamePadButton(on) self._pad = on end
MOCK.cvars = { GamePadEnable = "0", Sound_AmbienceVolume = "0.6", Sound_EnableAmbience = "1" }
function GetCVar(k) local v = MOCK.cvars[k]; return v ~= nil and tostring(v) or nil end
function SetCVar(k, v) MOCK.cvars[k] = tostring(v) end
MOCK.stick = nil
C_GamePad = { GetDeviceMappedState = function() if MOCK.stick then return { sticks = { MOCK.stick } } end end }
