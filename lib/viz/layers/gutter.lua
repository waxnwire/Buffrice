-- layer GUTTER (mock-up #1): the small label at the left of each lane.
--   top line:    rice number + input  (1LR = stereo, 2L = left only, 3R = right only)
--   second line: flags  M = muted   S = soloed   F = frozen
-- Comment this layer out in pages/rice.lua to get the lanes edge to edge (the lanes keep their place).
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local L = {}

function L.draw(ctx)
  for r = 1, C.NUM_RICE do
    local y0 = G.lane_y0(r)
    G.text(0, y0 + 1, r .. C.IN_LABELS[M.lanes[r].in_sel], 9)
    local flags = ""
    if params:get(K.pid(r, "mute")) == 2 then flags = flags .. "M" end
    if params:get(K.pid(r, "solo")) == 2 then flags = flags .. "S" end
    if M.lanes[r].frozen then flags = flags .. "F" end
    if flags ~= "" then G.text(0, y0 + 8, flags, 12) end
  end
end

return L
