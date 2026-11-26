-- core.lua -- shared state and the helpers every other file uses:
--   * B.s     the one table of UI / runtime state (selected page, rice, envelopes, ...)
--   * id helpers (pid / wid), small data helpers
--   * "send" helpers that push a param's value to the engine (ratios, weights, envelopes, mod rates)
--   * mixer logic (mute / solo / input cycling)
--   * K.dirty(): ask for a redraw of the norns screen and the grid (redraws are throttled)
local B = ...
local C = B.cfg
local K = {}

-- ---- shared state ------------------------------------------------------------------------------
local S = {
  pos = 1,            -- 1..C.TOTAL, moved by E1 (1 = MASTER)
  rice = 1,           -- derived from pos
  page = 0,           -- derived from pos: 0 = MASTER, 1..4 = PARAMS / ENVELOPE / SPEED / MOD
  row = 1,            -- PARAMS page: selected row
  alt = false,        -- K1 held
  k2 = false,         -- K2 held
  mix_sel = 1,        -- MASTER page: selected fader (1..4 = rices, 5 = master)
  mod_sel = 1,        -- MOD page: which modulator is edited
  mod_row = 1,        -- MOD page: selected row
  env = {},           -- env[r] = {A = {{x,y}...}, B = {...}}
  env_sel = {},       -- per rice: selected envelope point (A's points first, then B's)
  spd_sel = {},       -- per rice: selected ratio slot on the SPEED page (#slots+1 = fine)
  preset_i = {},      -- per rice: last factory preset applied
  suppress_w = false, -- true while weights are set in bulk (send them to the engine once at the end)
  last_hz = {},       -- last mod rate sent for clock-synced modulators
  dirty_screen = true,
  dirty_grid = true,
  booted = false,     -- true once init has finished (trigger params must not fire before that)
  frame = 0,          -- counts ui ticks (~30 per second); the RICE view uses it for timing
  toast = nil,        -- {text, expire}: the last grid / MIDI action, shown by the RICE view's toast layer
  quiet = 0,          -- > 0 while WE are changing params (encoders, grid, snapshots): no toasts for those
  perf = {},          -- perf[r][row] = number of grid PERFORM pads holding that row on rice r (see C.PERF)
  perf_intensity = 4, -- PERFORM intensity bar (1..8)
  env_ver = {},       -- env_ver[r] changes whenever rice r's envelope is sent (cache key for the RICE view)
}
B.s = S
for r = 1, C.NUM_RICE do
  S.perf[r] = {0, 0, 0, 0, 0, 0, 0, 0}
  S.env_ver[r] = 0
end

-- ---- ids and small helpers ---------------------------------------------------------------------
function K.pid(r, id) return "r" .. r .. "_" .. id end        -- param id of a rice's control
function K.wid(r, k) return "r" .. r .. "_w" .. k end         -- param id of a ratio weight

function K.unity_slot(set)
  for k, v in ipairs(set.r) do if v == 1 then return k end end
  return 1
end

function K.copy_curve(c)
  local t = {}
  for i, p in ipairs(c) do t[i] = {p[1], p[2]} end
  return t
end

function K.cur_set(r) return C.SETS[params:get(K.pid(r, "set"))] end

-- request a redraw of the norns screen and the grid; they are redrawn together by a ~20 fps tick,
-- so changing many params at once (a snapshot glide, a MIDI sweep) does not redraw hundreds of times
function K.dirty()
  S.dirty_screen = true
  S.dirty_grid = true
end

-- ---- notifications (the toast) --------------------------------------------------------------------
-- a short message about the last grid / MIDI action; the RICE view's toast layer shows it for ~1.5 s
function K.notify(text)
  S.toast = {text = text, expire = S.frame + C.TOAST_FRAMES}
end

-- run fn(...) with param-change toasts switched off (used for changes made by our own UI)
function K.quietly(fn, ...)
  S.quiet = S.quiet + 1
  local ok, err = pcall(fn, ...)
  S.quiet = S.quiet - 1
  if not ok then error(err, 0) end
end

-- a param changed; toast it unless it was our own UI that changed it (so what shows are MIDI changes)
function K.touch(r, label, text)
  if S.quiet > 0 then return end
  K.notify(string.format("R%d %s %s", r, string.upper(label), text):sub(1, 22))
end

-- ---- the values the engine is actually using: params + any held grid PERFORM pads -----------------
-- (single source of truth: the grid sends these to the engine, the RICE view draws them)
function K.effective(r)
  local a = S.perf[r]
  local amt = S.perf_intensity / 8
  local e = {}
  e.loop_fade = (a[C.PERF.cut] > 0) and 0 or params:get(K.pid(r, "loop_fade"))
  e.jit_s = params:get(K.pid(r, "jit_start"))
  e.jit_e = params:get(K.pid(r, "jit_end"))
  if a[C.PERF.scatter] > 0 then
    e.jit_s = math.max(e.jit_s, amt * 0.5)
    e.jit_e = math.max(e.jit_e, amt * 0.5)
  end
  e.skip = params:get(K.pid(r, "skip"))
  if a[C.PERF.skip] > 0 then e.skip = math.max(e.skip, amt) end
  local speed = params:get(K.pid(r, "win_speed"))
  if a[C.PERF.reverse] > 0 then speed = -speed end
  if a[C.PERF.double] > 0 then speed = speed * 2 end
  if a[C.PERF.half] > 0 then speed = speed * 0.5 end
  e.speed = util.clamp(speed, -5, 5)
  return e
end

-- ---- sending values to the engine --------------------------------------------------------------
function K.send_env(r, c)       -- c = 1 (curve A) or 2 (curve B)
  S.env_ver[r] = S.env_ver[r] + 1
  local pts = (c == 1) and S.env[r].A or S.env[r].B
  local flat = {}
  for _, p in ipairs(pts) do
    flat[#flat + 1] = string.format("%.4f,%.4f", p[1], p[2])
  end
  engine.env(r, c, table.concat(flat, ","))
end

function K.send_ratios(r)
  local set = K.cur_set(r)
  local t = {}
  for k = 1, C.NSLOTS do t[k] = string.format("%.6f", set.r[k] or 1) end
  engine.ratios(r, table.concat(t, ","))
end

function K.send_weights(r)
  local set = K.cur_set(r)
  local t = {}
  for k = 1, C.NSLOTS do
    local w = (k <= #set.r) and params:get(K.wid(r, k)) or 0
    t[k] = string.format("%.4f", w)
  end
  engine.weights(r, table.concat(t, ","))
end

-- weights restart with only the 1x slot
function K.reset_weights(r)
  local u = K.unity_slot(K.cur_set(r))
  S.suppress_w = true
  for k = 1, C.NSLOTS do params:set(K.wid(r, k), (k == u) and 1 or 0) end
  S.suppress_w = false
  K.send_weights(r)
end

-- modulator rate in Hz: free, or locked to the norns clock
function K.mod_hz(r, m)
  if params:get(K.pid(r, "m" .. m .. "_sync")) == 2 then
    local beats = C.DIV_BEATS[params:get(K.pid(r, "m" .. m .. "_div"))]
    return clock.get_tempo() / 60 / beats
  end
  return params:get(K.pid(r, "m" .. m .. "_rate"))
end

function K.send_mod_rate(r, m)
  local hz = K.mod_hz(r, m)
  S.last_hz[r * 10 + m] = hz
  engine["m" .. m .. "_rate"](r, hz)
end

-- coroutine (run with clock.run): re-sends clock-synced mod rates when the tempo changes
function K.sync_loop()
  while true do
    clock.sleep(0.25)
    for r = 1, C.NUM_RICE do
      for m = 1, 2 do
        if params:get(K.pid(r, "m" .. m .. "_sync")) == 2 then
          local hz = K.mod_hz(r, m)
          if S.last_hz[r * 10 + m] ~= hz then K.send_mod_rate(r, m) end
        end
      end
    end
  end
end

-- ---- factory presets and ratio sets ----------------------------------------------------------------
-- put every grain / pitch / modulator param of rice r back to its default (never the mixer strip)
function K.reset_sound(r)
  S.suppress_w = true
  for _, e in ipairs(B.reg[r]) do
    if not e.mixer and e.def ~= nil then params:set(e.id, e.def) end
  end
  S.suppress_w = false
  K.send_weights(r)
end

function K.apply_preset(r, i)
  local pr = C.PRESETS[i]
  if pr.reset then K.reset_sound(r) end                  -- the new-style presets are complete sounds
  if pr.set then params:set(K.pid(r, "set"), pr.set) end
  if pr.weights then                                     -- ratio weights by bar label, e.g. {["1"] = 0.5, ["R"] = 0.1}
    local set = K.cur_set(r)
    S.suppress_w = true
    for k = 1, C.NSLOTS do params:set(K.wid(r, k), 0) end
    for label, w in pairs(pr.weights) do
      local found = false
      for k, l in ipairs(set.l) do
        if l == label then params:set(K.wid(r, k), w); found = true end
      end
      if not found then print("buffrice preset '" .. pr.name .. "': no ratio bar labelled " .. label .. " in set " .. set.name) end
    end
    S.suppress_w = false
    K.send_weights(r)
  end
  for k, v in pairs(pr) do
    if k ~= "name" and k ~= "reset" and k ~= "set" and k ~= "weights" then params:set(K.pid(r, k), v) end
  end
  S.preset_i[r] = i
end

function K.step_preset(r, dir)
  local i = S.preset_i[r]
  if dir > 0 then
    i = i % #C.PRESETS + 1
  else
    i = (i <= 1) and #C.PRESETS or i - 1
  end
  K.apply_preset(r, i)
end

-- next / previous ratio set; the weights restart with only the 1x slot
function K.step_set(r, dir)
  local i = ((params:get(K.pid(r, "set")) - 1 + dir) % #C.SETS) + 1
  params:set(K.pid(r, "set"), i)
  K.reset_weights(r)
  S.spd_sel[r] = util.clamp(S.spd_sel[r], 1, #C.SETS[i].r + 1)
end

-- ---- mixer: mute / solo / input ------------------------------------------------------------------
function K.solo_active()
  for r = 1, C.NUM_RICE do
    if params:get(K.pid(r, "solo")) == 2 then return true end
  end
  return false
end

-- a rice is silent if it is muted, or if any rice is soloed and this one is not
function K.eff_mute(r)
  if params:get(K.pid(r, "mute")) == 2 then return true end
  return K.solo_active() and params:get(K.pid(r, "solo")) ~= 2
end

function K.send_mutes()
  for r = 1, C.NUM_RICE do engine.mute(r, K.eff_mute(r) and 1 or 0) end
end

-- flip an off/on option param
function K.toggle_param(id)
  params:set(id, (params:get(id) == 1) and 2 or 1)
end

-- cycle a rice's input: LR (stereo) > L > R
function K.cycle_input(r, dir)
  if r > C.NUM_RICE then return end
  local id = K.pid(r, "in_sel")
  params:set(id, ((params:get(id) - 1 + dir) % #C.IN_LABELS) + 1)
end

return K
