-- "Your games" as a cover shelf: a grid of covers (title underneath), a search box and an A-Z strip.
-- Only the tiles that fit on screen exist; scrolling reuses them, so a 500-game library costs the same
-- as a 16-game one. Games come from FA.ScanGames (UI/Main.lua): { title, id, system, addon, cover,
-- letter ("A".."Z" or "#"), sortKey }. Covers are 256x256 TGAs with the picture in the top-left 3:4.
local _, FA = ...

local COLS, GAP, TITLE_H = 4, 10, 30
local LETTERS = { "#" }
for c = 65, 90 do LETTERS[#LETTERS + 1] = string.char(c) end
local CART = "Interface\\AddOns\\ForeverArcade\\Media\\Console\\cart"

function FA.NewShelf(parent, onPick)
  local shelf = { tiles = {}, letters = {} }
  local all, shown, legacy = {}, {}, {}
  local top = 0                  -- first visible row (0-based)
  local rows = 1

  -- search box and count
  local search = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  search:SetAutoFocus(false)
  search:SetSize(200, 20)
  search:SetPoint("TOPLEFT", 16, -34)
  search:SetMaxLetters(40)
  shelf.search = search
  local hint = search:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  hint:SetPoint("LEFT", 4, 0); hint:SetText("Search your games")
  local count = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  count:SetPoint("LEFT", search, "RIGHT", 10, 0)

  -- A-Z strip
  local strip = CreateFrame("Frame", nil, parent)
  strip:SetPoint("TOPLEFT", 10, -58); strip:SetPoint("TOPRIGHT", -10, -58); strip:SetHeight(18)
  for i, ch in ipairs(LETTERS) do
    local b = CreateFrame("Button", nil, strip)
    b:SetHeight(18)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetAllPoints(); fs:SetText(ch)
    b.text = fs
    b:SetScript("OnClick", function() shelf.jump(ch) end)
    shelf.letters[ch] = b
  end

  -- grid and scroll bar
  local grid = CreateFrame("Frame", nil, parent)
  grid:SetPoint("TOPLEFT", 10, -82); grid:SetPoint("BOTTOMRIGHT", -24, 24)
  grid:EnableMouseWheel(true)
  shelf.grid = grid
  local bar = CreateFrame("Slider", nil, parent)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(10)
  bar:SetPoint("TOPRIGHT", -8, -82); bar:SetPoint("BOTTOMRIGHT", -8, 24)
  local thumb = bar:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(1, 1, 1, 0.35); thumb:SetSize(8, 30)
  bar:SetThumbTexture(thumb)
  local barBg = bar:CreateTexture(nil, "BACKGROUND")
  barBg:SetAllPoints(); barBg:SetColorTexture(1, 1, 1, 0.06)
  bar:SetValueStep(1)
  bar:SetMinMaxValues(0, 0)

  -- old single-game folders
  local note = CreateFrame("Frame", nil, parent)
  note:SetPoint("BOTTOMLEFT", 14, 4); note:SetPoint("BOTTOMRIGHT", -14, 4); note:SetHeight(16)
  local noteText = note:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  noteText:SetAllPoints(); noteText:SetJustifyH("LEFT")
  note:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Old single-game folders")
    GameTooltip:AddLine("These games are in your letter folders now, so these folders in Interface\\AddOns can be deleted:", 1, 1, 1, true)
    for _, name in ipairs(legacy) do GameTooltip:AddLine(name, 0.8, 0.8, 0.8) end
    GameTooltip:Show()
  end)
  note:SetScript("OnLeave", function() GameTooltip:Hide() end)
  shelf.notice = noteText

  local function maxTop() return math.max(0, math.ceil(#shown / COLS) - rows) end

  local function newTile()
    local t = CreateFrame("Button", nil, grid)
    local bg = t:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(16 / 255, 16 / 255, 20 / 255, 1)
    t.bg = bg
    t.cover = t:CreateTexture(nil, "ARTWORK")
    t.cart = t:CreateTexture(nil, "ARTWORK")
    t.cart:SetTexture(CART)
    t.cart:SetTexCoord(0, 160 / 512, 0, 90 / 256)
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.label:SetPoint("CENTER", t.cart, "CENTER", 0, -4)
    t.title = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.title:SetPoint("TOPLEFT", bg, "BOTTOMLEFT", 0, -3); t.title:SetPoint("TOPRIGHT", bg, "BOTTOMRIGHT", 0, -3)
    t.title:SetHeight(TITLE_H - 4); t.title:SetJustifyV("TOP"); t.title:SetWordWrap(true)
    if t.title.SetMaxLines then t.title:SetMaxLines(2) end
    t.tag = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t.tag:SetPoint("TOPRIGHT", bg, "TOPRIGHT", -4, -4)
    local hl = t:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(bg); hl:SetColorTexture(1, 1, 1, 0.12)
    t:SetScript("OnClick", function(self) if self.game then onPick(self.game) end end)
    t:SetScript("OnMouseWheel", function(_, d) shelf.scroll(-d) end)
    t:EnableMouseWheel(true)
    shelf.tiles[#shelf.tiles + 1] = t
    return t
  end

  local tileW, coverH = 120, 160
  local function layout()
    local W, H = grid:GetWidth() or 0, grid:GetHeight() or 0
    if W < 100 then W = 520 end
    if H < 100 then H = 400 end
    tileW = (W - GAP * (COLS - 1)) / COLS
    coverH = tileW * 4 / 3
    rows = math.max(1, math.floor((H + GAP) / (coverH + TITLE_H + GAP)))
    local sw = strip:GetWidth() or 0
    if sw < 100 then sw = W end
    for i, ch in ipairs(LETTERS) do
      local b = shelf.letters[ch]
      b:SetWidth(sw / #LETTERS)
      b:ClearAllPoints(); b:SetPoint("LEFT", (i - 1) * sw / #LETTERS, 0)
    end
  end

  local function refresh()
    top = math.min(math.max(top, 0), maxTop())
    local need = COLS * rows
    for i = 1, need do
      local t = shelf.tiles[i] or newTile()
      local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", col * (tileW + GAP), -row * (coverH + TITLE_H + GAP))
      t:SetSize(tileW, coverH + TITLE_H)
      t.bg:ClearAllPoints(); t.bg:SetPoint("TOPLEFT"); t.bg:SetSize(tileW, coverH)
      local g = shown[top * COLS + i]
      t.game = g
      if g then
        if g.cover then
          t.cover:SetTexture(g.cover)
          t.cover:SetTexCoord(0, 0.75, 0, 1)
          t.cover:ClearAllPoints(); t.cover:SetAllPoints(t.bg)
          t.cover:Show(); t.cart:Hide(); t.label:Hide()
        else
          t.cover:Hide()
          t.cart:ClearAllPoints(); t.cart:SetPoint("CENTER", t.bg, "CENTER"); t.cart:SetSize(tileW - 8, (tileW - 8) * 90 / 160)
          t.cart:Show()
          t.label:SetWidth(tileW - 24); t.label:SetText(g.title); t.label:Show()
        end
        t.title:SetText(g.title)
        t.tag:SetText(g.system == "SNES" and "SNES" or "")
        t:Show()
      else
        t:Hide()
      end
    end
    for i = need + 1, #shelf.tiles do shelf.tiles[i]:Hide(); shelf.tiles[i].game = nil end
    bar:SetMinMaxValues(0, maxTop())
    bar:SetValue(top)
    bar:SetShown(maxTop() > 0)
    local text = search:GetText() or ""
    count:SetText(text ~= "" and (#shown .. " of " .. #all .. " games") or (#all .. " games"))
    hint:SetShown(text == "" and not search:HasFocus())
  end

  local function applyFilter()
    local text = (search:GetText() or ""):lower()
    wipe(shown)
    for _, g in ipairs(all) do
      if text == "" or g.title:lower():find(text, 1, true) then shown[#shown + 1] = g end
    end
    top = 0
    refresh()
  end

  function shelf.setGames(list, old)
    all, legacy = list or {}, old or {}
    local has = {}
    for _, g in ipairs(all) do has[g.letter or "#"] = true end
    for _, ch in ipairs(LETTERS) do
      local b = shelf.letters[ch]
      b:SetAlpha(has[ch] and 1 or 0.3)
      b:SetEnabled(has[ch] and true or false)
    end
    if #legacy > 0 then
      noteText:SetText(#legacy .. " old single-game folder" .. (#legacy > 1 and "s" or "") ..
        " can be deleted from AddOns (now in your letter folders). Point here for the names.")
      note:Show(); noteText:Show()
    else
      note:Hide(); noteText:Hide()
    end
    layout()
    applyFilter()
  end
  function shelf.filter(text) search:SetText(text or ""); applyFilter() end
  function shelf.scroll(rowsBy) top = top + rowsBy; refresh() end
  function shelf.jump(letter)
    if (search:GetText() or "") ~= "" then search:SetText(""); applyFilter() end
    for i, g in ipairs(shown) do
      if (g.letter or "#") == letter then top = math.floor((i - 1) / COLS); refresh(); return end
    end
  end
  function shelf.count() return #shown end
  function shelf.first() return top * COLS + 1 end
  function shelf.tileCount() return #shelf.tiles end
  function shelf.visibleTiles()
    local n = 0
    for _, t in ipairs(shelf.tiles) do if t:IsShown() then n = n + 1 end end
    return n
  end
  function shelf.relayout() layout(); refresh() end

  search:SetScript("OnTextChanged", function() applyFilter() end)
  search:SetScript("OnEscapePressed", function(self)
    if (self:GetText() or "") ~= "" then self:SetText(""); applyFilter() end
    self:ClearFocus()
  end)
  search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  search:SetScript("OnEditFocusGained", function() hint:Hide() end)
  search:SetScript("OnEditFocusLost", function(self) hint:SetShown((self:GetText() or "") == "") end)
  grid:SetScript("OnMouseWheel", function(_, d) shelf.scroll(-d) end)
  grid:SetScript("OnSizeChanged", function() shelf.relayout() end)
  bar:SetScript("OnValueChanged", function(_, v)
    v = math.floor((v or 0) + 0.5)
    if v ~= top then top = v; refresh() end
  end)
  return shelf
end
