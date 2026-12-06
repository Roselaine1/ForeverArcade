-- 8-bit AND/OR/XOR lookup tables (index = a * 256 + b). Avoids per-op function calls.
local _, FA = ...
local AND, OR, XOR = {}, {}, {}
for a = 0, 255 do
  for b = 0, 255 do
    local r_and, r_or, r_xor, bit = 0, 0, 0, 1
    local x, y = a, b
    for _ = 1, 8 do
      local xa, yb = x % 2, y % 2
      if xa == 1 and yb == 1 then r_and = r_and + bit end
      if xa == 1 or yb == 1 then r_or = r_or + bit end
      if xa ~= yb then r_xor = r_xor + bit end
      x = (x - xa) / 2; y = (y - yb) / 2; bit = bit * 2
    end
    local i = a * 256 + b
    AND[i], OR[i], XOR[i] = r_and, r_or, r_xor
  end
end
FA.AND, FA.OR, FA.XOR = AND, OR, XOR
