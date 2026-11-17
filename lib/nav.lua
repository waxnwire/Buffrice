-- nav.lua -- navigation and the norns screen frame.
-- E1 walks one position at a time through ALL pages in order:
--   MASTER, SENDS (fx mod send matrix; slot C.SENDS_POS), RICE (performance view; slot C.VIEW_POS), then
--   rice 1: PARAMS > ENVELOPE > SPEED > MOD, rice 2: PARAMS > ..., up to rice 4.
-- Everything else is handed to the current page module (pages/*.lua), which has
--   enc(n, d)  key(n)  draw()  [title()]  and optionally
--   enter() / leave()   called when E1 moves onto / off the page
--   update(dt)          called every ui tick (~30 fps) while it is the current page
--   animated = true     redraw every tick (not just when something changed)
--   full_header = true  the page draws its own header (no "rice N" + title)
--   hide_progress = true  the page does not want the progress bar along the top
-- This file also draws the progress bar along the top and the "rice N <input>" header.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local N = {}

local PAGES                    -- [0] MASTER, [1..4] PARAMS / ENVELOPE / SPEED / MOD, [5] RICE view, [6] SENDS
local NAV = {}                 -- NAV[pos] = {page = <0..6>, rice = <1..4>}: the order E1 walks through
N.VIEW = 5                     -- page number of the RICE view
N.SENDS = 6                    -- page number of the SENDS page

local function build_nav()
  NAV = {{page = 0, rice = 1}}
  for r = 1, C.NUM_RICE do
    for p = 1, C.NPAGES do NAV[#NAV + 1] = {page = p, rice = r} end
  end
  -- the extra pages: SENDS first, then RICE (so each ends up at the position asked for in config.lua)
  table.insert(NAV, math.max(1, math.min(C.SENDS_POS, #NAV + 1)), {page = N.SENDS, rice = 1})
  table.insert(NAV, math.max(1, math.min(C.VIEW_POS, #NAV + 1)), {page = N.VIEW, rice = 1})
end

function N.init()
  PAGES = {
    [0] = B.load("pages/master"),
    [1] = B.load("pages/params"),
    [2] = B.load("pages/envelope"),
    [3] = B.load("pages/speed"),
    [4] = B.load("pages/mod"),
    [5] = B.load("pages/rice"),
    [6] = B.load("pages/sends"),
  }
  build_nav()
  N.set_pos(S.pos)
end

function N.total() return #NAV end
function N.current() return PAGES[S.page] end

function N.set_pos(p)
  local old = PAGES and PAGES[S.page]
  S.pos = util.clamp(p, 1, #NAV)
  local e = NAV[S.pos]
  local changed = (e.page ~= S.page)
  S.page, S.rice = e.page, e.rice
  if changed then
    if old and old.leave then old.leave() end
    if PAGES[S.page].enter then PAGES[S.page].enter() end
  end
end

function N.enc(n, d)
  if n == 1 then
    N.set_pos(S.pos + d)
  else
    K.quietly(PAGES[S.page].enc, n, d)           -- our own UI changes: no MIDI-style toast
  end
  N.redraw()
end

function N.key(n, z)
  if n == 1 then
    S.alt = (z == 1)                             -- K1 held = fine / alt
  elseif n == 2 then
    S.k2 = (z == 1)                              -- K2 held is also read by the ENVELOPE page
    if z == 1 then K.quietly(PAGES[S.page].key, 2) end
  elseif n == 3 and z == 1 then
    K.quietly(PAGES[S.page].key, 3)
  end
  N.redraw()
end

-- the bar along the top: one segment per position; bright = where you are,
-- medium = the other per-rice pages of the same rice
local function draw_progress()
  local pitch = math.min(7, math.floor(124 / #NAV))            -- 19 pages fit at 6 px each
  for i = 1, #NAV do
    local e = NAV[i]
    local per_rice = (e.page >= 1 and e.page <= C.NPAGES)
    local lvl = 2
    if i == S.pos then lvl = 15
    elseif per_rice and PAGES[S.page] and S.page >= 1 and S.page <= C.NPAGES and e.rice == S.rice then lvl = 6 end
    screen.level(lvl)
    screen.rect(2 + (i - 1) * pitch, 0, pitch - 2, 2)
    screen.fill()
  end
end

function N.redraw()
  S.dirty_screen = false
  screen.clear()
  screen.aa(0)
  screen.font_face(1)
  screen.font_size(8)

  local page = PAGES[S.page]
  if not page.hide_progress then draw_progress() end

  if not page.full_header then
    local r = S.rice
    screen.level(15)
    screen.move(0, 10)
    screen.text("rice " .. r .. " " .. C.IN_LABELS[params:get(K.pid(r, "in_sel"))] .. (K.eff_mute(r) and "*" or ""))
    screen.move(127, 10)
    screen.text_right(page.title())
  end
  page.draw()

  screen.update()
end

return N
