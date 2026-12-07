-- ForeverArcade SNES sound player.
-- WoW can't mix audio, so SNES sound works in two halves:
--  * learning: every note the sound chip plays (sample, envelope, pitch, volume level, echo settings,
--    how long it was held and how it ended) is written to ForeverArcadeDB.snesNotes[gameId], with the
--    BRR sample data and echo parameters.
--  * playing: the converter page turns those notes into .ogg files (a "sound pack" addon). Each key-on
--    plays its file. When a note ends, a note with echo hands over to a "tail" file (its release plus
--    the echo that rings on); others stop with a short fade. Long holds, pitch slides, volume changes
--    and noise-rate changes switch to "continuation" files holding the looped part of the sample.
-- Echo is a linear filter, so each note's echo can be rendered on its own and the results add up the
-- same way the console's single echo buffer would. Notes a pack doesn't have yet stay silent and are
-- recorded for the next pack build.
local ADDON, FA = ...
local floor, log, max, abs = math.floor, math.log, math.max, math.abs
local fmt = string.format

local LOG2 = log(2)
local MAX_HOLD = 1000       -- centiseconds of hold time worth recording (10 s)
local MAX_SAMPLE_BYTES = 3000000 -- learned sample data per game (hex), so streaming games can't flood
local MAX_NOTES = 20000           -- SavedVariables
FA.SNES_LEVEL_STEP = 3      -- dB per volume level; level 0 = full volume
FA.SNES_LEVELS = 9          -- levels 0..8 (down to -24 dB); quieter than -25.5 dB is silent
FA.SNES_TAIL_STEP = 2       -- tail files are made per 20 ms of hold time (2 centiseconds)

-- volume level for an amplitude 0..1, or nil when it's too quiet to bother
function FA.SnesLevel(amp)
  if amp <= 0 then return nil end
  local db = 20 * log(amp) / log(10)
  local i = floor(-db / FA.SNES_LEVEL_STEP + 0.5)
  if i < 0 then i = 0 end
  if i >= FA.SNES_LEVELS then return nil end
  return i
end

-- file keys: <sample id | n<noise clock>>_<a<adsr1><adsr2> | g<gain>>_<pitch>_<level>[_e<echo id>]
-- plus _c for a continuation, or _t<r|x|g<gain>><hold in 20 ms> for a tail
function FA.SnesEnvKey(a1, a2, g)
  if a1 >= 128 then return fmt("a%02x%02x", a1, a2) end
  return fmt("g%02x", g)
end
function FA.SnesNoteKey(sid, env, pitch, lvl, echo, cont)
  return sid .. "_" .. env .. "_" .. fmt("%04x", pitch) .. "_" .. lvl .. (echo and ("_e" .. echo) or "") .. (cont and "_c" or "")
end

