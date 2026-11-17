-- grid/snap.lua -- SNAP page: snapshots for quick recall (see snapshots.lua for what they hold).
--   Rows 1-4   one row per rice: that rice's sound snapshots, slots in columns 1..14.
--   Row 6      full scenes (all four rices + their mixer strips + master level), columns 1..14.
--   Row 7      glide time (columns 1..8: 0, .25, .5, 1, 2, 4, 8, 16 s) and
--              recall quantize (columns 10, 11, 12: immediate / next beat / next bar).
--   Row 8      (1,8) STORE and (2,8) CLEAR modifiers.
--   Tap an EMPTY slot = store.   Tap a FILLED slot = recall.
--   Hold STORE + tap a slot = overwrite it.   Hold CLEAR + tap a slot = delete it.
--   LEDs: empty = very dim, filled = medium, last stored / recalled = bright.
local B = ...
local C, S, K, G, snap = B.cfg, B.s, B.core, B.grid, B.snapshots
local P = {store_held = false, clear_held = false}

local SLOTS = C.SNAP_SLOTS

function P.draw()
  for r = 1, C.NUM_RICE do
    for x = 1, SLOTS do
      local lvl = snap.filled_rice(r, x) and 6 or 1
      if snap.last.rice[r] == x then lvl = 15 end
      G.led(x, r, lvl)
    end
  end
  for x = 1, SLOTS do
    local lvl = snap.filled_scene(x) and 6 or 1
    if snap.last.scene == x then lvl = 15 end
    G.led(x, 6, lvl)
  end
  for i = 1, #C.GLIDE_TIMES do G.led(i, 7, (snap.glide_i == i) and 15 or 4) end
  for i = 1, #C.QUANT_BEATS do G.led(9 + i, 7, (snap.quant_i == i) and 15 or 4) end
  G.led(1, 8, P.store_held and 15 or 4)
  G.led(2, 8, P.clear_held and 15 or 4)
end

function P.key(x, y, z)
  if y == 8 and x == 1 then P.store_held = (z == 1); return end
  if y == 8 and x == 2 then P.clear_held = (z == 1); return end
  if z ~= 1 then return end

  if y >= 1 and y <= C.NUM_RICE and x <= SLOTS then
    if P.clear_held then snap.clear_rice(y, x)
    elseif P.store_held or not snap.filled_rice(y, x) then snap.store_rice(y, x)
    else snap.recall_rice(y, x) end
  elseif y == 6 and x <= SLOTS then
    if P.clear_held then snap.clear_scene(x)
    elseif P.store_held or not snap.filled_scene(x) then snap.store_scene(x)
    else snap.recall_scene(x) end
  elseif y == 7 and x <= #C.GLIDE_TIMES then
    snap.glide_i = x
    snap.save()
  elseif y == 7 and x >= 10 and x <= 9 + #C.QUANT_BEATS then
    snap.quant_i = x - 9
    snap.save()
  end
end

function P.leave()
  P.store_held = false
  P.clear_held = false
end

return P
