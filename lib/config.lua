-- config.lua -- every constant and static table in one place.
-- Nothing here touches the engine, params or screen, so it is the safest file to edit:
-- add a factory preset, a ratio set, a modulation destination, a PARAMS row, ...
local B = ...
local C = {}

C.NUM_RICE = 4           -- number of independent rices (engine side is also 4)
C.NSLOTS = 13            -- ratio slots per rice (engine side is also 13)
C.MAX_PTS = 16           -- max points per envelope curve (engine accepts up to 16)
C.MIN_PTS = 2

-- ---- the PARAMS page ------------------------------------------------------------------
-- id matches the engine command name; `step` is the fine step (coarse = 4x);
-- `opt = true` rows are option params (input / mute / solo / freeze) that are created by
-- params_setup.lua in the mixer group instead of here.
C.PARAMS = {
  -- the buffer's own master strip (same controls as its fader on the MASTER page)
  {id = "in_sel",       name = "input",      opt = true},   -- option: LR / L / R
  {id = "out_gain",     name = "level",      min = 0,     max = 2,      def = 1.0,  step = 0.01},
  {id = "in_gain",      name = "in gain",    min = 0,     max = 2,      def = 1.0,  step = 0.01},
  {id = "pan",          name = "pan",        min = -1,    max = 1,      def = 0.0,  step = 0.05},
  -- sends to the norns "fx" mod (Send A / Send B): taken after level, mute and pan, before the master level
  {id = "send_a",       name = "send A",     min = 0,     max = 1,      def = 0.0,  step = 0.01},
  {id = "send_b",       name = "send B",     min = 0,     max = 1,      def = 0.0,  step = 0.01},
  {id = "mute",         name = "mute",       opt = true},
  {id = "solo",         name = "solo",       opt = true},
  {id = "freeze",       name = "freeze",     opt = true},   -- stop recording; keep looping what is in the buffers
  -- the grain controls
  {id = "win_start",    name = "win start",  min = 0,     max = 1,      def = 0.08, step = 0.005},
  {id = "win_end",      name = "win end",    min = 0,     max = 1,      def = 0.67, step = 0.005},
  -- loop fade: 0 = hard cut at every window repeat (clicky / glitchy), 1 = fully crossfaded (smooth)
  {id = "loop_fade",    name = "loop fade",  min = 0,     max = 1,      def = 0.5,  step = 0.01},
  {id = "jit_start",    name = "jit start",  min = 0,     max = 0.5,    def = 0.0,  step = 0.005},
  {id = "jit_end",      name = "jit end",    min = 0,     max = 0.5,    def = 0.0,  step = 0.005},
  {id = "win_speed",    name = "win speed",  min = -5,    max = 5,      def = 1.0,  step = 0.01},
  {id = "toggle_speed", name = "toggle hz",  min = 0.01,  max = 5,      def = 0.57, step = 0.01},
  {id = "overlap",      name = "overlap",    min = -0.49, max = 0.49,   def = 0.29, step = 0.01},
  {id = "phase",        name = "phase",      min = 0,     max = 6.2831, def = 1.71, step = 0.02},
  {id = "morph",        name = "env morph",  min = 0,     max = 1,      def = 0.0,  step = 0.01},
  {id = "skip",         name = "skip prob",  min = 0,     max = 1,      def = 0.0,  step = 0.01},
  {id = "hpf",          name = "hpf hz",     min = 0,     max = 800,    def = 22.9, step = 1, fmt = "%.0f"},
  {id = "len",          name = "buf len s",  min = 0.05,  max = 4,      def = 1.0,  step = 0.05},
}

-- ids that belong to a buffer's mixer strip. Snapshots of a single rice leave these alone
-- (so recalling a sound never mutes or re-pans a buffer); full-scene snapshots include them.
C.MIXER_IDS = {in_sel = true, out_gain = true, in_gain = true, pan = true, mute = true, solo = true, freeze = true,
               send_a = true, send_b = true}

-- ---- the five factory presets from the original plugin (they only touch the original controls) ----
C.PRESETS = {
  {name = "loco",            win_start = 0.196, win_end = 0.808, win_speed = 1.0,   toggle_speed = 0.898, overlap = 0.39,   hpf = 22.9, phase = 0},
  {name = "reverz3",         win_start = 0.838, win_end = 0.139, win_speed = 0.607, toggle_speed = 1.077, overlap = 0.396,  hpf = 22.9, phase = 0},
  {name = "tiny shy stutter bot", win_start = 0.245, win_end = 0.344, win_speed = 3.852, toggle_speed = 2.135, overlap = -0.072, hpf = 68.1, phase = 4.467},
  {name = "fragmentolettes", win_start = 0.245, win_end = 0.705, win_speed = 2.52,  toggle_speed = 3.418, overlap = 0.223,  hpf = 68.1, phase = 0},
  {name = "Darth asthma",    win_start = 0.080, win_end = 0.674, win_speed = 0.064, toggle_speed = 0.571, overlap = 0.289,  hpf = 22.9, phase = 0},
}

