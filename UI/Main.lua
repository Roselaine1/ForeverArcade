-- ForeverArcade main window: game library, emulation loop, keyboard input, saves.
-- Runs NES and SNES machines through one interface: frame(render), setButtons(p1, p2), reset(),
-- getState()/setState(), .ppu (fb, dirty, invalidate) and battery RAM.
local ADDON, FA = ...
local floor = math.floor

-- ---------------------------------------------------------------- API compatibility
local AddOns = C_AddOns or {}
local GetNumAddOns = AddOns.GetNumAddOns or GetNumAddOns
local GetAddOnInfo = AddOns.GetAddOnInfo or GetAddOnInfo
local GetAddOnMetadata = AddOns.GetAddOnMetadata or GetAddOnMetadata
local LoadAddOn = AddOns.LoadAddOn or LoadAddOn
local IsAddOnLoaded = AddOns.IsAddOnLoaded or IsAddOnLoaded

local DEFAULT_BINDS = {
  UP = { "UP", "W" }, DOWN = { "DOWN", "S" }, LEFT = { "LEFT", "A" }, RIGHT = { "RIGHT", "D" },
  A = { "X", "K", "SPACE" }, B = { "Z", "J" }, START = { "ENTER" }, SELECT = { "RSHIFT", "BACKSPACE" },
}
local DEFAULT_BINDS2 = {
  UP = { "UP" }, DOWN = { "DOWN" }, LEFT = { "LEFT" }, RIGHT = { "RIGHT" },
  A = { "NUMPAD2" }, B = { "NUMPAD1" }, START = { "NUMPAD3" }, SELECT = { "NUMPAD0" },
}
local ORDER = { "UP", "DOWN", "LEFT", "RIGHT", "A", "B", "START", "SELECT" }
-- Gamepad buttons (WoW binding names) for player 1. NES B/A sit left/right like the original pad.
local PAD = {
  PADDUP = "UP", PADDDOWN = "DOWN", PADDLEFT = "LEFT", PADDRIGHT = "RIGHT",
  PAD1 = "B", PAD3 = "B", PAD2 = "A", PAD4 = "A",
  PADFORWARD = "START", PADRSHOULDER = "START", PADBACK = "SELECT", PADLSHOULDER = "SELECT",
}

-- SNES (Super Famicom) pad: B/A/Y/X diamond, L/R shoulders
local SNES_BINDS = {
  UP = { "UP", "W" }, DOWN = { "DOWN", "S" }, LEFT = { "LEFT", "A" }, RIGHT = { "RIGHT", "D" },
  B = { "Z", "J" }, A = { "X", "K" }, Y = { "C", "U" }, X = { "V", "I" }, L = { "Q" }, R = { "E" },
  START = { "ENTER" }, SELECT = { "RSHIFT", "BACKSPACE" },
}
local SNES_BINDS2 = {
  UP = { "UP" }, DOWN = { "DOWN" }, LEFT = { "LEFT" }, RIGHT = { "RIGHT" },
  B = { "NUMPAD1" }, A = { "NUMPAD2" }, Y = { "NUMPAD4" }, X = { "NUMPAD5" }, L = { "NUMPAD7" }, R = { "NUMPAD9" },
  START = { "NUMPAD3" }, SELECT = { "NUMPAD0" },
}
local SNES_ORDER = { "UP", "DOWN", "LEFT", "RIGHT", "B", "A", "Y", "X", "L", "R", "START", "SELECT" }
local SNES_PAD = {
  PADDUP = "UP", PADDDOWN = "DOWN", PADDLEFT = "LEFT", PADDRIGHT = "RIGHT",
  PAD1 = "B", PAD2 = "A", PAD3 = "Y", PAD4 = "X", PADLSHOULDER = "L", PADRSHOULDER = "R",
  PADLTRIGGER = "L", PADRTRIGGER = "R", PADFORWARD = "START", PADBACK = "SELECT",
}
-- per-system settings; db keys hold each system's own key bindings
local SYS = {
  NES = { name = "NES", BTN = FA.BTN, ORDER = ORDER, PAD = PAD, key = "binds", key2 = "binds2",
          def = DEFAULT_BINDS, def2 = DEFAULT_BINDS2, sound = true, zapper = true },
  SNES = { name = "SNES", BTN = FA.SBTN, ORDER = SNES_ORDER, PAD = SNES_PAD, key = "sbinds", key2 = "sbinds2",
           def = SNES_BINDS, def2 = SNES_BINDS2, sound = true, zapper = false },
}
FA.Systems = SYS
local sys = SYS.NES -- system of the running game (NES when nothing runs)

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffForever Arcade|r: " .. msg) end
FA.Print = Print

