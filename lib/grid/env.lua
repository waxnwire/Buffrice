-- grid/env.lua -- ENV page: draw the envelope on the grid.
--   Columns 1..14 are 14 evenly spaced points of the curve, rows are height (top = 1.0, bottom = 0).
--   Tap a cell to set that point's height; the engine joins the points with the same smooth
--   monotone curve as the norns screen. The first tap on a curve that is not already 14 evenly
--   spaced points samples it onto the grid first, so you start from the shape you already have.
--   Column 15: rows 1-4 pick the rice; row 5 = curve A, row 6 = curve B;
--              row 7 / row 8 = morph down / up (steps of 1/8; the pads brighten with the morph).
local B = ...
local C, S, K, G, curve = B.cfg, B.s, B.core, B.grid, B.curve
local P = {}

local NPTS = 14
P.curve = 1                                          -- 1 = A, 2 = B

local function pts_of(r)
  return (P.curve == 1) and S.env[r].A or S.env[r].B
end

function P.draw()
  local r = G.rice
  local vals = curve.resample(pts_of(r), NPTS)
  for x = 1, NPTS do
    local top_y = 8 - math.floor(vals[x] * 7 + 0.5)  -- value 1 -> row 1, value 0 -> row 8
    for y = top_y, 8 do G.led(x, y, (y == top_y) and 15 or 3) end
  end

  G.draw_rice_pads(15)
  G.led(15, 5, (P.curve == 1) and 15 or 4)
  G.led(15, 6, (P.curve == 2) and 15 or 4)
  local m = params:get(K.pid(r, "morph"))
  G.led(15, 7, 3 + math.floor((1 - m) * 10))         -- brighter as the morph moves toward A
  G.led(15, 8, 3 + math.floor(m * 10))               -- brighter as the morph moves toward B
end

function P.key(x, y, z)
  if z ~= 1 then return end
  local r = G.rice
  if x <= NPTS then
    local pts = pts_of(r)
    if not curve.is_grid(pts, NPTS) then
      local vals = curve.resample(pts, NPTS)
      pts = {}
      for i = 1, NPTS do pts[i] = {(i - 1) / (NPTS - 1), vals[i]} end
      if P.curve == 1 then S.env[r].A = pts else S.env[r].B = pts end
    end
    pts[x][2] = (8 - y) / 7
    K.send_env(r, P.curve)
    S.env_sel[r] = util.clamp(S.env_sel[r], 1, #S.env[r].A + #S.env[r].B)
  elseif G.rice_key(15, x, y) then
    return
  elseif x == 15 and y == 5 then
    P.curve = 1
  elseif x == 15 and y == 6 then
    P.curve = 2
  elseif x == 15 and (y == 7 or y == 8) then
    local id = K.pid(r, "morph")
    params:set(id, util.clamp(params:get(id) + ((y == 8) and 0.125 or -0.125), 0, 1))
  end
end

return P
