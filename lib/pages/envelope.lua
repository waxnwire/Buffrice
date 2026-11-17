-- pages/envelope.lua -- the ENVELOPE page: two drawn curves per rice (A and B) and the morph between them.
--   E2 pick a point (curve A's points first, then curve B's)
--   E3 move the point UP / DOWN              hold K2 + E3 move it LEFT / RIGHT
--   K3 add a point after the selected one    K1 + K3 delete the selected point
--   K1 + K2 reset the selected curve to its default shape
-- Bright curve = the one being edited, dim = the other, dotted = the morphed result you hear.
-- (The grid's ENV page edits the same curves; see grid/env.lua.)
local B = ...
local C, S, K, W, curve = B.cfg, B.s, B.core, B.widgets, B.curve
local P = {}

function P.title() return "ENVELOPE" end

-- ---- selection helpers ---------------------------------------------------------------------------
-- the selection runs through A's points first, then B's.
-- returns: the selected curve (list of points), index inside it, "A"/"B", curve number 1/2
local function locate(r)
  local e = S.env[r]
  local na = #e.A
  local s = util.clamp(S.env_sel[r], 1, na + #e.B)
  if s <= na then return e.A, s, "A", 1 end
  return e.B, s - na, "B", 2
end

local function total(r) return #S.env[r].A + #S.env[r].B end

-- keep the selection inside the curve it was in
local function clamp_sel(r, c)
  local lo = (c == 1) and 1 or (#S.env[r].A + 1)
  local hi = (c == 1) and #S.env[r].A or total(r)
  S.env_sel[r] = util.clamp(S.env_sel[r], lo, hi)
end

local function add_point(r)
  local pts, i, _, c = locate(r)
  if #pts >= C.MAX_PTS then return end
  local nx
  if i < #pts then
    nx = {(pts[i][1] + pts[i + 1][1]) / 2, (pts[i][2] + pts[i + 1][2]) / 2}
  else
    nx = {(pts[i - 1][1] + pts[i][1]) / 2, (pts[i - 1][2] + pts[i][2]) / 2}
    i = i - 1
  end
  table.insert(pts, i + 1, nx)
  S.env_sel[r] = ((c == 1) and 0 or #S.env[r].A) + i + 1
  K.send_env(r, c)
end

local function delete_point(r)
  local pts, i, _, c = locate(r)
  if #pts <= C.MIN_PTS then return end
  table.remove(pts, i)
  clamp_sel(r, c)
  K.send_env(r, c)
end

local function reset_curve(r)
  local _, _, name, c = locate(r)
  S.env[r][name] = K.copy_curve(C.DEFAULT_ENV[name])
  clamp_sel(r, c)
  K.send_env(r, c)
end

-- ---- input ----------------------------------------------------------------------------------------
function P.enc(n, d)
  local r = S.rice
  local pts, i, _, c = locate(r)
  if n == 2 then
    S.env_sel[r] = util.clamp(S.env_sel[r] + d, 1, total(r))
  elseif n == 3 then
    local pt = pts[i]
    if S.k2 then
      -- K2 held: move sideways, never past the neighbouring points
      local lo = (i > 1) and (pts[i - 1][1] + 0.005) or 0
      local hi = (i < #pts) and (pts[i + 1][1] - 0.005) or 1
      pt[1] = util.clamp(pt[1] + d * (S.alt and 0.002 or 0.01), lo, hi)
    else
      pt[2] = util.clamp(pt[2] + d * (S.alt and 0.005 or 0.02), 0, 1)
    end
    K.send_env(r, c)
  end
end

function P.key(n)
  if n == 2 then
    if S.alt then reset_curve(S.rice) end     -- plain K2 is the "x" modifier for E3 (see S.k2)
  elseif n == 3 then
    if S.alt then delete_point(S.rice) else add_point(S.rice) end
  end
end

-- ---- drawing ----------------------------------------------------------------------------------------
local GX0, GX1 = 4, 123          -- x of curve position 0 and 1
local GY0, GY1 = 44, 14          -- y of value 0 and 1
local NCOL = GX1 - GX0 + 1

local function gx(u) return math.floor(GX0 + u * (GX1 - GX0) + 0.5) end
local function gy(v) return math.floor(GY0 - v * (GY0 - GY1) + 0.5) end

local function draw_curve(tbl, level)
  screen.level(level)
  for i = 1, NCOL do
    if i == 1 then
      screen.move(GX0, gy(tbl[i]))
    else
      screen.line(GX0 + i - 1, gy(tbl[i]))
    end
  end
  screen.stroke()
end

function P.draw()
  local r = S.rice
  local e = S.env[r]
  local pts, sel_i, name, c = locate(r)
  local ta = curve.table(e.A, NCOL)
  local tb = curve.table(e.B, NCOL)
  local morph = params:get(K.pid(r, "morph"))

  screen.line_width(1)
  -- baseline
  screen.level(2)
  screen.move(GX0, GY0 + 1)
  screen.line(GX1, GY0 + 1)
  screen.stroke()

  -- the curve that is not being edited, dim
  draw_curve((c == 1) and tb or ta, 3)

  -- dotted = the morphed result that is actually used
  if morph > 0 and morph < 1 then
    screen.level(8)
    for i = 1, NCOL, 3 do
      local v = ta[i] * (1 - morph) + tb[i] * morph
      screen.pixel(GX0 + i - 1, gy(v))
    end
    screen.fill()
  end

  -- the curve being edited, bright, with its points
  draw_curve((c == 1) and ta or tb, 15)
  for i, p in ipairs(pts) do
    local x, y = gx(p[1]), gy(p[2])
    if i == sel_i then
      screen.level(2)
      screen.move(x, y + 3)
      screen.line(x, GY0)
      screen.stroke()
      screen.level(15)
      screen.rect(x - 2, y - 2, 5, 5)
      screen.fill()
    else
      screen.level(10)
      screen.rect(x - 1, y - 1, 3, 3)
      screen.stroke()
    end
  end

  -- points of the other curve: single dots
  local other = (c == 1) and e.B or e.A
  screen.level(5)
  for _, p in ipairs(other) do
    screen.pixel(gx(p[1]), gy(p[2]))
  end
  screen.fill()

  -- readout
  local p = pts[sel_i]
  screen.level(15)
  screen.move(0, 54)
  screen.text(string.format("%s%d x%.2f y%.2f", name, sel_i, p[1], p[2]))
  screen.level(8)
  screen.move(127, 54)
  screen.text_right(string.format("morph %.2f", morph))

  if S.k2 then
    W.hint("K2 held: E3 moves x")
  else
    W.hint("K2+E3:x K3:add K1+K3:del")
  end
end

return P
