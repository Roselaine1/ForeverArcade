-- Minimal WoW UI API mock: enough to load Forever Arcade and drive it like the real client.
local noop = function() end
local frames = {}
MOCK = { frames = frames, textures = {}, calls = 0, addons = {}, chat = {} }

local Object = {}
local function newObject(kind, parent)
  local o = { _kind = kind, _parent = parent, _scripts = {}, _shown = true, _w = 0, _h = 0, _points = {} }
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
function Object:IsVisible() return self._shown end
function Object:SetSize(w, h) self._w, self._h = w, h; MOCK.calls = MOCK.calls + 1 end
function Object:SetWidth(w) self._w = w end
function Object:SetHeight(h) self._h = h end
function Object:GetWidth() return self._w end
function Object:GetHeight() return self._h end
function Object:SetPoint(p, rel, rp, x, y)
  if type(rel) == "number" then x, y = rel, rp end
  self._points[1] = { p, x or 0, y or 0 }; MOCK.calls = MOCK.calls + 1
end
function Object:ClearAllPoints() self._points = {} end
function Object:GetPoint() local p = self._points[1] or { "CENTER", 0, 0 }; return p[1], nil, p[1], p[2], p[3] end
function Object:CreateTexture(name, layer, tmpl, sub)
  local t = newObject("Texture", self); t._layer = layer; t._sub = sub or 0
  table.insert(MOCK.textures, t); return t
end
function Object:CreateFontString() local f = newObject("FontString", self); return f end
function Object:SetText(s) self._text = s end
function Object:GetText() return self._text end
function Object:SetTexture(p) self._tex = p; MOCK.calls = MOCK.calls + 1 end
function Object:SetColorTexture(r, g, b) self._color = { r, g, b } end
function Object:SetTexCoord(l, r, t, b) self._tc = { l, r, t, b }; MOCK.calls = MOCK.calls + 1 end
function Object:SetVertexColor(r, g, b) self._vc = { r, g, b }; MOCK.calls = MOCK.calls + 1 end
function Object:GetFrameLevel() return 1 end
function Object:GetEffectiveScale() return 1 end
function Object:GetCenter() return 0, 0 end
function Object:EnableKeyboard(on) self._kb = on end
function Object:SetPropagateKeyboardInput(on) self._prop = on end
function Object:RegisterEvent(e) self._events = self._events or {}; self._events[e] = true end
function Object:SetScale(s) self._scale = s end
function Object:Click() if self._scripts.OnClick then self._scripts.OnClick(self, "LeftButton") end end

function CreateFrame(kind, name, parent, template)
  local f = newObject(kind, parent)
  f._name = name; f._template = template
  if template == "BasicFrameTemplateWithInset" then f.TitleText = f:CreateFontString() end
  table.insert(frames, f)
  if name then _G[name] = f end
  return f
end
UIParent = CreateFrame("Frame", "UIParent")
Minimap = CreateFrame("Frame", "Minimap")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
GameTooltip_Hide = noop
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(MOCK.chat, m) end }
UISpecialFrames = {}
SlashCmdList = {}
function InCombatLockdown() return MOCK.combat == true end
function GetCursorPosition() return 0, 0 end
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

MOCK.sounds, MOCK.stops, MOCK.now = {}, 0, 0
local nextHandle = 0
function PlaySoundFile(path, channel)
  nextHandle = nextHandle + 1
  table.insert(MOCK.sounds, path)
  return true, nextHandle
end
function StopSound(h, fade) MOCK.stops = MOCK.stops + 1 end
function GetTime() return MOCK.now end

MOCK.cursor = { 0, 0 }
function GetCursorPosition() return MOCK.cursor[1], MOCK.cursor[2] end
function Object:GetLeft() return 100 end
function Object:GetTop() return 600 end
function Object:EnableGamePadButton(on) self._pad = on end
MOCK.cvars = { GamePadEnable = "0" }
function GetCVar(k) return MOCK.cvars[k] end
function SetCVar(k, v) MOCK.cvars[k] = v end
MOCK.stick = nil
C_GamePad = { GetDeviceMappedState = function() if MOCK.stick then return { sticks = { MOCK.stick } } end end }
