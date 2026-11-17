-- pages/rice.lua -- the RICE page: a PERFORMANCE VIEW. Nothing on it is editable; it is feedback.
-- It draws the audio as little grains of rice, driven by your real settings (see viz/model.lua):
--   size = pitch, brightness = envelope, wobble = pitch warble, sparks = clicks, ghosts = skipped grains,
--   dust = recording, frost = frozen, a toast for the last grid / MIDI action, ...
-- Where it sits in the E1 walk is C.VIEW_POS in config.lua. Keys and encoders do nothing here (E1 leaves).
--
-- ============================ EDIT HERE ============================
-- 1) LAYERS: the elements of the picture, drawn top to bottom. Each is one file in lib/viz/layers/.
--    To switch an element off, COMMENT OUT its line (put -- in front). The numbers are the callouts in the
--    mock-up image, so "1" is the gutter and "12" is the toast.
local LAYERS = {
  "field",    -- 10  the buffer as a rice field; brighter stretch = the window; end ticks show direction
  "dust",     --  8  specks drifting in while a voice is recording (none when frozen)
  "frost",    --  9  frost rails on a frozen rice
  "grains",   --  2 3 4 5 7  the grains: size, brightness, wobble, ghosts (switches below)
  "sparks",   --  6  a spark at every click (loop fade near 0)
  "gutter",   --  1  rice number, input (LR / L / R) and flags (M S F) at the left of each lane
  "meter",    -- 11  output level bars along the top edge (real level from the system meters)
  "toast",    -- 12  the last grid / MIDI action, bottom right
}

-- 2) OPTIONS: switches for the effects inside the "grains" layer. true = on, false = off.
local OPTIONS = {
  size_by_pitch = true,           -- 2 3  big grain = slow playback (low pitch), small = fast (high pitch)
  brightness_by_envelope = true,  -- 4    brightness follows the drawn envelope (off = constant brightness)
  wobble = true,                  -- 5    the grain rides up / down with the live pitch warble
  ghosts = true,                  -- 7    a skipped grain is drawn as a dithered ghost (off = nothing)
  trails = true,                  --      short comet trail behind each grain
  crossfade = true,               --      the loop-fade crossfade shown as two grains trading brightness
}
-- ====================================================================

local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local P = {}

P.full_header = true               -- this page draws everything itself
P.hide_progress = true             -- the meter layer uses the top rows
P.animated = true                  -- redraw every tick (about 30 fps)
P.options = OPTIONS                -- (also reachable from the maiden REPL: BUFFRICE.pages... for experiments)

local layers, names = {}, {}
for _, name in ipairs(LAYERS) do
  layers[#layers + 1] = B.load("viz/layers/" .. name)
  names[#names + 1] = name
end
P.layer_names = names

local ctx = {opts = OPTIONS}

function P.enter()
  for _, l in ipairs(layers) do if l.enter then l.enter() end end
end

function P.leave()
  for _, l in ipairs(layers) do if l.leave then l.leave() end end
end

-- called every ui tick while this page is showing
function P.update(dt)
  M.update(dt)
end

function P.enc() end               -- not editable
function P.key() end

function P.draw()
  G.begin()
  for _, l in ipairs(layers) do l.draw(ctx) end
  G.flush()
end

return P