-- ---------------------------------------------------------------- serialisation
-- Byte arrays (0-based tables of 0-255) are stored as hex strings to keep SavedVariables small.
local function isByteArray(t)
  if type(t) ~= "table" or t[0] == nil then return false end
  for k, v in pairs(t) do
    if type(k) ~= "number" or type(v) ~= "number" or v < 0 or v > 255 or v % 1 ~= 0 then return false end
  end
  return true
end
local function toHex(t)
  local n = 0
  while t[n] ~= nil do n = n + 1 end
  local parts, fmt = {}, string.format
  for i = 0, n - 1 do parts[i + 1] = fmt("%02x", t[i]) end
  return table.concat(parts)
end
local function fromHex(s)
  local t = {}
  for i = 1, #s, 2 do t[(i - 1) / 2] = tonumber(s:sub(i, i + 1), 16) end
  return t
end
local function pack(v)
  if type(v) ~= "table" then return v end
  if isByteArray(v) then return { __hex = toHex(v) } end
  local out = {}
  for k, x in pairs(v) do out[k] = pack(x) end
  return out
end
local function unpack_(v)
  if type(v) ~= "table" then return v end
  if v.__hex then return fromHex(v.__hex) end
  local out = {}
  for k, x in pairs(v) do out[k] = unpack_(x) end
  return out
end
FA.pack, FA.unpack = pack, unpack_

-- ---------------------------------------------------------------- state
local db
local nes, current -- running machine, current game record
local paused, capture = false, false
local buttons, held = 0, {}
local buttons2, held2 = 0, {}
local stickBits = 0
local acc = 0
local keyToButton = {}
local audio = FA.NewAudio()
local snesAudio = FA.NewSnesAudio()
local soundPacks = {} -- game id -> sound pack addon name

local function rebuildKeys()
  wipe(keyToButton)
  for btn, keys in pairs(db[sys.key]) do
    for _, k in ipairs(keys) do keyToButton[k] = { 1, btn } end
  end
  if db.twoPlayer and not db.zapperOn then
    for btn, keys in pairs(db[sys.key2]) do
      for _, k in ipairs(keys) do keyToButton[k] = { 2, btn } end
    end
  end
end

-- ---------------------------------------------------------------- game library
local function scanGames()
  local games = {}
  wipe(soundPacks)
  for i = 1, GetNumAddOns() do
    local name = GetAddOnInfo(i)
    local packFor = name and GetAddOnMetadata(name, "X-FA-Sound")
    if packFor then soundPacks[packFor] = name end
    local title = name and GetAddOnMetadata(name, "X-FA-Game")
    if title then
      local system = (GetAddOnMetadata(name, "X-FA-System") or "NES"):upper()
      if not SYS[system] then system = "NES" end
      games[#games + 1] = { addon = name, title = title, id = GetAddOnMetadata(name, "X-FA-Id") or name, system = system }
    end
  end
  table.sort(games, function(a, b) return a.title:lower() < b.title:lower() end)
  return games
end

local function romRecord(game)
  if not IsAddOnLoaded(game.addon) then
    local ok, reason = LoadAddOn(game.addon)
    if not ok then return nil, "couldn't load " .. game.addon .. " (" .. tostring(reason) .. "). Is it enabled in the AddOns list?" end
  end
  local rec = ForeverArcade_ROMS and ForeverArcade_ROMS[game.id]
  if not rec then return nil, "no ROM data found in " .. game.addon end
  return rec
end

local function romBytes(game)
  local rec, err = romRecord(game)
  if not rec then return nil, err end
  local bytes, n = {}, 0
  for _, chunk in ipairs(rec.chunks) do
    local len = #chunk
    local i = 1
    while i <= len do
      local j = math.min(i + 3999, len)
      local b = { chunk:byte(i, j) }
      for k = 1, #b do bytes[n] = b[k]; n = n + 1 end
      i = j + 1
    end
  end
  return bytes, n
end

-- ---------------------------------------------------------------- UI
local frame = CreateFrame("Frame", "ForeverArcadeFrame", UIParent, "BasicFrameTemplateWithInset")
frame:Hide()
frame:SetFrameStrata("HIGH")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local p, _, rp, x, y = self:GetPoint()
  db.pos = { p, rp, x, y }
end)
tinsert(UISpecialFrames, "ForeverArcadeFrame")
local titleText = frame.TitleText or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
if not frame.TitleText then titleText:SetPoint("TOP", 0, -5) end
titleText:SetText("Forever Arcade")