-- ---- envelopes ---------------------------------------------------------------------------
-- Two curves per rice. Points are {x, y} in 0..1, sorted by x.
-- A = the original Buff rice window, B = a "bubbling" shape to morph toward.
C.DEFAULT_ENV = {
  A = {{0, 0}, {0.18, 1}, {0.6, 0.98}, {1, 0}},
  B = {{0, 0}, {0.1, 0.9}, {0.22, 0.15}, {0.38, 0.85}, {0.52, 0.1}, {0.7, 0.75}, {0.85, 0.2}, {1, 0}},
}

-- ---- ratio sets (SPEED page and grid RATIO page) --------------------------------------------
-- r = speed ratios (negative = reverse), l = bar labels, d = long descriptions. "R" = reverse at 1x.
local function st(n) return 2 ^ (n / 12) end

local function make_set(name, semis, ratios, labels)
  local s = {name = name, r = {}, l = {}, d = {}}
  if semis then
    for i, n in ipairs(semis) do
      s.r[i] = st(n)
      s.l[i] = (n == 10) and "T" or ((n == 11) and "E" or tostring(n))   -- T = 10, E = 11
      s.d[i] = string.format("%+d st", n)
    end
  else
    for i, v in ipairs(ratios) do
      s.r[i] = v
      s.l[i] = labels[i]
      s.d[i] = "x" .. labels[i]
    end
  end
  local n = #s.r + 1
  s.r[n] = -1
  s.l[n] = "R"
  s.d[n] = "reverse x1"
  return s
end

C.SETS = {
  make_set("octaves",    nil, {0.25, 0.5, 1, 2, 4}, {".25", ".5", "1", "2", "4"}),
  make_set("oct+5ths",   nil, {0.5, 2 / 3, 1, 1.5, 2, 3}, {".5", "2/3", "1", "1.5", "2", "3"}),
  make_set("pentatonic", {-12, 0, 2, 4, 7, 9, 12}),
  make_set("chromatic",  {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11}),
}
C.DEFAULT_SET = 2

-- ---- modulators ------------------------------------------------------------------------------
C.SHAPES = {"sine", "tri", "saw", "square", "s&h", "smooth", "walk"}
C.DESTS = {"speed ct", "win start", "win end", "overlap", "phase", "toggle hz", "pan", "hpf", "out gain", "env morph"}
C.DIV_NAMES = {"8", "4", "2", "1", "1/2", "1/4", "1/8", "1/16"}          -- cycle length in beats
C.DIV_BEATS = {8, 4, 2, 1, 0.5, 0.25, 0.125, 0.0625}
C.MOD_NAMES = {"shape", "sync", "rate", "walk step", "walk pull"}
C.NMODROWS = 5 + #C.DESTS

-- ---- norns screen pages ------------------------------------------------------------------------
C.PAGES = {"PARAMS", "ENVELOPE", "SPEED", "MOD"}        -- per rice; page 0 (MASTER) comes first
C.NPAGES = #C.PAGES
-- Where the two extra pages sit in the E1 walk (see nav.lua). SENDS is placed first, then RICE, so a
-- position is where that page ends up: 1 = first (the page the script opens on), 99 = last.
C.SENDS_POS = 2                                          -- the SENDS page (fx mod send matrix): right after MASTER
C.VIEW_POS = 3                                           -- the RICE page (performance view): right after SENDS
C.TOTAL = 3 + C.NUM_RICE * C.NPAGES                      -- E1 walks through this many positions (MASTER, SENDS, RICE, 4 x pages per rice)

-- ---- sends to the fx mod: the rows of the SENDS page (source name, kind) ----
C.SEND_SOURCES = {"DRY", "R1", "R2", "R3", "R4"}          -- DRY = the raw norns input; R1..R4 = each rice's output
C.IN_LABELS = {"LR", "L", "R"}                           -- input choices: stereo, left only, right only

-- ---- grid PERFORM page rows (shared with the RICE view, which shows the holds) ----
C.PERF = {freeze = 1, cut = 2, scatter = 3, skip = 4, reverse = 5, double = 6, half = 7, mute = 8}
C.TOAST_FRAMES = 45                                      -- how long a toast stays up (frames at ~30 fps = 1.5 s)

-- ---- snapshots (grid SNAP page) --------------------------------------------------------------
C.SNAP_SLOTS = 14                                        -- slots per row (grid columns 1..14)
C.GLIDE_TIMES = {0, 0.25, 0.5, 1, 2, 4, 8, 16}           -- seconds, selectable on the grid
C.QUANT_BEATS = {0, 1, 4}                                -- recall quantize: none / next beat / next bar

return C
