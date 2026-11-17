-- layer SPARKS (mock-up #6): a click made visible.
-- When loop fade is near 0 the window repeats with a hard cut (a click); the model emits a spark at the
-- cut, drawn as a bright cross that expands and fades over three frames. Many sparks = crackle / glitch.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local L = {}

function L.draw(ctx)
  for r = 1, C.NUM_RICE do
    local l = M.lanes[r]
    local k = math.min(1, l.level * l.dim * 1.3)                  -- a silent / muted rice makes no sparks
    if k > 0.05 then
      for _, sp in ipairs(l.sparks) do
        local x, y = G.pos_x(sp.frac), G.row_y(r, sp.vi)
        if sp.age == 0 then
          G.px(x, y, 15 * k); G.px(x - 1, y, 15 * k); G.px(x + 1, y, 15 * k); G.px(x, y - 1, 15 * k); G.px(x, y + 1, 15 * k)
        elseif sp.age == 1 then
          G.px(x - 2, y, 9 * k); G.px(x + 2, y, 9 * k); G.px(x, y - 2, 9 * k); G.px(x, y + 2, 9 * k)
        else
          G.px(x - 3, y - 1, 4 * k); G.px(x + 3, y + 1, 4 * k); G.px(x - 1, y + 3, 4 * k)
        end
      end
    end
  end
end

return L