local screenHolder = CreateFrame("Button", nil, frame)
screenHolder:SetPoint("TOPLEFT", 12, -30)
local screen = FA.NewScreen(screenHolder)
screen:SetPoint("TOPLEFT")
screenHolder:RegisterForClicks("AnyUp")

local status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
status:SetJustifyH("LEFT")

local library = CreateFrame("Frame", nil, frame)
library:SetAllPoints(screenHolder)
library:SetFrameLevel(screenHolder:GetFrameLevel() + 20)
local libBg = library:CreateTexture(nil, "BACKGROUND")
libBg:SetAllPoints(); libBg:SetColorTexture(0, 0, 0, 0.92)
local libTitle = library:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
libTitle:SetPoint("TOP", 0, -10); libTitle:SetText("Your games")
local libScroll = CreateFrame("ScrollFrame", nil, library, "UIPanelScrollFrameTemplate")
libScroll:SetPoint("TOPLEFT", 10, -36); libScroll:SetPoint("BOTTOMRIGHT", -30, 10)
local libList = CreateFrame("Frame", nil, libScroll)
libList:SetSize(200, 10)
libScroll:SetScrollChild(libList)
local libEmpty = library:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
libEmpty:SetPoint("TOPLEFT", 14, -40); libEmpty:SetPoint("RIGHT", -14, 0)
libEmpty:SetJustifyH("LEFT")
libEmpty:SetText("No games installed yet.\n\nOpen \"ForeverArcade ROM Converter.html\" (in the Forever Arcade download), " ..
  "pick your .nes, .sfc or .smc files, and unzip what it gives you into your Interface\\AddOns folder. " ..
  "Then restart WoW (a /reload isn't enough for new addons).")
local libButtons = {}

local speedText = ""
local function setStatus()
  local s
  if not nes then s = "Pick a game."
  elseif paused then s = "Paused."
  elseif capture then s = "Playing. |cffffffffEsc|r releases the keyboard."
  else s = "|cffffffffClick the screen|r to play." end
  if nes and not paused and speedText ~= "" then s = s .. "  |cff999999" .. speedText .. "|r" end
  status:SetText(s)
end

local function layout()
  local sc = db.scale
  screen:SetScale(sc)
  screenHolder:SetSize(256 * sc, 240 * sc)
  frame:SetSize(256 * sc + 24, 240 * sc + 30 + 62)
end

local function releaseKeyboard()
  capture = false
  buttons = 0; wipe(held)
  buttons2 = 0; wipe(held2)
  stickBits = 0
  frame:EnableKeyboard(false)
  if frame.EnableGamePadButton then frame:EnableGamePadButton(false) end
  setStatus()
end

local function grabKeyboard()
  if not nes or InCombatLockdown() then return end
  capture = true
  frame:EnableKeyboard(true)
  if frame.EnableGamePadButton then frame:EnableGamePadButton(true) end
  setStatus()
end

-- battery-backed cartridge RAM of the running game: table (0-based) and size, or nil
local function batteryRam()
  if not nes then return nil end
  if sys == SYS.SNES then
    if nes.battery then return nes.sram, nes.sramSize end
  elseif nes.mapper.battery then
    return nes.mapper.prgRam, 8192
  end
end

local function saveSram()
  local t, n = batteryRam()
  if t and current and nes.sramDirty then
    local parts, fmt = {}, string.format
    for i = 0, n - 1 do parts[i + 1] = fmt("%02x", t[i] or 0) end
    db.sram[current.id] = table.concat(parts)
    nes.sramDirty = false
  end
end

local function stopGame()
  saveSram()
  audio.stopAll(); snesAudio.stopAll()
  releaseKeyboard()
  nes, current = nil, nil
  screen.clear()
  frame:SetScript("OnUpdate", nil)
end

local onUpdate -- forward

local function newMachine(game)
  if game.system == "SNES" then
    local rec, err = romRecord(game)
    if not rec then return nil, err end
    local size = 0
    for _, chunk in ipairs(rec.chunks) do size = size + #chunk end
    local ok, m, why = pcall(FA.NewSNES, { size = size, chunks = rec.chunks })
    if not ok then return nil, tostring(m) end
    return m, why
  end
  local bytes, n = romBytes(game)
  if not bytes then return nil, n end
  return FA.NewNES(bytes, n)
