-- ForeverArcade audio: plays the emulated NES channels through WoW using pre-rendered tones.
-- Each frame, every channel's note/volume is looked up in Media/Sound; when it changes the old
-- tone is stopped and the new one started. Held notes are re-triggered before the 2 s file ends.
local ADDON, FA = ...
local floor, log, ceil = math.floor, math.log, math.ceil

local DIR = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Sound\\"
local RETRIGGER = 1.85 -- seconds; tone files are 2 s long
local LOG2 = log(2)
local function midi(f) return floor(69 + 12 * log(f / 440) / LOG2 + 0.5) end

function FA.ToneKey(i, v)
  if v.vol == 0 then return nil end
  local q = ceil(v.vol / 4)
  if i <= 2 then
    local m = midi(v.freq)
    if m < 24 or m > 108 then return nil end
    local d = v.duty
    if d == 3 then d = 1 end -- 75% duty sounds like 25%
    return "p" .. d .. "_" .. m .. "_" .. q
  elseif i == 3 then
    local m = midi(v.freq)
    if m < 12 or m > 108 then return nil end
    return "t_" .. m
  end
  return "n" .. v.mode .. "_" .. v.period .. "_" .. q
end

-- DMC samples can't be reproduced from pre-made tones, so drum hits are approximated:
-- short fast samples sound like hats, slow/long ones like kicks, the rest like snares.
local DMC_HZ = { [0] = 4182, 4710, 5264, 5593, 6258, 7046, 7919, 8363, 9420, 11186, 12604, 13983, 16885, 21307, 24858, 33144 }
function FA.DrumKey(rate, lenReg)
  local bytes = lenReg * 16 + 1
  local dur = bytes * 8 / DMC_HZ[rate]
  if bytes <= 145 and rate >= 13 then return "d_hat" end
  if rate <= 9 or dur > 0.18 then return "d_kick" end
  return "d_snare"
end

function FA.NewAudio()
  local au = { enabled = true, drums = true }
  local lastDrum, drumHandle = 0, nil
  local ch, voices = {}, {}
  for i = 1, 4 do ch[i] = { t = 0 }; voices[i] = { vol = 0 } end

  local function stop(c, fade)
    if c.h then StopSound(c.h, fade or 25) end
    c.h, c.key = nil, nil
  end

  function au.update(apu, now)
    apu.voices(voices)
    local rate, len = apu.takeDrum()
    if rate and au.enabled and au.drums and now - lastDrum > 0.045 then
      local ok, h = PlaySoundFile(DIR .. FA.DrumKey(rate, len) .. ".ogg", FA.SOUND_CHANNEL)
      if ok then drumHandle = h end
      lastDrum = now
    end
    for i = 1, 4 do
      local c = ch[i]
      local key = au.enabled and FA.ToneKey(i, voices[i]) or nil
      if key ~= c.key or (key and now - c.t > RETRIGGER) then
        local old, same = c.h, key == c.key
        c.h = nil
        if key then
          local ok, h = PlaySoundFile(DIR .. key .. ".ogg", FA.SOUND_CHANNEL)
          if ok then c.h = h end
          c.t = now
        end
        if old then StopSound(old, same and 60 or 25) end
        c.key = key
      end
    end
  end

  function au.stopAll() for i = 1, 4 do stop(ch[i]) end end
  return au
end
