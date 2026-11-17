-- grid/ratio.lua -- RATIO page: the SPEED bar graph on the grid.
--   Columns 1..N (N = ratio slots, up to 13): one bar per ratio; bar height 0..8 = weight (the chance
--     of that ratio per grain). Tap a cell to set the height; tap the top of a bar again to clear it.
--     (A slot with zero weight is never chosen.) The reverse slot ("R") is drawn dimmer.
--   Column 14: rows 1-4 pick the rice; row 6 / row 7 = previous / next ratio set.
--   Column 15: the fine-warble slider (how much modulator 1 warbles the speed, 0..200 cents).
local B = ...
local C, S, K, G = B.cfg, B.s, B.core, B.grid
local P = {}

local function fine_steps(r)
  return math.floor(util.clamp(params:get(K.pid(r, "m1_a1")), 0, 1) * 7 + 0.5)    -- 0..7
end

function P.draw()
  local r = G.rice
  local set = K.cur_set(r)
  for x = 1, #set.r do
    local h = math.floor(params:get(K.wid(r, x)) * 8 + 0.5)                        -- 0..8
    local rev = set.r[x] < 0
    if h == 0 then
      G.led(x, 8, 1)                                                               -- empty slot marker
    else
      for lvl = 1, h do
        local top = (lvl == h)
        G.led(x, 9 - lvl, top and (rev and 10 or 15) or (rev and 4 or 7))
      end
    end
  end

  G.draw_rice_pads(14)
  G.led(14, 6, 4)                                                                  -- previous ratio set
  G.led(14, 7, 4)                                                                  -- next ratio set

  local k = fine_steps(r)
  if k == 0 then
    G.led(15, 8, 2)
  else
    for i = 0, k do G.led(15, 8 - i, (i == k) and 15 or 8) end
  end
end

function P.key(x, y, z)
  if z ~= 1 then return end
  local r = G.rice
  local n = #K.cur_set(r).r
  if x <= n then
    local lvl = 9 - y                                                              -- 1..8 from the bottom
    local cur = math.floor(params:get(K.wid(r, x)) * 8 + 0.5)
    params:set(K.wid(r, x), (cur == lvl) and 0 or lvl / 8)
  elseif G.rice_key(14, x, y) then
    return
  elseif x == 14 and y == 6 then
    K.step_set(r, -1)
  elseif x == 14 and y == 7 then
    K.step_set(r, 1)
  elseif x == 15 then
    local k = 8 - y                                                                -- 0..7
    params:set(K.pid(r, "m1_a1"), (k == fine_steps(r)) and 0 or k / 7)
  end
end

return P
