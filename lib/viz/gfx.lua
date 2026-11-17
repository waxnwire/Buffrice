-- viz/gfx.lua -- drawing toolkit for the RICE view.
--   * a 128 x 64 pixel buffer: G.px() just records the brightest level asked for at each pixel, and
--     G.flush() draws the whole frame with at most 15 screen.fill() calls (one per brightness level).
--     That is what keeps a busy frame cheap on the norns.
--   * G.sprite(): a rice grain (a small rotated ellipse) in three tones.
--   * G.text(): a tiny 3 x 5 pixel font (A-Z, 0-9 and . - + / % :), 4 pixels per character.
--   * lane geometry: 4 lanes of 15 px below the 2-px meter strip; the lane x range is the buffer.
local B = ...
local G = {}

G.W, G.H = 128, 64
G.X0, G.X1 = 13, 126             -- lane x range: 0..1 of the buffer maps to X0..X1
G.LANE_TOP, G.LANE_H = 3, 15

function G.lane_y0(r) return G.LANE_TOP + (r - 1) * G.LANE_H end
-- the row (y) a voice's grains travel along: voice 1 (A) on the upper row, voice 2 (B) on the lower row
function G.row_y(r, vi) return G.lane_y0(r) + ((vi == 1) and 4 or 8) end
function G.pos_x(frac) return G.X0 + math.max(0, math.min(1, frac)) * (G.X1 - G.X0) end

-- ---- pixel buffer ------------------------------------------------------------------------------
local buf, listed, touched, n = {}, {}, {}, 0
G.stats = {px = 0, rejected = 0}

function G.begin()
  for i = 1, n do
    local idx = touched[i]
    buf[idx] = nil
    listed[idx] = nil
  end
  n = 0
  G.stats.px = 0
end

-- light pixel (x, y) at `level` (0..15, may be fractional); the brightest request wins
function G.px(x, y, level)
  if x ~= x or y ~= y or level ~= level then G.stats.rejected = G.stats.rejected + 1; return end   -- NaN guard
  x, y = math.floor(x + 0.5), math.floor(y + 0.5)
  if x < 0 or x >= G.W or y < 0 or y >= G.H or level < 0.5 then return end
  local idx = y * G.W + x + 1
  local cur = buf[idx]
  if not cur or level > cur then
    buf[idx] = math.min(15, level)
    if not listed[idx] then
      listed[idx] = true
      n = n + 1
      touched[n] = idx
    end
  end
  G.stats.px = G.stats.px + 1
end

-- brightness currently recorded at a pixel (nil if none); used by the tests
function G.level_at(x, y)
  return buf[y * G.W + x + 1]
end

-- blank a rectangle (used by the toast so its box is solid)
function G.mask(x0, y0, x1, y1)
  for y = math.max(0, y0), math.min(G.H - 1, y1) do
    for x = math.max(0, x0), math.min(G.W - 1, x1) do
      buf[y * G.W + x + 1] = nil
    end
  end
end

local by_level = {}
for l = 1, 15 do by_level[l] = {n = 0} end

-- draw everything that was recorded this frame
function G.flush()
  for l = 1, 15 do by_level[l].n = 0 end
  for i = 1, n do
    local idx = touched[i]
    local l = buf[idx]
    if l then
      l = math.floor(l + 0.5)
      if l >= 1 then
        local b = by_level[l]
        b.n = b.n + 1
        b[b.n] = idx
      end
    end
  end
  for l = 1, 15 do
    local b = by_level[l]
    if b.n > 0 then
      screen.level(l)
      for i = 1, b.n do
        local idx = b[i] - 1
        screen.pixel(idx % G.W, idx // G.W)
      end
      screen.fill()
    end
  end
end

-- ---- tiny 3 x 5 font -------------------------------------------------------------------------------
local FONT = {
  A = "010101111101101", B = "110101110101110", C = "011100100100011", D = "110101101101110",
  E = "111100110100111", F = "111100110100100", G = "011100101101011", H = "101101111101101",
  I = "111010010010111", J = "001001001101010", K = "101101110101101", L = "100100100100111",
  M = "101111111101101", N = "110101101101101", O = "010101101101010", P = "110101110100100",
  Q = "010101101110011", R = "110101110101101", S = "011100010001110", T = "111010010010010",
  U = "101101101101111", V = "101101101101010", W = "101101111111101", X = "101101010101101",
  Y = "101101010010010", Z = "111001010100111",
  ["0"] = "111101101101111", ["1"] = "010110010010111", ["2"] = "111001111100111", ["3"] = "111001111001111",
  ["4"] = "101101111001001", ["5"] = "111100111001111", ["6"] = "111100111101111", ["7"] = "111001010010010",
  ["8"] = "111101111101111", ["9"] = "111101111001111",
  ["."] = "000000000000010", ["-"] = "000000111000000", ["+"] = "000010111010000",
  ["/"] = "001001010100100", ["%"] = "101001010100101", [":"] = "000010000010000",
}
G.CHAR_W = 4

-- width in pixels of a string
function G.text_width(str) return #str * G.CHAR_W - 1 end

function G.text(x, y, str, level)
  str = string.upper(str)
  for i = 1, #str do
    local g = FONT[str:sub(i, i)]
    if g then
      for k = 0, 14 do
        if g:sub(k + 1, k + 1) == "1" then G.px(x + k % 3, y + k // 3, level) end
      end
    end
    x = x + G.CHAR_W
  end
end

-- ---- rice grain sprite -------------------------------------------------------------------------------
-- cx, cy centre; a = long semi-axis in px (the size, set by the pitch); angle in radians;
-- level = peak brightness. Three tones: bright core, body, dim rim.
-- ghost = dithered (a skipped grain). tail_dir/tail_len draw a short comet tail behind the motion.
function G.sprite(cx, cy, a, angle, level, ghost, tail_dir, tail_len)
  local b = math.max(0.5, a * 0.5)
  local ca, sa = math.cos(angle), math.sin(angle)
  local r = math.ceil(a) + 1
  for dy = -r, r do
    for dx = -r, r do
      local xr = dx * ca + dy * sa
      local yr = -dx * sa + dy * ca
      local d = math.sqrt((xr / a) ^ 2 + (yr / b) ^ 2)
      local cov = 0
      if d < 0.6 then cov = 1 elseif d < 1.0 then cov = 0.62 elseif d < 1.3 then cov = 0.28 end
      if cov > 0 and not (ghost and (dx + dy) % 2 ~= 0) then
        G.px(cx + dx, cy + dy, level * cov)
      end
    end
  end
  if tail_len and tail_len > 0 then
    for k = 1, tail_len do G.px(cx - tail_dir * (a + k), cy, level * 0.35 / k) end
  end
end

return G
