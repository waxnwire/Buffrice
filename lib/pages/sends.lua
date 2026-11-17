-- pages/sends.lua -- the SENDS page: what goes to the fx mod's Send A and Send B.
-- (The norns "fx" mod is a separate mod that provides send effects; it must be installed and enabled.
--  Without it these sends simply go nowhere. The engine's log says what it found:
--  "buffrice: fx mod send A -> bus N".)
--
-- A small matrix: 5 sources (rows) x 2 sends (columns A and B), each a level 0..1.
--   DRY   the raw norns input (before the rices)
--   R1..R4 each rice's output, taken AFTER its level, mute and pan and BEFORE the master level
--          (so muting a rice also silences its sends)
--   E2 pick a cell (DRY A, DRY B, R1 A, R1 B, ...)     E3 change its level (K1 held = fine)
--   K2 switch the cell off / back on (it remembers its last level)     K3 clear the whole row
-- The levels are ordinary parameters (rice sends are "send A" / "send B" in each rice's group; the dry ones are
-- "dry > send A / B" in the master mixer group), so they are MIDI-mappable, saved in PSETs, and shown on each
-- rice's PARAMS page. Scenes (grid SNAP page) include them; single-rice sound snapshots do not.
local B = ...
local C, S, K, W = B.cfg, B.s, B.core, B.widgets
local P = {}

P.full_header = true

local sel = 1                         -- selected cell: 1..10 = (source - 1) * 2 + destination (1 = A, 2 = B)
local last = {}                       -- the last non-zero level of each cell (for K2)

-- param id behind a cell
local function cell_id(cell)
  local src = math.floor((cell - 1) / 2) + 1
  local ab = (cell - 1) % 2 == 0 and "a" or "b"
  if src == 1 then return "buffrice_dry_send_" .. ab end
  return K.pid(src - 1, "send_" .. ab)
end

local function cell_label(cell)
  local src = math.floor((cell - 1) / 2) + 1
  return C.SEND_SOURCES[src] .. ">" .. ((cell - 1) % 2 == 0 and "A" or "B")
end

local function set_level(cell, v)
  params:set(cell_id(cell), util.clamp(v, 0, 1))
end

function P.enc(n, d)
  if n == 2 then
    sel = util.clamp(sel + d, 1, #C.SEND_SOURCES * 2)
  elseif n == 3 then
    local id = cell_id(sel)
    set_level(sel, params:get(id) + d * (S.alt and 0.01 or 0.05))
  end
end

function P.key(n)
  if n == 2 then                                         -- off / back on
    local id = cell_id(sel)
    local v = params:get(id)
    if v > 0 then
      last[sel] = v
      set_level(sel, 0)
    else
      set_level(sel, last[sel] or 0.5)
    end
  elseif n == 3 then                                     -- clear the row (both A and B of this source)
    local first = math.floor((sel - 1) / 2) * 2 + 1
    for cell = first, first + 1 do
      local v = params:get(cell_id(cell))
      if v > 0 then last[cell] = v end
      set_level(cell, 0)
    end
  end
end

local BAR_X = {22, 78}               -- left edge of the A and B bars
local BAR_W = 46

function P.draw()
  screen.level(15)
  screen.move(0, 10)
  screen.text("SENDS")
  screen.move(127, 10)
  screen.text_right(string.format("%s %.2f", cell_label(sel), params:get(cell_id(sel))))

  -- column captions
  screen.level(6)
  screen.move(BAR_X[1] + BAR_W / 2, 17)
  screen.text_center("A")
  screen.move(BAR_X[2] + BAR_W / 2, 17)
  screen.text_center("B")

  for src = 1, #C.SEND_SOURCES do
    local base = 17 + src * 8                         -- text baseline of this row (25, 33, 41, 49, 57)
    local sel_row = (math.floor((sel - 1) / 2) + 1 == src)
    local silent = (src > 1) and K.eff_mute(src - 1)  -- a muted rice sends nothing (its bars are shown dimmed)
    screen.level(sel_row and 15 or (silent and 3 or 6))
    screen.move(0, base)
    screen.text(C.SEND_SOURCES[src])
    for ab = 1, 2 do
      local cell = (src - 1) * 2 + ab
      local v = params:get(cell_id(cell))
      local x, y = BAR_X[ab], base - 6
      local is_sel = (cell == sel)
      screen.level(is_sel and 15 or (silent and 2 or 4))                -- outline
      screen.rect(x, y, BAR_W, 6)
      screen.stroke()
      local w = math.floor(v * (BAR_W - 2) + 0.5)
      if w > 0 then
        screen.level(is_sel and 15 or (silent and 3 or 8))
        screen.rect(x + 1, y + 1, w, 4)
        screen.fill()
      end
    end
  end
  W.hint("K2 off/on  K3 clear row")
end

return P
