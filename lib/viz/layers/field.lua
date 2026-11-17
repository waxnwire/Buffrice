-- layer FIELD (mock-up #10): the buffer drawn as a faint rice field.
--   * seeds scattered along each lane; the stretch inside the window (win start .. win end) is brighter
--   * seeds light up under a playing grain
--   * two tick marks at the window ends; a small extra tick on the "end" side shows the direction
--     (the window is reversed when win end < win start)
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local L = {}

-- fixed seed positions per lane (a tiny deterministic generator, so the field does not shimmer)
local seeds = {}
for r = 1, C.NUM_RICE do
  local rng, x, list = r * 7919, G.X0 + 1, {}
  local function nxt() rng = (rng * 1103515245 + 12345) % 2147483648; return rng // 65536 end
  while x < G.X1 do
    list[#list + 1] = {x, 2 + nxt() % 10}
    x = x + 2 + nxt() % 3
  end
  seeds[r] = list
end

function L.draw(ctx)
  for r = 1, C.NUM_RICE do
    local l = M.lanes[r]
    local y0 = G.lane_y0(r)
    local xa, xb = G.pos_x(l.ws), G.pos_x(l.we)
    local lo, hi = math.min(xa, xb), math.max(xa, xb)
    local lit = {}
    for vi = 1, 2 do
      local v = l.v[vi]
      if v.playing and not v.skipped then lit[#lit + 1] = G.pos_x(v.pos) end
    end
    for _, sd in ipairs(seeds[r]) do
      local sx = sd[1]
      local lvl = (sx >= lo and sx <= hi) and 2 or 1
      for _, gx in ipairs(lit) do
        if math.abs(sx - gx) < 4 then lvl = math.max(lvl, 5 - math.abs(sx - gx)) end
      end
      G.px(sx, y0 + sd[2], lvl)
    end
    local by = y0 + 13
    for _, x in ipairs({xa, xb}) do
      G.px(x, by, 6)
      G.px(x, by - 1, 6)
    end
    G.px(xb + ((xb < xa) and 2 or -2), by - 1, 6)
  end
end

return L
