-- layer DUST (mock-up #8): faint specks drifting in from the left while a voice is RECORDING.
-- A voice records while it is silent (the other voice plays). A frozen rice records nothing: no dust.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local L = {}

function L.draw(ctx)
  local t = M.time
  for r = 1, C.NUM_RICE do
    local l = M.lanes[r]
    if not l.frozen then
      for vi = 1, 2 do
        if not l.v[vi].playing then
          local row = G.row_y(r, vi)
          for k = 0, 4 do
            local dx = (t * 26 + k * 21.7 + vi * 9) % (G.X1 - G.X0 - 6)
            G.px(G.X0 + dx, row + ((k * 7 + vi * 3) % 3) - 1, ((math.floor(t * 12) + k) % 3 ~= 0) and 3 or 2)
          end
        end
      end
    end
  end
end

return L
