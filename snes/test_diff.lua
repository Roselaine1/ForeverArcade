-- Differential test: random programs run on a 1-instruction-per-block CPU and a long-block CPU
-- (the recompiler) must stay identical at every block boundary, including self-modifying code.
local FA = ...
local floor = math.floor
local function makeSystem(seed, maxLen)
  local mem = {}
  local cpu
  local function rd(a) return mem[a] or 0 end
  local function wr(a, v)
    mem[a] = v
    local pg = floor(a / 256)
    if cpu.codePage[pg] then cpu.invalidate(pg) end
  end
  cpu = FA.New65816(rd, wr, rd, { maxLen = maxLen })
  return cpu, mem
end
local fails, blocks, instrs = 0, 0, 0
for seed = 1, tonumber(arg_seeds or 60) do
  math.randomseed(seed)
  local init = {}
  -- code + data live in a few small regions so programs keep hitting the same memory (and themselves)
  local regions = { 0x000000, 0x008000, 0x7E0000, 0x018000 }
  for _, base in ipairs(regions) do
    for i = 0, 0x7FF do
      local v = math.random(0, 255)
      if v == 0xCB or v == 0xDB then v = 0xEA end -- no WAI/STP
      init[base + i] = v
    end
  end
  -- vectors point into the code region
  for _, vec in ipairs({ 0xFFE4, 0xFFE6, 0xFFEA, 0xFFEE, 0xFFF4, 0xFFFA, 0xFFFC, 0xFFFE }) do
    init[vec] = math.random(0, 255); init[vec + 1] = 0x80
  end
  local c1, m1 = makeSystem(seed, 1)
  local c2, m2 = makeSystem(seed, 48)
  for a, v in pairs(init) do m1[a] = v; m2[a] = v end
  local startPC = 0x8000 + math.random(0, 0x7FF)
  for _, c in ipairs({ c1, c2 }) do
    local s = c.st
    s.E = seed % 2; s.PB = 0; s.PC = startPC; s.SP = 0x01F0; s.D = (seed % 3 == 0) and 0x0100 or 0
    s.DB = 0x7E; s.A = 0x1234; s.X = 0x56; s.Y = 0x78; c.setP(0x34); c.normalize()
  end
  math.randomseed(seed) -- (same init on both)
  local s1, s2 = c1.st, c2.st
  local ok = true
  for b = 1, 400 do
    c2.run(1) -- exactly one compiled block
    blocks = blocks + 1
    local guard = 0
    while s1.cyc < s2.cyc and guard < 200 do c1.step(); guard = guard + 1; instrs = instrs + 1 end
    for _, k in ipairs({ "A", "X", "Y", "SP", "D", "DB", "PB", "PC", "C", "Z", "I", "DF", "XF", "MF", "V", "N", "E", "cyc" }) do
      if s1[k] ~= s2[k] then ok = false; print(string.format("seed %d block %d: %s single=%s block=%s", seed, b, k, tostring(s1[k]), tostring(s2[k]))) break end
    end
    if not ok then break end
  end
  if ok then
    for a, v in pairs(m1) do if m2[a] ~= v then ok = false; print(string.format("seed %d: memory %06X differs", seed, a)); break end end
  end
  if not ok then fails = fails + 1 end
end
print(string.format("differential: %d programs, %d blocks compared, %d single steps, %d failures", tonumber(arg_seeds or 60), blocks, instrs, fails))
