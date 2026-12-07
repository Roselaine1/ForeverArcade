-- Volume: WoW has no per-sound volume, so Forever Arcade plays everything on a channel of
-- its own (Ambience) and, only while the TV is open, sets that channel to the arcade's
-- volume knob. Your own Ambience settings come back when the TV closes, at logout, or at
-- the next login after a crash (they're kept in ForeverArcadeDB.savedCV meanwhile).
-- Tides Aloft does the same with its own sliders.
local ADDON, FA = ...
local floor = math.floor
FA.SOUND_CHANNEL = "Ambience"
local CV = { "Sound_AmbienceVolume", "Sound_EnableAmbience" }

function FA.NewVolume(db)
  local V = { active = false }
  local function set(k, v) if GetCVar(k) ~= tostring(v) then SetCVar(k, v) end end
  function V.level() return db.volume or 0.8 end
  -- the TV is open: the channel follows the knob
  function V.apply()
    V.active = true
    db.savedCV = db.savedCV or {}
    for _, k in ipairs(CV) do
      if db.savedCV[k] == nil then db.savedCV[k] = GetCVar(k) end
    end
    local v = V.level()
    set("Sound_EnableAmbience", v > 0 and 1 or 0)
    set("Sound_AmbienceVolume", ("%.2f"):format(v))
  end
  -- the TV is closed: your own settings come back
  function V.restore()
    V.active = false
    if not db.savedCV then return end
    for k, v in pairs(db.savedCV) do if v ~= nil then set(k, v) end end
    db.savedCV = nil
  end
  function V.set(v)
    v = math.max(0, math.min(1, v))
    db.volume = floor(v * 100 + 0.5) / 100
    if V.active then V.apply() end
    return db.volume
  end
  return V
end
