-- ForeverArcade APU: tracks the state of the NES sound channels (pulse 1/2, triangle, noise)
-- precisely enough to know, each frame, which note each channel is playing and how loud.
-- WoW can't synthesize audio, so UI/Audio.lua turns this into pre-rendered tone samples.
local _, FA = ...
local floor = math.floor

local LEN = { [0] = 10, 254, 20, 2, 40, 4, 80, 6, 160, 8, 60, 10, 14, 12, 26, 14,
              12, 16, 24, 18, 48, 20, 96, 22, 192, 24, 72, 26, 16, 28, 32, 30 }
FA.NOISE_PERIODS = { [0] = 4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068 }
local CPU_HZ = 1789773

local function newEnvChannel()
  return { en = false, len = 0, halt = false, const = false, volP = 0,
           start = false, div = 0, decay = 0, timer = 0 }
end

function FA.NewAPU()
  local apu = {}
  local A = {
    p = { [1] = newEnvChannel(), [2] = newEnvChannel() },
    t = { en = false, len = 0, control = false, linReload = 0, lin = 0, linFlag = false, timer = 0 },
    n = newEnvChannel(),
    mode = 0, step = 0,
    d = { rate = 0, addr = 0, len = 0, active = false, trig = false },
  }
  for i = 1, 2 do
    local c = A.p[i]
    c.duty, c.swEn, c.swP, c.swNeg, c.swShift, c.swReload, c.swDiv = 0, false, 0, false, 0, false, 0
  end
  A.n.mode, A.n.period = 0, 0
  apu.state = A

  local function sweepTarget(c, i)
    local change = floor(c.timer / 2 ^ c.swShift)
    if c.swNeg then return c.timer - change - (i == 1 and 1 or 0) end
    return c.timer + change
  end
  local function muted(c, i) return c.timer < 8 or sweepTarget(c, i) > 0x7FF end

  local function envClock(c)
    if c.start then
      c.start = false; c.decay = 15; c.div = c.volP
    elseif c.div == 0 then
      c.div = c.volP
      if c.decay > 0 then c.decay = c.decay - 1 elseif c.halt then c.decay = 15 end
    else
      c.div = c.div - 1
    end
  end

  local function quarter()
    envClock(A.p[1]); envClock(A.p[2]); envClock(A.n)
    local t = A.t
    if t.linFlag then t.lin = t.linReload elseif t.lin > 0 then t.lin = t.lin - 1 end
    if not t.control then t.linFlag = false end
  end
  local function half()
    for i = 1, 2 do
      local c = A.p[i]
      if not c.halt and c.len > 0 then c.len = c.len - 1 end
      if c.swDiv == 0 and c.swEn and c.swShift > 0 and not muted(c, i) then c.timer = sweepTarget(c, i) end
      if c.swDiv == 0 or c.swReload then c.swDiv = c.swP; c.swReload = false else c.swDiv = c.swDiv - 1 end
    end
    if not A.t.control and A.t.len > 0 then A.t.len = A.t.len - 1 end
    if not A.n.halt and A.n.len > 0 then A.n.len = A.n.len - 1 end
  end

  -- Called 4 times per video frame (~240 Hz frame sequencer).
  function apu.clockStep()
    local s = A.step
    if A.mode == 0 then
      quarter()
      if s == 1 or s == 3 then half() end
      A.step = (s + 1) % 4
    else
      if s ~= 3 then quarter() end
      if s == 1 or s == 4 then half() end
      A.step = (s + 1) % 5
    end
  end

  function apu.write(a, v)
    if a <= 0x4007 then
      local i = a < 0x4004 and 1 or 2
      local c, r = A.p[i], a % 4
      if r == 0 then
        c.duty = floor(v / 64); c.halt = v % 64 >= 32; c.const = v % 32 >= 16; c.volP = v % 16
      elseif r == 1 then
        c.swEn = v >= 128; c.swP = floor(v / 16) % 8; c.swNeg = v % 16 >= 8; c.swShift = v % 8; c.swReload = true
      elseif r == 2 then
        c.timer = c.timer - c.timer % 256 + v
      else
        c.timer = c.timer % 256 + (v % 8) * 256
        if c.en then c.len = LEN[floor(v / 8)] end
        c.start = true
      end
    elseif a <= 0x400B then
      local t = A.t
      if a == 0x4008 then t.control = v >= 128; t.linReload = v % 128
      elseif a == 0x400A then t.timer = t.timer - t.timer % 256 + v
      elseif a == 0x400B then
        t.timer = t.timer % 256 + (v % 8) * 256
        if t.en then t.len = LEN[floor(v / 8)] end
        t.linFlag = true
      end
    elseif a <= 0x400F then
      local n = A.n
      if a == 0x400C then n.halt = v % 64 >= 32; n.const = v % 32 >= 16; n.volP = v % 16
      elseif a == 0x400E then n.mode = floor(v / 128); n.period = v % 16
      elseif a == 0x400F then
        if n.en then n.len = LEN[floor(v / 8)] end
        n.start = true
      end
    elseif a >= 0x4010 and a <= 0x4013 then
      local d = A.d
      if a == 0x4010 then d.rate = v % 16
      elseif a == 0x4012 then d.addr = v
      elseif a == 0x4013 then d.len = v end
    elseif a == 0x4015 then
      local d = A.d
      if floor(v / 16) % 2 == 1 then d.trig = true; d.active = true else d.active = false end
      A.p[1].en = v % 2 == 1; A.p[2].en = floor(v / 2) % 2 == 1
      A.t.en = floor(v / 4) % 2 == 1; A.n.en = floor(v / 8) % 2 == 1
      if not A.p[1].en then A.p[1].len = 0 end
      if not A.p[2].en then A.p[2].len = 0 end
      if not A.t.en then A.t.len = 0 end
      if not A.n.en then A.n.len = 0 end
    elseif a == 0x4017 then
      A.mode = floor(v / 128); A.step = 0
      if A.mode == 1 then quarter(); half() end
    end
  end

  function apu.status()
    return (A.p[1].len > 0 and 1 or 0) + (A.p[2].len > 0 and 2 or 0) + (A.t.len > 0 and 4 or 0) + (A.n.len > 0 and 8 or 0)
  end

  -- Fills `out` with what each channel is doing now. vol 0 = silent.
  -- out[1], out[2] = pulses {freq, vol, duty}; out[3] = triangle {freq, vol}; out[4] = noise {period, vol, mode}
  function apu.voices(out)
    for i = 1, 2 do
      local c, o = A.p[i], out[i]
      local vol = c.const and c.volP or c.decay
      if c.en and c.len > 0 and vol > 0 and not muted(c, i) then
        o.freq = CPU_HZ / (16 * (c.timer + 1)); o.vol = vol; o.duty = c.duty
      else
        o.vol = 0
      end
    end
    local t, o3 = A.t, out[3]
    if t.en and t.len > 0 and t.lin > 0 and t.timer >= 2 then
      o3.freq = CPU_HZ / (32 * (t.timer + 1)); o3.vol = 15
    else
      o3.vol = 0
    end
    local n, o4 = A.n, out[4]
    local nv = n.const and n.volP or n.decay
    if n.en and n.len > 0 and nv > 0 then o4.period = n.period; o4.vol = nv; o4.mode = n.mode else o4.vol = 0 end
    return out
  end

  -- Returns rate, length register of a DMC sample started since the last call (or nil).
  function apu.takeDrum()
    local d = A.d
    if d.trig then d.trig = false; return d.rate, d.len end
  end

  function apu.getState()
    local function deep(x)
      if type(x) ~= "table" then return x end
      local c = {}
      for k, v in pairs(x) do c[k] = deep(v) end
      return c
    end
    return deep(A)
  end
  function apu.setState(s)
    local function into(dst, src)
      for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then into(dst[k], v) else dst[k] = v end
      end
    end
    into(A, s)
  end

  return apu
end
