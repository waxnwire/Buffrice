-- curve.lua -- envelope curve maths.
-- A monotone cubic (PCHIP / Fritsch-Carlson) curve through the points: smooth, never overshoots.
-- It is the SAME maths as Engine_BuffRice.sc, so the curve drawn on the screen and the grid
-- is the curve you hear. (Checked against SciPy's PchipInterpolator.)
local B = ...
local M = {}

local function sign(v)
  if v > 0 then return 1 elseif v < 0 then return -1 end
  return 0
end

-- shape-preserving three-point end slope
local function pchip_end(h0, h1, del0, del1)
  local dd = (((2 * h0 + h1) * del0) - (h0 * del1)) / (h0 + h1)
  if sign(dd) ~= sign(del0) then
    dd = 0
  elseif sign(del0) ~= sign(del1) and math.abs(dd) > 3 * math.abs(del0) then
    dd = 3 * del0
  end
  return dd
end

-- returns n samples (1..n) of the curve through pts over x = 0..1; sample m is at x = (m-1)/(n-1)
function M.table(pts, n)
  local k = #pts
  local xs, ys = {}, {}
  for i = 1, k do xs[i] = pts[i][1]; ys[i] = pts[i][2] end
  for i = 2, k do
    if xs[i] <= xs[i - 1] then xs[i] = xs[i - 1] + 0.0001 end
  end
  local h, del, d = {}, {}, {}
  for i = 1, k - 1 do
    h[i] = xs[i + 1] - xs[i]
    del[i] = (ys[i + 1] - ys[i]) / h[i]
  end
  if k == 2 then
    d[1] = del[1]
    d[2] = del[1]
  else
    for i = 2, k - 1 do
      if del[i - 1] * del[i] > 0 then
        local w1 = 2 * h[i] + h[i - 1]
        local w2 = h[i] + 2 * h[i - 1]
        d[i] = (w1 + w2) / (w1 / del[i - 1] + w2 / del[i])
      else
        d[i] = 0
      end
    end
    d[1] = pchip_end(h[1], h[2], del[1], del[2])
    d[k] = pchip_end(h[k - 1], h[k - 2], del[k - 1], del[k - 2])
  end
  local tbl = {}
  for m = 1, n do
    local u = (m - 1) / (n - 1)
    local y
    if u <= xs[1] then
      y = ys[1]
    elseif u >= xs[k] then
      y = ys[k]
    else
      local j = 1
      while j < k - 1 and u >= xs[j + 1] do j = j + 1 end
      local t = (u - xs[j]) / h[j]
      local t2 = t * t
      local t3 = t2 * t
      y = (2 * t3 - 3 * t2 + 1) * ys[j] + (t3 - 2 * t2 + t) * h[j] * d[j]
        + (3 * t2 - 2 * t3) * ys[j + 1] + (t3 - t2) * h[j] * d[j + 1]
    end
    tbl[m] = util.clamp(y, 0, 1)
  end
  return tbl
end

-- the grid ENVELOPE page edits n evenly spaced points (x = 0, 1/(n-1), ... 1). This returns
-- the curve's height at each of them, whatever the curve's own points are.
function M.resample(pts, n)
  return M.table(pts, n)
end

-- true if the curve already is n evenly spaced points
function M.is_grid(pts, n)
  if #pts ~= n then return false end
  for i, p in ipairs(pts) do
    if math.abs(p[1] - (i - 1) / (n - 1)) > 0.0005 then return false end
  end
  return true
end

return M