end

local function startGame(game)
  stopGame()
  local machine, err = newMachine(game)
  if not machine then Print(game.title .. ": " .. tostring(err)); return end
  sys = SYS[game.system] or SYS.NES
  nes, current = machine, game
  local ram, size = batteryRam()
  if ram and db.sram[game.id] then
    local saved = fromHex(db.sram[game.id])
    for i = 0, size - 1 do ram[i] = saved[i] or 0 end
  end
  screen.setSystem(sys.name, sys == SYS.SNES and nes.height() or 240)
  screen.setFast(db.fast, nes.ppu)
  nes.ppu.invalidate()
  db.zapperOn = sys.zapper and db.zapper[game.id] and true or false
  if nes.zapper then nes.zapper.on = db.zapperOn end
  audio.stopAll(); snesAudio.stopAll()
  if sys == SYS.SNES then
    db.snesNotes[game.id] = db.snesNotes[game.id] or { samples = {}, notes = {} }
    local store = db.snesNotes[game.id]
    store.title, store.addon = game.title, game.addon
    local pack
    local packAddon = soundPacks[game.id]
    if packAddon then
      if not IsAddOnLoaded(packAddon) then LoadAddOn(packAddon) end
      pack = ForeverArcade_SOUNDS and ForeverArcade_SOUNDS[game.id]
    end
    snesAudio.setGame(store, pack)
    local learned, have = snesAudio.coverage()
    if pack then
      Print(game.title .. ": sound pack loaded (" .. have .. " of " .. learned .. " learned notes).")
    else
      Print(game.title .. ": no sound pack yet. Play for a while, then build one with the converter page " ..
        "(see /arcade soundpack).")
    end
  end
  speedText = ""
  rebuildKeys()
  if FA.RefreshToggles then FA.RefreshToggles() end
  paused, acc = false, 0
  library:Hide()
  titleText:SetText("Forever Arcade - " .. game.title)
  frame:SetScript("OnUpdate", onUpdate)
  setStatus()
end