-- seconds for a GAIN decrease mode to fade a full envelope to silence (for StopSound's fade)
local RATE = { [0] = 0, 2048, 1536, 1280, 1024, 768, 640, 512, 384, 320, 256, 192, 160, 128, 96, 80, 64,
  48, 40, 32, 24, 20, 16, 12, 10, 8, 6, 5, 4, 3, 2, 1 }
local function gainFade(g)
  local mode, r = floor(g / 32) % 4, g % 32
  local period = RATE[r]
  if period == 0 then return nil end
  if mode == 0 then return 64 * period / 32000 end   -- linear: 2048 / 32 steps
  if mode == 1 then return 600 * period / 32000 end  -- exponential, to about -40 dB
  return nil
end

local function abs8(v) return v >= 128 and 256 - v or v end

-- echo parameters that apply to voice v right now, as id, params (or nil)
local function echoOf(dsp, v)
  if floor(dsp[0x4D] / 2 ^ v) % 2 == 0 then return nil end      -- EON off for this voice
  if floor(dsp[0x6C] / 32) % 2 == 1 then return nil end          -- echo writes disabled
  local ev = max(abs8(dsp[0x2C]), abs8(dsp[0x3C]))
  if ev == 0 then return nil end
  local fir = {}
  for k = 0, 7 do fir[k + 1] = fmt("%02x", dsp[0x0F + k * 16]) end
  local p = { d = dsp[0x7D] % 16, f = dsp[0x0D], v = ev, m = max(abs8(dsp[0x0C]), abs8(dsp[0x1C])), c = table.concat(fir) }
  local h = 0
  local s = p.d .. "," .. p.f .. "," .. p.v .. "," .. p.m .. "," .. p.c
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 16777213 end
  return fmt("%06x", h), p
end

function FA.NewSnesAudio()
  local A = { enabled = true }
  local pack, learn -- pack: { dir, files = { [key] = length in centiseconds } }; learn: notes store
  local V = {}
  for v = 0, 7 do V[v] = { on = false } end
  local tails = {} -- echo tails still ringing: handle -> end time
  local stats = { played = 0, missing = 0 }
  A.stats = stats

  local function stopVoice(s, fadeMs)
    if s.h then StopSound(s.h, fadeMs or 20) end
    s.h = nil
  end

  local noteCount = 0
  local function remember(key, holdCs)
    if not learn then return end
    local old = learn.notes[key]
    if not old then
      if noteCount >= MAX_NOTES then return end
      noteCount = noteCount + 1
    end
    if not old or holdCs > old then learn.notes[key] = holdCs > MAX_HOLD and MAX_HOLD or floor(holdCs) end
  end

  -- file for a key: packs share one file between tails whose hold times differ by a step or two
  local function fileFor(key)
    if not pack then return nil end
    local f = pack.alias and pack.alias[key] or key
    return f, pack.files[f]
  end

  local function start(key)
    remember(key, 0)
    local f, len = fileFor(key)
    if not len then stats.missing = stats.missing + 1; return nil end
    if not A.enabled then return nil end
    local ok, h = PlaySoundFile(pack.dir .. f .. ".ogg", FA.SOUND_CHANNEL)
    if not ok then return nil end
    stats.played = stats.played + 1
    return h, len / 100
  end

  local function play(s, key, now)
    stopVoice(s, 12)
    s.key, s.t0 = key, now
    s.h, s.len = start(key)
  end

  -- level of a voice from its volume (signed bytes or register values) and the main volume
  local function levelFrom(l, r, dsp)
    if l < 0 then l = -l elseif l >= 128 then l = 256 - l end
    if r < 0 then r = -r elseif r >= 128 then r = 256 - r end
    local ml, mr = abs8(dsp[0x0C]), abs8(dsp[0x1C])
    return FA.SnesLevel(max(l, r) / 128 * max(ml, mr) / 128)
  end
  local function levelOf(dsp, v) return levelFrom(dsp[v * 16], dsp[v * 16 + 1], dsp) end

  -- ends a note. kind: "r" key-off release, "x" cut by a new key-on, "g<gain>" gain fade.
  -- Echo notes hand over to a tail file (release + echo for this hold time); others just fade.
  local function noteOff(s, now, fadeMs, kind)
    if not s.on then stopVoice(s, fadeMs); return end
    local hold = (now - s.held) * 100
    if s.baseOpen then remember(s.baseKey, hold) end
    if s.contKey then remember(s.contKey, (now - s.t0) * 100) end
    if s.echo and s.baseOpen and kind then
      local key = s.baseKey .. "_t" .. kind .. floor(hold / FA.SNES_TAIL_STEP + 0.5)
      stopVoice(s, 4)
      local h, len = start(key)
      if h then tails[h] = now + len end
    else
      stopVoice(s, fadeMs)
    end
    s.on, s.contKey = false, nil
  end

  -- learn store for this game (may be nil) and its sound pack (may be nil)
  function A.setGame(learnStore, soundPack)
    for v = 0, 7 do V[v].on = false; stopVoice(V[v], 10) end
    learn, pack = learnStore, soundPack
    noteCount = 0
    if learn then
      learn.echo = learn.echo or {}
      for _ in pairs(learn.notes) do noteCount = noteCount + 1 end
    end
    stats.played, stats.missing = 0, 0
  end

  function A.stopAll()
    for v = 0, 7 do stopVoice(V[v], 10) end
    for h in pairs(tails) do StopSound(h, 10); tails[h] = nil end
  end

  local function keyOn(ev, dsp, now)
    local s = V[ev.v]
    s.pendingEnv = nil
    noteOff(s, now, 12, "x")
    local sid
    if ev.noise then sid = "n" .. ev.nclk
    else
      local smp = ev.s
      sid = smp.id
      if learn and not learn.samples[sid] then
        local size = #smp.hex + (smp.loopHex and #smp.loopHex or 0)
        if (learn.bytes or 0) + size > MAX_SAMPLE_BYTES then return end -- full: don't learn new samples
        learn.samples[sid] = { h = smp.hex, l = smp.loop, x = smp.loopHex }
        learn.bytes = (learn.bytes or 0) + size
      end
    end
    local lvl = levelFrom(ev.vl, ev.vr, dsp)
    if not lvl then return end -- silent note
    local eid, ep = echoOf(dsp, ev.v)
    if eid and learn and not learn.echo[eid] then learn.echo[eid] = ep end
    s.on, s.held, s.baseOpen = true, now, true
    s.sid, s.env, s.echo = sid, FA.SnesEnvKey(ev.a1, ev.a2, ev.g), eid
    s.noise, s.nclk = ev.noise, ev.nclk
    s.p0 = ev.noise and 0 or ev.p
    s.p, s.lvl = s.p0, lvl
    s.loops = ev.noise or ev.s.loop >= 0
    s.baseKey = FA.SnesNoteKey(sid, s.env, s.p0, lvl, eid)
    play(s, s.baseKey, now)
  end

  -- switch a held note to its looped "continuation" file
  local function continueAt(s, p, lvl, now, changed)
    if s.contKey then remember(s.contKey, (now - s.t0) * 100) end
    if s.baseOpen and changed then
      remember(s.baseKey, (now - s.held) * 100)
      s.baseOpen = false
    end
    s.p, s.lvl = p, lvl
    local key = FA.SnesNoteKey(s.sid, s.env, p, lvl, s.echo, true)
    play(s, key, now)
    s.contKey = key
  end

  function A.update(snes, now)
    local snd, dsp = snes.snd, snes.dsp
    for i = 1, snd.n do
      local ev = snd[i]
      snd[i] = nil
      local k = ev.k
      if k == 1 then keyOn(ev, dsp, now)
      elseif k == 2 then V[ev.v].pendingEnv = nil; noteOff(V[ev.v], now, 25, "r")
      elseif k == 3 then
        -- envelope register writes: drivers often set up the next instrument just before its key-on,
        -- so a change only counts if no key-on follows in this batch
        if V[ev.v].on then V[ev.v].pendingEnv = ev end
      elseif k == 4 and ev.flg >= 64 then -- soft reset or mute: everything stops, echo included
        for v = 0, 7 do V[v].on = false; stopVoice(V[v], 10) end
        for h in pairs(tails) do StopSound(h, 10); tails[h] = nil end
      end
    end
    snd.n = 0
    for h, t in pairs(tails) do if now > t then tails[h] = nil end end
    for v = 0, 7 do
      local s = V[v]
      local ev = s.pendingEnv
      if ev then
        s.pendingEnv = nil
        local env = FA.SnesEnvKey(ev.a1, ev.a2, ev.g)
        if s.on and env ~= s.env then
          if ev.a1 < 128 and ev.g >= 128 and gainFade(ev.g) then -- gain fade-out: the note's ending
            noteOff(s, now, floor(gainFade(ev.g) * 1000), fmt("g%02x", ev.g))
          elseif ev.a1 < 128 and ev.g == 0 then                 -- gain set to zero: cut
            noteOff(s, now, 10, "x")
          elseif s.loops then                                    -- other envelope change mid-note
            s.env = env
            continueAt(s, s.p, s.lvl, now, true)
          end
        end
      end
    end
    -- held notes: pitch slides, volume and noise-rate changes, and holds longer than the file
    local nclk = dsp[0x6C] % 32
    for v = 0, 7 do
      local s = V[v]
      if s.on and s.loops then
        local b = v * 16
        local p, changed = s.p, false
        if s.noise then
          if nclk ~= s.nclk then s.nclk = nclk; s.sid = "n" .. nclk; changed = true end
        elseif s.p0 > 0 then
          local cur = (dsp[b + 2] + dsp[b + 3] * 256) % 16384
          if cur > 0 then
            local semis = 12 * log(cur / s.p0) / LOG2
            local n = floor(semis + 0.5)
            local want = floor(s.p0 * 2 ^ (n / 12) + 0.5)
            if want > 16383 then want = 16383 end
            if want ~= s.p and abs(semis - n) < 0.35 and abs(12 * log(cur / s.p) / LOG2) > 0.6 then p = want end
          end
        end
        local lvl = levelOf(dsp, v)
        if not lvl then noteOff(s, now, 40)
        else
          changed = changed or p ~= s.p or lvl ~= s.lvl
          if changed or (s.len and now - s.t0 >= s.len - 0.03) then continueAt(s, p, lvl, now, changed) end
        end
      end
    end
  end

  -- learned notes vs files in the pack
  function A.coverage()
    if not learn then return 0, 0 end
    local n, have = 0, 0
    for key in pairs(learn.notes) do
      n = n + 1
      local _, len = fileFor(key)
      if len then have = have + 1 end
    end
    return n, have
  end
  return A
end
