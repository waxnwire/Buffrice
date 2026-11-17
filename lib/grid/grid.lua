-- grid/grid.lua -- grid framework for a 16 x 8 (128) grid.
--   x = 1..16 across, y = 1..8 down (y = 1 is the TOP row).
--   Column 16, rows 1-4 = page buttons (bright = current page).
--   Columns 1-15 belong to the current page:
--     1 RATIO     grid/ratio.lua      the ratio bar graph (octaves / fifths / pitch weights) + fine warble
--     2 ENV       grid/env.lua        draw the envelope as 14 columns, A / B curve, morph
--     3 SNAP      grid/snap.lua       snapshots: tap to recall / store, glide time, quantize
--     4 PERFORM   grid/perform.lua    hold-to-glitch pads, freeze, mute, per rice or ALL
-- Every page module has   draw()   key(x, y, z)   [leave()]   and draws with G.led(x, y, level 0..15).
-- Redraws are throttled: params / pads set the dirty flag and the ~20 fps tick in buffrice.lua repaints.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G = {page = 1, rice = 1}               -- G.rice = the rice the RATIO and ENV pages are editing
G.pages = {}

function G.init()
  G.pages = {B.load("grid/ratio"), B.load("grid/env"), B.load("grid/snap"), B.load("grid/perform")}
  G.g = grid.connect()
  G.g.key = function(x, y, z) G.key(x, y, z) end
end

function G.connected()
  return G.g ~= nil and G.g.device ~= nil
end

-- set one LED (ignores anything off the 16 x 8 grid; levels are clamped to 0..15)
function G.led(x, y, level)
  if x < 1 or x > 16 or y < 1 or y > 8 then return end
  G.g:led(x, y, math.max(0, math.min(15, math.floor(level + 0.5))))
end

-- the four rice-select pads (rows 1-4) used by the RATIO and ENV pages
function G.draw_rice_pads(col)
  for r = 1, C.NUM_RICE do G.led(col, r, (r == G.rice) and 15 or 4) end
end

-- returns true if the press was on a rice pad (and selects that rice)
function G.rice_key(col, x, y)
  if x == col and y >= 1 and y <= C.NUM_RICE then
    G.rice = y
    return true
  end
  return false
end

function G.key(x, y, z)
  if x == 16 and y <= #G.pages then
    if z == 1 and y ~= G.page then
      local old = G.pages[G.page]
      if old.leave then old.leave() end          -- e.g. release held PERFORM pads
      G.page = y
    end
  else
    K.quietly(G.pages[G.page].key, x, y, z)
  end
  K.dirty()
end

function G.redraw()
  if not G.connected() then return end
  G.g:all(0)
  G.pages[G.page].draw()
  for i = 1, #G.pages do G.led(16, i, (i == G.page) and 15 or 5) end
  G.g:refresh()
end

function G.tick()
  if S.dirty_grid then
    S.dirty_grid = false
    G.redraw()
  end
end

-- called when the script unloads
function G.cleanup()
  for _, p in ipairs(G.pages) do
    if p.leave then p.leave() end
  end
end

return G