local function refreshLibrary()
  local games = scanGames()
  for _, b in ipairs(libButtons) do b:Hide() end
  for i, g in ipairs(games) do
    local b = libButtons[i]
    if not b then
      b = CreateFrame("Button", nil, libList, "UIPanelButtonTemplate")
      b:SetHeight(22)
      libButtons[i] = b
    end
    b:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
    b:SetWidth(libScroll:GetWidth() > 0 and libScroll:GetWidth() or 200)
    b:SetText(g.title)
    if not b.tag then
      b.tag = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      b.tag:SetPoint("RIGHT", -8, 0)
    end
    b.tag:SetText(g.system == "SNES" and "SNES" or "")
    b:SetScript("OnClick", function() startGame(g) end)
    b:Show()
  end
  libList:SetHeight(math.max(10, #games * 26))
  libEmpty:SetShown(#games == 0)
  return games
end

-- toolbar
local function makeButton(label, w, onClick, anchor, tip)
  local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(label)
  b:SetScript("OnClick", onClick)
  if tip then
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(tip, nil, nil, nil, nil, true); GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
  end
  return b
end

local btnGames = makeButton("Games", 64, function()
  if library:IsShown() and nes then library:Hide() else releaseKeyboard(); refreshLibrary(); library:Show() end
end)
btnGames:SetPoint("TOPLEFT", screenHolder, "BOTTOMLEFT", 0, -4)
local btnPause = makeButton("Pause", 60, function(self)
  if not nes then return end
  paused = not paused
  self:SetText(paused and "Resume" or "Pause")
  if paused then saveSram(); releaseKeyboard(); audio.stopAll(); snesAudio.stopAll() end
  setStatus()
end)
btnPause:SetPoint("LEFT", btnGames, "RIGHT", 4, 0)
local btnReset = makeButton("Reset", 54, function() if nes then nes.reset() end end)
btnReset:SetPoint("LEFT", btnPause, "RIGHT", 4, 0)
local btnSave = makeButton("Save", 50, function()
  if not nes then return end
  db.states[current.id] = pack(nes.getState())
  saveSram()
  Print("saved state for " .. current.title .. ".")
end, nil, "Save state: snapshot the game exactly as it is now. Kept across sessions.")
btnSave:SetPoint("LEFT", btnReset, "RIGHT", 4, 0)
local btnLoad = makeButton("Load", 50, function()
  if not nes then return end
  local st = db.states[current.id]
  if not st then Print("no saved state for " .. current.title .. " yet."); return end
  nes.setState(unpack_(st))
  Print("loaded state.")
end, nil, "Load the last save state for this game.")
btnLoad:SetPoint("LEFT", btnSave, "RIGHT", 4, 0)
local btnFast = makeButton("Fast", 46, function(self)
  db.fast = not db.fast
  self:SetText(db.fast and "Full" or "Fast")
  if nes then screen.setFast(db.fast, nes.ppu) end
end, nil, "Fast mode draws every other scanline (doubled). Use it if a game runs slowly.")
btnFast:SetPoint("LEFT", btnLoad, "RIGHT", 4, 0)
local btnSmaller = makeButton("-", 24, function() db.scale = math.max(1, db.scale - 0.25); layout() end)
btnSmaller:SetPoint("LEFT", btnFast, "RIGHT", 4, 0)
local btnBigger = makeButton("+", 24, function() db.scale = math.min(4, db.scale + 0.25); layout() end)
btnBigger:SetPoint("LEFT", btnSmaller, "RIGHT", 2, 0)
local btnSound = makeButton("Mute", 58, function(self)
  db.sound = not db.sound
  audio.enabled = db.sound; snesAudio.enabled = db.sound
  if not db.sound then audio.stopAll(); snesAudio.stopAll() end
  self:SetText(db.sound and "Mute" or "Unmute")
end, nil, "Sound on or off. Volume follows your WoW master volume.")
btnSound:SetPoint("TOPRIGHT", btnBigger, "BOTTOMRIGHT", 0, -2)
local btnZap = makeButton("Zapper", 58, function()
  if not current then Print("start a game first."); return end
  if not sys.zapper then Print("the Zapper is for NES games."); return end
  db.zapper[current.id] = not db.zapper[current.id] or nil
  db.zapperOn = db.zapper[current.id] and true or false
  nes.zapper.on = db.zapperOn
  rebuildKeys(); FA.RefreshToggles()
  Print(db.zapperOn and "Zapper on: aim with the mouse over the screen and click to shoot." or "Zapper off.")
end, nil, "Light gun for games like Duck Hunt. Aim with the mouse, click to shoot. Remembered per game.")
btnZap:SetPoint("RIGHT", btnSound, "LEFT", -2, 0)
local btn2P = makeButton("2P", 34, function()
  db.twoPlayer = not db.twoPlayer
  rebuildKeys(); FA.RefreshToggles()
  Print(db.twoPlayer and "two players: player 2 uses the arrow keys and numpad 1/2 (B/A), 3 (Start), 0 (Select). Player 1 keeps WASD." or "one player.")
end, nil, "Two players on one keyboard.")
btn2P:SetPoint("RIGHT", btnZap, "LEFT", -2, 0)
function FA.RefreshToggles()
  btn2P:SetText(db.twoPlayer and "|cff66ff662P|r" or "2P")
  btnZap:SetText(db.zapperOn and "|cff66ff66Zapper|r" or "Zapper")
end
status:SetPoint("TOPLEFT", btnGames, "BOTTOMLEFT", 2, -6)
status:SetPoint("RIGHT", btn2P, "LEFT", -6, 0)

screenHolder:SetScript("OnClick", function() if nes and not paused then grabKeyboard() end end)

-- ---------------------------------------------------------------- input
local OPP = { UP = "DOWN", DOWN = "UP", LEFT = "RIGHT", RIGHT = "LEFT" }
local function combine(h)
  local b = 0
  for btn, isDown in pairs(h) do
    local bit = sys.BTN[btn]
    if isDown and bit and not (OPP[btn] and h[OPP[btn]] and h[OPP[btn]] > isDown) then
      b = b + bit
    end
  end
  return b
end
local function recompute()
  buttons = combine(held)
  buttons2 = combine(held2)
end
local pressSeq = 0

frame:SetScript("OnKeyDown", function(self, key)
  if not capture then return end
  if key == "ESCAPE" then
    if not InCombatLockdown() then self:SetPropagateKeyboardInput(false) end
    releaseKeyboard()
    return
  end
  local m = keyToButton[key]
  if not InCombatLockdown() then self:SetPropagateKeyboardInput(m == nil) end
  if m then pressSeq = pressSeq + 1; (m[1] == 2 and held2 or held)[m[2]] = pressSeq; recompute() end
end)
frame:SetScript("OnKeyUp", function(self, key)
  local m = keyToButton[key]
  if m then (m[1] == 2 and held2 or held)[m[2]] = nil; recompute() end
end)
-- Gamepad (needs WoW's gamepad support on: /arcade gamepad). Drives player 1.
frame:SetScript("OnGamePadButtonDown", function(self, button)
  if not capture then return end
  local btn = sys.PAD[button]
  if btn then pressSeq = pressSeq + 1; held[btn] = pressSeq; recompute() end
end)
frame:SetScript("OnGamePadButtonUp", function(self, button)
  local btn = sys.PAD[button]
  if btn then held[btn] = nil; recompute() end
end)
-- Adds stick directions to the pad state; on each axis the d-pad wins if it's pressed.
-- BTN is the system's button bit table (NES by default).
function FA.MergeStick(b, st, BTN)
  BTN = BTN or FA.BTN
  local U, D, Lf, Rt = BTN.UP, BTN.DOWN, BTN.LEFT, BTN.RIGHT
  local function has(v, bit) return floor(v / bit) % 2 == 1 end
  local vert = has(b, U) or has(b, D)
  local horiz = has(b, Lf) or has(b, Rt)
  if not vert then
    if has(st, U) then b = b + U elseif has(st, D) then b = b + D end
  end
  if not horiz then
    if has(st, Lf) then b = b + Lf elseif has(st, Rt) then b = b + Rt end
  end
  return b
end
local function pollStick()
  stickBits = 0
  if not (capture and C_GamePad and C_GamePad.GetDeviceMappedState) then return end
  local st = C_GamePad.GetDeviceMappedState()
  local stick = st and st.sticks and st.sticks[1]
  if not stick then return end
  local x, y = stick.x or 0, stick.y or 0
  local BTN = sys.BTN
  if x > 0.5 then stickBits = stickBits + BTN.RIGHT elseif x < -0.5 then stickBits = stickBits + BTN.LEFT end
  if y > 0.5 then stickBits = stickBits + BTN.UP elseif y < -0.5 then stickBits = stickBits + BTN.DOWN end
end

-- Zapper: aim with the mouse over the game screen, click to fire.
local function updateZapper()
  local z = nes and nes.zapper
  if not (z and z.on) then return end
  local cx, cy = GetCursorPosition()
  local s = screen:GetEffectiveScale()
  local left, top = screen:GetLeft(), screen:GetTop()
  if not left then z.x, z.y = -1, -1; return end
  local x, y = cx / s - left, top - cy / s
  if x >= 0 and x < 256 and y >= 0 and y < 240 then z.x, z.y = floor(x), floor(y) else z.x, z.y = -1, -1 end
end
screenHolder:HookScript("OnMouseDown", function() if nes and nes.zapper and nes.zapper.on and not paused then nes.zapper.trigger = true end end)
screenHolder:HookScript("OnMouseUp", function() if nes and nes.zapper then nes.zapper.trigger = false end end)
frame:EnableKeyboard(false)

-- ---------------------------------------------------------------- main loop
local FRAME_TIME = 1 / 60.0988
local sramTimer = 0
local speedTimer, speedFrames = 0, 0
function onUpdate(self, elapsed)
  if not nes or paused then return end
  acc = acc + elapsed
  local ft = nes.fps and 1 / nes.fps or FRAME_TIME -- PAL SNES games run at 50 Hz
  local n = floor(acc / ft)
  if n < 1 then return end
  -- at most 2 machine frames per update; only the last one is drawn (automatic frame skip)
  if n > 2 then n = 2; acc = 0 else acc = acc - n * ft end
  pollStick()
  updateZapper()
  local b1 = capture and buttons or 0
  if stickBits ~= 0 then b1 = FA.MergeStick(b1, stickBits, sys.BTN) end
  nes.setButtons(b1, capture and buttons2 or 0)
  for i = 1, n do nes.frame(i == n) end
  if sys == SYS.SNES and screen.setSystem("SNES", nes.height()) then nes.ppu.invalidate() end
  screen.draw(nes.ppu)
  if sys == SYS.SNES then snesAudio.update(nes, GetTime()) else audio.update(nes.apu, GetTime()) end
  speedFrames = speedFrames + n
  speedTimer = speedTimer + elapsed
  if speedTimer >= 2 then
    speedText = floor(speedFrames / speedTimer * 100 / (nes.fps or 60.0988) + 0.5) .. "% speed"
    speedTimer, speedFrames = 0, 0
    setStatus()
  end
  sramTimer = sramTimer + elapsed
  if sramTimer > 10 then sramTimer = 0; saveSram() end
end

frame:SetScript("OnHide", function()
  if nes and not paused then
    paused = true; btnPause:SetText("Resume")
  end
  audio.stopAll(); snesAudio.stopAll()
  saveSram()
  releaseKeyboard()
end)
frame:SetScript("OnShow", function()
  layout()
  if not nes then refreshLibrary(); library:Show() end
  setStatus()
end)

-- ---------------------------------------------------------------- minimap button
local mini = CreateFrame("Button", "ForeverArcadeMinimapButton", Minimap)
mini:SetSize(31, 31)
mini:SetFrameStrata("MEDIUM")
mini:SetFrameLevel(8)
mini:RegisterForClicks("AnyUp")
mini:RegisterForDrag("LeftButton")
local icon = mini:CreateTexture(nil, "BACKGROUND")
icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
icon:SetSize(20, 20)
icon:SetPoint("CENTER")
local border = mini:CreateTexture(nil, "OVERLAY")
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
border:SetSize(53, 53)
border:SetPoint("TOPLEFT")
mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
local function placeMini()
  local a = math.rad(db.minimapAngle or 200)
  mini:ClearAllPoints()
  mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
end
mini:SetScript("OnDragStart", function(self)
  self:SetScript("OnUpdate", function()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    db.minimapAngle = math.deg(math.atan2(cy / s - my, cx / s - mx))
    placeMini()
  end)
end)
mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
mini:SetScript("OnClick", function() FA.Toggle() end)
mini:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText("Forever Arcade")
  GameTooltip:AddLine("Click to open. Drag to move.", 1, 1, 1)
  GameTooltip:Show()
end)
mini:SetScript("OnLeave", GameTooltip_Hide)

function FA.Toggle()
  if frame:IsShown() then frame:Hide() else frame:Show() end
end

-- ---------------------------------------------------------------- events & slash
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function(_, event, arg)
  if event == "ADDON_LOADED" and arg == ADDON then
    ForeverArcadeDB = ForeverArcadeDB or {}
    db = ForeverArcadeDB
    for _, sy in pairs(SYS) do
      db[sy.key] = db[sy.key] or CopyTable(sy.def)
      db[sy.key2] = db[sy.key2] or CopyTable(sy.def2)
    end
    db.zapper = db.zapper or {}
    if db.drums == nil then db.drums = true end
    audio.drums = db.drums
    db.scale = db.scale or 1.5
    db.sram = db.sram or {}
    db.states = db.states or {}
    if db.fast == nil then db.fast = false end
    if db.sound == nil then db.sound = true end
    audio.enabled = db.sound; snesAudio.enabled = db.sound
    db.snesNotes = db.snesNotes or {}
    btnSound:SetText(db.sound and "Mute" or "Unmute")
    FA.RefreshToggles()
    btnFast:SetText(db.fast and "Full" or "Fast")
    rebuildKeys()
    if db.pos then
      frame:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
    else
      frame:SetPoint("CENTER")
    end
    layout()
    placeMini()
    mini:SetShown(not db.hideMinimap)
  elseif event == "PLAYER_LOGOUT" then
    saveSram()
  elseif event == "PLAYER_REGEN_DISABLED" then
    -- entering combat: stop eating keystrokes so your keybinds work
    if capture then releaseKeyboard(); Print("combat started, keyboard released.") end
  end
end)

SLASH_FOREVERARCADE1 = "/arcade"
SLASH_FOREVERARCADE2 = "/fa"
SlashCmdList.FOREVERARCADE = function(msg)
  local cmd, a, b = strsplit(" ", strtrim(msg or ""):upper())
  if cmd == "" or cmd == nil then
    FA.Toggle()
  elseif cmd == "BINDS" then
    Print(sys.name .. " controls (start a game of the other system to see its controls):")
    local k1, k2 = db[sys.key], db[sys.key2]
    for _, btn in ipairs(sys.ORDER) do Print(btn .. ": " .. table.concat(k1[btn], ", ") .. "   (P2: " .. table.concat(k2[btn], ", ") .. ")") end
  elseif cmd == "BIND2" and a and b and db[sys.key2][a] then
    for btn, keys in pairs(db[sys.key2]) do
      for i = #keys, 1, -1 do if keys[i] == b then table.remove(keys, i) end end
    end
    table.insert(db[sys.key2][a], 1, b)
    rebuildKeys()
    Print(sys.name .. " player 2 " .. a .. " is now " .. table.concat(db[sys.key2][a], ", "))
  elseif cmd == "2P" then
    btn2P:Click()
  elseif cmd == "ZAPPER" then
    btnZap:Click()
  elseif cmd == "DRUMS" then
    db.drums = not db.drums; audio.drums = db.drums
    Print("drums " .. (db.drums and "on." or "off."))
  elseif cmd == "GAMEPAD" then
    if InCombatLockdown() then Print("can't change that in combat."); return end
    local on = GetCVar("GamePadEnable") == "1"
    SetCVar("GamePadEnable", on and "0" or "1")
    Print(on and "WoW gamepad support off." or "WoW gamepad support on. Click the game screen, then play with your controller (d-pad or left stick, B/A, Start/Back).")
  elseif cmd == "BIND" and a and b and db[sys.key][a] then
    for btn, keys in pairs(db[sys.key]) do
      for i = #keys, 1, -1 do if keys[i] == b then table.remove(keys, i) end end
    end
    table.insert(db[sys.key][a], 1, b)
    rebuildKeys()
    Print(sys.name .. " " .. a .. " is now " .. table.concat(db[sys.key][a], ", "))
  elseif (cmd == "BIND" or cmd == "BIND2") and a then
    Print(a .. " isn't a " .. sys.name .. " button. Buttons: " .. table.concat(sys.ORDER, ", ") ..
      (sys == SYS.NES and " (start a SNES game to change SNES controls)" or ""))
  elseif cmd == "RESETBINDS" then
    for _, sy in pairs(SYS) do db[sy.key] = CopyTable(sy.def); db[sy.key2] = CopyTable(sy.def2) end
    rebuildKeys(); Print("controls reset.")
  elseif cmd == "SOUND" then
    btnSound:Click()
    Print("sound " .. (db.sound and "on." or "off."))
  elseif cmd == "SOUNDPACK" then
    if not (current and sys == SYS.SNES) then
      Print("start a SNES game first. Its notes are learned while you play.")
    else
      local learned, have = snesAudio.coverage()
      local st = db.snesNotes[current.id]
      local ns = 0
      for _ in pairs(st.samples) do ns = ns + 1 end
      Print(current.title .. ": " .. learned .. " notes learned from " .. ns .. " instrument samples; the sound pack has " ..
        have .. " of them.")
      Print("To build or update the pack: /reload (saves what was learned), open \"ForeverArcade ROM Converter.html\", " ..
        "choose WTF\\Account\\<account>\\SavedVariables\\ForeverArcade.lua under \"Sound packs\", unzip the " ..
        "download into AddOns and restart WoW.")
    end
  elseif cmd == "FORGETSOUND" then
    if current and sys == SYS.SNES then
      db.snesNotes[current.id] = { samples = {}, notes = {}, echo = {}, title = current.title, addon = current.addon }
      snesAudio.setGame(db.snesNotes[current.id], ForeverArcade_SOUNDS and ForeverArcade_SOUNDS[current.id])
      Print("learned notes for " .. current.title .. " cleared.")
    end
  elseif cmd == "MINIMAP" then
    db.hideMinimap = not db.hideMinimap; mini:SetShown(not db.hideMinimap)
  elseif cmd == "LIST" then
    local games = scanGames()
    if #games == 0 then Print("no games installed.") end
    for _, g in ipairs(games) do Print(g.title) end
  else
    Print("/arcade - open or close")
    Print("/arcade binds - show controls")
    Print("/arcade bind <BUTTON> <KEY> - change a control of the running system (NES: UP DOWN LEFT RIGHT A B START SELECT; SNES adds X Y L R)")
    Print("/arcade resetbinds - default controls")
    Print("/arcade soundpack - SNES sound: what's been learned and how to build the sound pack")
    Print("/arcade sound - sound on/off   /arcade drums - sample drums on/off")
    Print("/arcade 2p - two players   /arcade bind2 <BUTTON> <KEY> - player 2 control")
    Print("/arcade zapper - light gun for this game (aim with mouse, click to shoot)")
    Print("/arcade gamepad - turn WoW's controller support on/off")
    Print("/arcade minimap - show/hide the minimap button")
    Print("/arcade list - list installed games")
  end
end
