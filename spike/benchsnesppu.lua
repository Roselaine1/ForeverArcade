-- SNES graphics workload estimate: mode 1 (two 4bpp layers + one 2bpp layer) with sprites and
-- priority, 256x224, using a decoded-tile cache (the fastest approach available in plain Lua).
local floor = math.floor
-- decoded tile rows: rowCache[tile*8 + row] = {8 colour indices}; built once (VRAM writes would invalidate)
local rowCache = {}
for i = 0, 4096 * 8 - 1 do
  local r = {}
  for k = 1, 8 do r[k] = (i * 7 + k * 3) % 16 end
  rowCache[i] = r
end
local tilemap = {}
for i = 0, 3 * 4096 - 1 do tilemap[i] = (i * 37) % 65536 end -- tile + palette + priority + flip bits
local cgram = {}
for i = 0, 255 do cgram[i] = i * 97 % 32768 end
local line, prio = {}, {}
local function renderLine(y)
  for x = 0, 255 do line[x] = cgram[0]; prio[x] = -1 end
  for layer = 0, 2 do
    local scrollX, scrollY = layer * 13, layer * 7
    local yy = (y + scrollY) % 256
    local row = yy % 8
    local mapBase = layer * 4096 + floor(yy / 8) * 32
    local x = -(scrollX % 8)
    local tx = floor(scrollX / 8)
    local bpp4 = layer < 2
    for _ = 0, 32 do
      local e = tilemap[mapBase + tx % 32]
      local tile = e % 1024
      local pal = floor(e / 1024) % 8
      local p = floor(e / 8192) % 2 + (2 - layer) * 2
      local flipH = floor(e / 16384) % 2 == 1
      local r = rowCache[tile * 8 + row]
      local base = bpp4 and pal * 16 or pal * 4
      for k = 1, 8 do
        local px = x + (flipH and (9 - k) or k) - 1
        local c = r[k]
        if not bpp4 then c = c % 4 end
        if c ~= 0 and px >= 0 and px < 256 and p > prio[px] then line[px] = cgram[base + c]; prio[px] = p end
      end
      x = x + 8; tx = tx + 1
    end
  end
  -- sprites: ~10 per line, 16 px wide
  for s = 0, 9 do
    local sx = (s * 29 + y) % 240
    local r = rowCache[(s * 4) * 8 + y % 8]
    for k = 1, 8 do
      local c = r[k]
      if c ~= 0 then local px = sx + k - 1; line[px] = cgram[128 + c]; line[px + 8] = cgram[128 + c] end
    end
  end
end
local t0 = os.clock()
local frames = 0
while os.clock() - t0 < 3 do
  for y = 0, 223 do renderLine(y) end
  frames = frames + 1
end
print(string.format("SNES mode-1 graphics: %.1f ms per frame (%.1f fps graphics only)", (os.clock() - t0) / frames * 1000, frames / (os.clock() - t0)))
