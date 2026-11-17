-- layer FROST (mock-up #9): dotted frost rails above and below a FROZEN rice
-- (freeze = it stopped recording and just keeps looping what it already captured).
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local L = {}

function L.draw(ctx)
  for r = 1, C.NUM_RICE do
    if M.lanes[r].frozen then
      local y0 = G.lane_y0(r)
      for x = G.X0, G.X1, 3 do
        G.px(x, y0, 5)
        G.px(x, y0 + 12, 3)
      end
    end
  end
end

return L
