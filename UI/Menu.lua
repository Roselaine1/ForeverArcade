-- Right-click menu: WoW's own context menu where the client has it, else a plain list.
-- Entries: { title = "..." } | { divider = true } | { text, fn } | { check = true, text, get, fn }.
local ADDON, FA = ...

local plain
local function PlainMenu(owner, list)
  if not plain then
    plain = CreateFrame("Frame", "ForeverArcadeMenu", UIParent)
    plain:SetFrameStrata("TOOLTIP")
    plain:EnableMouse(true)
    plain.bg = plain:CreateTexture(nil, "BACKGROUND")
    plain.bg:SetAllPoints(); plain.bg:SetColorTexture(0.05, 0.05, 0.08, 0.95)
    plain.rows = {}
    tinsert(UISpecialFrames, "ForeverArcadeMenu")
    plain:Hide()
  end
  if plain:IsShown() then plain:Hide(); return end
  local y = -6
  for i, en in ipairs(list) do
    local r = plain.rows[i]
    if not r then
      r = CreateFrame("Button", nil, plain)
      r:SetSize(170, 16)
      r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      r.text:SetPoint("LEFT", 8, 0)
      r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
      plain.rows[i] = r
    end
    r:ClearAllPoints(); r:SetPoint("TOPLEFT", plain, "TOPLEFT", 4, y)
    local label = en.title and ("|cffffd100" .. en.title .. "|r") or en.divider and " " or
      (en.check and ((en.get() and "|cff40ff40[x]|r " or "[  ] ") .. en.text) or en.text)
    r.text:SetText(label)
    r:SetScript("OnClick", en.fn and function() plain:Hide(); en.fn() end or nil)
    r:Show()
    y = y - (en.divider and 8 or 16)
  end
  for i = #list + 1, #plain.rows do plain.rows[i]:Hide() end
  plain:SetSize(178, -y + 6)
  plain:ClearAllPoints()
  local cx, cy = GetCursorPosition()
  local s = UIParent:GetEffectiveScale()
  plain:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", cx / s, cy / s)
  plain:Show()
end

function FA.OpenMenu(owner, list)
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      for _, en in ipairs(list) do
        if en.title then root:CreateTitle(en.title)
        elseif en.divider then root:CreateDivider()
        elseif en.check then root:CreateCheckbox(en.text, function() return en.get() and true or false end, en.fn)
        else root:CreateButton(en.text, en.fn) end
      end
    end)
  else
    PlainMenu(owner, list)
  end
end
