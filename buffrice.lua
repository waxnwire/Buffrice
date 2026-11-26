-- buffrice  v0.9.1
-- after Uli Reuter's "Buff rice" (SonicBirth, ~2006)
--
-- 4 rices, each a pair of alternating capture/loop buffers on the live input.
--
-- ============================ WHERE THINGS LIVE ============================
--   buffrice.lua            this file: loader and the norns callbacks (init / enc / key / redraw)
--   lib/Engine_BuffRice.sc  the SuperCollider engine (all the audio)
--   lib/config.lua          constants and static tables: PARAMS rows, presets, ratio sets, ...
--   lib/curve.lua           envelope curve maths (same as the engine)
--   lib/core.lua            shared state (B.s) + helpers that send values to the engine
--   lib/params_setup.lua    creates every param and wires it to the engine; saves envelopes with PSETs
--   lib/snapshots.lua       snapshot store / recall / glide / quantize
--   lib/widgets.lua         small screen drawing helpers
--   lib/nav.lua             E1 page walk, progress bar, header
--   lib/pages/*.lua         one file per norns screen page: master, sends, params, envelope, speed, mod, rice
--   lib/viz/                the RICE page's picture: model.lua (settings-driven grain model), gfx.lua
--                           (pixel toolkit) and layers/*.lua (ONE FILE PER ELEMENT: field, dust, frost, grains,
--                           sparks, gutter, meter, toast). Comment a layer out in pages/rice.lua to remove it.
--   lib/grid/*.lua          the 16x8 grid: grid.lua (framework) + ratio, env, snap, perform pages
--
-- =========================== NORNS CONTROLS ===========================
-- E1 (everywhere)  walk through ALL pages, in order: MASTER, SENDS, RICE (the performance view), then
--                  rice 1: PARAMS > ENVELOPE > SPEED > MOD, then rice 2: PARAMS > ...
--                  The bar along the top of the screen shows where you are (one segment per page).
--                  (Move the SENDS / RICE pages, or make one the home page, with C.SENDS_POS / C.VIEW_POS in lib/config.lua.)
-- K1 (hold)        FINE: smaller steps for E2/E3 on any page.
--
-- SENDS     what goes to the norns fx mod's Send A and Send B: a matrix of DRY (the raw input) and
--           rices 1-4 (each after its level / mute / pan) x A and B.   E2 pick a cell   E3 level
--           K2 cell off/on   K3 clear that source's row.  (Needs the fx mod; without it the sends go nowhere.)
-- RICE      the performance view: grains of rice show pitch (size), envelope (brightness), warble,
--           clicks, skips, freeze ...  Not editable (it is feedback for grid / MIDI use).
-- MASTER    E2 pick a fader (rices 1-4, master)    E3 change its level
--           K2 cycle that rice's INPUT: LR (stereo) > L > R  (K1+K2 = backwards)
--           K3 mute that rice    K1 + K3 solo that rice
-- PARAMS    E2 pick a row      E3 change value
--           top rows = that buffer's own master strip (input, level, in gain, pan, mute, solo, freeze)
--           K2 previous factory preset      K3 next factory preset
-- ENVELOPE  E2 pick a point (curve A's points first, then B's)    E3 move it UP / DOWN
--           hold K2 + E3 move it LEFT / RIGHT     K3 add a point     K1 + K3 delete a point
--           K1 + K2 reset the selected curve
-- SPEED     E2 pick a ratio bar (last slot = "fine")    E3 change its weight
--           K2 previous ratio set      K3 next ratio set
-- MOD       E2 pick a row      E3 change value     K2 edit modulator 1      K3 edit modulator 2
--
-- ============================ GRID (16 x 8) ============================
-- Column 16, rows 1-4 = page buttons: 1 RATIO, 2 ENV, 3 SNAP, 4 PERFORM.
-- RATIO    columns 1..N: the ratio bar graph (tap = set height, tap the top again = clear)
--          column 14: rows 1-4 pick the rice, rows 6/7 = previous/next ratio set
--          column 15: fine warble slider
-- ENV      columns 1..14: draw the envelope (tap = set that point's height)
--          column 15: rows 1-4 pick the rice, row 5/6 = curve A/B, row 7/8 = morph down/up
-- SNAP     rows 1-4 = per-rice sound snapshots, row 6 = full scenes
--          tap empty = store, tap filled = recall; hold STORE (1,8) + tap = overwrite;
--          hold CLEAR (2,8) + tap = delete; row 7 = glide time (cols 1-8) and quantize (cols 10-12)
-- PERFORM  columns 1-4 = rices, column 6 = ALL; rows: 1 freeze, 2 cut, 3 scatter, 4 skip,
--          5 reverse, 6 double, 7 half, 8 mute (hold pads release on lift); column 8 = intensity
--
-- Every control is also in the PARAMETERS menu (MIDI-mappable, saved in PSETs).
-- Drawn envelopes are saved with PSETs; snapshots are saved to disk automatically.
-- ======================================================================

engine.name = "BuffRice"

-- ---- module loader: every file in lib/ is  `local B = ...` ... `return module` ----
local function script_dir()
  local p = norns and norns.state and norns.state.path
  if p and p ~= "" then return (p:sub(-1) == "/") and p or (p .. "/") end
  return debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
end

local B = {root = script_dir(), _mods = {}}

function B.load(name)
  if not B._mods[name] then
    local chunk, err = loadfile(B.root .. "lib/" .. name .. ".lua")
    assert(chunk, err)
    B._mods[name] = chunk(B)
  end
  return B._mods[name]
end

B.cfg = B.load("config")
B.curve = B.load("curve")
B.core = B.load("core")
B.widgets = B.load("widgets")
B.setup = B.load("params_setup")
B.snapshots = B.load("snapshots")
B.nav = B.load("nav")
B.grid = B.load("grid/grid")
BUFFRICE = B                                   -- handy from the maiden REPL: BUFFRICE.s is the state

local S = B.s
local sync_clock, ui_clock

-- redraw the norns screen and the grid when something asked for it (~30 fps at most; the RICE view redraws every tick)
function B.tick()
  S.frame = S.frame + 1
  local page = B.nav.current()
  if page.update then page.update(1 / 30) end                  -- e.g. the RICE view steps its model
  if S.dirty_screen or page.animated then redraw() end
  B.grid.tick()
end

function init()
  -- make E1 step exactly one position per click
  pcall(function()
    norns.enc.accel(1, false)
    norns.enc.sens(1, 4)
  end)

  B.setup.create()
  B.setup.install_persist()
  B.snapshots.load()
  B.nav.init()
  B.setup.finish()                             -- params:bang + send the envelopes
  B.grid.init()

  sync_clock = clock.run(B.core.sync_loop)
  ui_clock = clock.run(function()
    while true do
      clock.sleep(1 / 30)
      B.tick()
    end
  end)
  redraw()
end

function enc(n, d) B.nav.enc(n, d) end
function key(n, z) B.nav.key(n, z) end
function redraw() B.nav.redraw() end

function cleanup()
  if sync_clock then clock.cancel(sync_clock) end
  if ui_clock then clock.cancel(ui_clock) end
  B.snapshots.cancel_all()
  B.grid.cleanup()
  local page = B.nav.current()
  if page.leave then page.leave() end                          -- e.g. stop the RICE view's meter polls
end
