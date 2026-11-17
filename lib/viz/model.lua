-- viz/model.lua -- the settings-driven grain model behind the RICE view.
--
-- It re-runs the engine's own rules from your REAL settings, so the picture follows what you set:
--   * a saw ramp at "toggle hz" (voice A offset by "phase"), scaled by "overlap": while it is <= 0 a voice
--     RECORDS (silent), otherwise it PLAYS a grain;
--   * every time a voice starts playing it draws a speed ratio from the weights, a jitter offset and a
--     skip decision (and its direction), exactly like the engine;
--   * the playhead loops the window with the loop-fade crossfade (a click = a "spark" when loop fade ~ 0);
--   * the two modulators (all 7 shapes) drive warble (cents), window, overlap, phase, toggle hz, level, morph.
-- It also reads K.effective(r), so held grid PERFORM pads (CUT, SCATTER, REVERSE, ...) show immediately.
--
-- HONEST LIMIT: this is a model, not a measurement. The random draws are its own (not the engine's) and
-- the saw phase is not locked to the audio, so grain starts will not line up sample-for-sample with what you
-- hear. Pitch, brightness, density, glitchiness, freeze, mute etc. are all faithful to the settings.
local B = ...
local C, S, K, curve = B.cfg, B.s, B.core, B.curve
local M = {lanes = {}, time = 0, level = 0}

local ENV_N = 64
local TWO_PI = 2 * math.pi

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function rnd() return math.random() * 2 - 1 end

local function new_voice()
  return {playing = false, x = 0, w = 0, R = 1, L = 0, a = 0, b = 0, dir = 1, rev = false, skipped = false,
          ratio = 1, spd0 = 1, size = 1.5, angle = 0, pos = 0, pos2 = 0, g = 0, tp = {}, tc = {}}
end

local function new_mod()
  return {ph = math.random(), held = 0, prev = 0, tgt = rnd(), val = 0, sm = 0}
end

for r = 1, C.NUM_RICE do
  M.lanes[r] = {
    r = r, ramp = math.random(), v = {new_voice(), new_voice()}, mod = {new_mod(), new_mod()},
    amt = {{}, {}}, md = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, raw = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
    sparks = {}, wbuf = {}, env_v = -1, ea = {}, eb = {},
    -- settings, refreshed every update
    lf = 1, jit_s = 0, jit_e = 0, skip = 0, base_speed = 1, len = 1, cents = 0, ws = 0.1, we = 0.7,
    overlap = 0.3, phase = 0, morph = 0, level = 1, dim = 1, frozen = false, muted = false, in_sel = 1,
  }
end

-- ---- the modulators (same shapes as the engine) -------------------------------------------------------
local function mod_step(ms, shape, hz, step, pull, dt)
  local wrapped = false
  ms.ph = ms.ph + hz * dt
  if ms.ph >= 1 then ms.ph = ms.ph % 1; wrapped = true end
  local ph = ms.ph
  if shape == 1 then return math.sin(ph * TWO_PI)
  elseif shape == 2 then return (ph < 0.5) and (4 * ph - 1) or (3 - 4 * ph)
  elseif shape == 3 then return ph * 2 - 1
  elseif shape == 4 then return (ph < 0.5) and 1 or -1
  elseif shape == 5 then
    if wrapped then ms.held = rnd() end
    return ms.held
  elseif shape == 6 then                                   -- smooth random
    if wrapped then ms.prev = ms.tgt; ms.tgt = rnd() end
    local t = ph * ph * (3 - 2 * ph)
    return ms.prev + (ms.tgt - ms.prev) * t
  end
  -- random walk: random steps, pulled back toward 0, reflected at +-1, smoothed
  if wrapped then ms.val = ms.val + rnd() * step end
  ms.val = ms.val * math.exp(-pull * 2 * dt)
  if ms.val > 1 then ms.val = 2 - ms.val elseif ms.val < -1 then ms.val = -2 - ms.val end
  ms.sm = ms.sm + (ms.val - ms.sm) * math.min(1, dt / (0.7 / math.max(hz, 0.05)))
  return ms.sm
end

-- ---- envelope (the drawn curves, blended by morph) ---------------------------------------------------------
local function refresh_env(l)
  local v = S.env_ver[l.r]
  if l.env_v ~= v then
    l.ea = curve.table(S.env[l.r].A, ENV_N)
    l.eb = curve.table(S.env[l.r].B, ENV_N)
    l.env_v = v
  end
end

-- envelope value (0..1) at position x (0..1) of a play phase
function M.env_at(l, x)
  x = clamp(x, 0, 1) * (ENV_N - 1)
  local i = math.floor(x)
  local f = x - i
  i = i + 1
  local j = math.min(i + 1, ENV_N)
  local a = l.ea[i] * (1 - f) + l.ea[j] * f
  local b = l.eb[i] * (1 - f) + l.eb[j] * f
  return a * (1 - l.morph) + b * l.morph
end

-- how bright a playing voice is: its envelope x the rice's level x (dimmed if muted)
function M.brightness(l, v)
  return M.env_at(l, v.x) * l.level * l.dim
end

-- ---- settings ---------------------------------------------------------------------------------------------
local function read_settings(l, dt)
  local r, pid = l.r, K.pid
  local e = K.effective(r)
  l.lf, l.jit_s, l.jit_e, l.skip, l.base_speed = e.loop_fade, e.jit_s, e.jit_e, e.skip, e.speed
  l.len = params:get(pid(r, "len"))
  l.frozen = params:get(pid(r, "freeze")) == 2
  l.muted = K.eff_mute(r)
  l.in_sel = params:get(pid(r, "in_sel"))
  l.dim = l.muted and 0.18 or 1

  -- modulators -> the 10 destination values (same scaling as the engine)
  for d = 1, 10 do l.raw[d] = 0 end
  for m = 1, 2 do
    local mp = "m" .. m .. "_"
    local any = false
    for d = 1, 10 do
      local a = params:get(pid(r, mp .. "a" .. d))
      l.amt[m][d] = a
      if a ~= 0 then any = true end
    end
    local val = mod_step(l.mod[m], params:get(pid(r, mp .. "shape")), K.mod_hz(r, m),
      params:get(pid(r, mp .. "step")), params:get(pid(r, mp .. "pull")), dt)
    if any then for d = 1, 10 do l.raw[d] = l.raw[d] + val * l.amt[m][d] end end
  end
  local k = math.min(1, dt / 0.02)
  for d = 1, 10 do l.md[d] = l.md[d] + (l.raw[d] - l.md[d]) * k end
  local md = l.md

  l.cents = md[1] * 200
  l.ws = params:get(pid(r, "win_start")) + md[2] * 0.25
  l.we = params:get(pid(r, "win_end")) + md[3] * 0.25
  l.overlap = clamp(params:get(pid(r, "overlap")) + md[4] * 0.5, -0.49, 0.49)
  l.phase = params:get(pid(r, "phase")) + md[5] * math.pi
  l.toggle = params:get(pid(r, "toggle_speed")) * 2 ^ md[6]
  l.level = clamp(params:get(pid(r, "out_gain")) * math.max(0, 1 + md[9]), 0, 1)
  l.morph = clamp(params:get(pid(r, "morph")) + md[10], 0, 1)
  refresh_env(l)
end

-- ---- grains -------------------------------------------------------------------------------------------------
local function draw_ratio(l)
  local set = K.cur_set(l.r)
  local n, total = #set.r, 0
  for k = 1, n do
    l.wbuf[k] = params:get(K.wid(l.r, k))
    total = total + l.wbuf[k]
  end
  if total <= 0 then return 1 end                              -- the engine falls back to 1x too
  local x, acc = math.random() * total, 0
  for k = 1, n do
    acc = acc + l.wbuf[k]
    if x <= acc then return set.r[k] end
  end
  return set.r[n]
end

local function clear(t) for i = #t, 1, -1 do t[i] = nil end end

local function start_grain(l, v)
  v.ratio = draw_ratio(l)
  v.spd0 = l.base_speed * v.ratio                              -- signed: negative = backwards
  v.rev = v.spd0 < 0
  v.skipped = math.random() < l.skip
  v.a = clamp(l.ws + rnd() * l.jit_s, 0, 1)
  v.b = clamp(l.we + rnd() * l.jit_e, 0, 1)
  v.dir = (v.b >= v.a) and 1 or -1
  v.R = math.max(math.abs(v.b - v.a) * l.len, 0.03)            -- window length in seconds of buffer
  v.L = clamp(l.lf, 0, 1) * v.R * 0.5
  v.w = v.L
  v.angle = rnd() * 0.55
  v.size = clamp(2.0 * (1 / math.max(math.abs(v.spd0), 0.05)) ^ 0.5, 0.9, 4.2)   -- slow = big
  clear(v.tp); clear(v.tc)
end

local function advance(l, v, vi, dt)
  local R = v.R
  v.L = clamp(l.lf, 0, 1) * R * 0.5
  local cycle = math.max(R - v.L, 0.02)
  v.w = v.w + math.abs(v.spd0) * 2 ^ (l.cents / 1200) * dt
  if v.w >= R then                                             -- the window repeats
    if l.lf < 0.2 and not v.skipped and #l.sparks < 24 then    -- no loop fade = a click = a spark
      local at = v.rev and 0 or R
      l.sparks[#l.sparks + 1] = {age = 0, frac = v.a + v.dir * (at / l.len), vi = vi}
    end
    v.w = v.L + ((v.w - R) % cycle)
  end
  local wpos = v.rev and (R - v.w) or v.w
  v.pos = v.a + v.dir * (wpos / l.len)
  v.g = 0
  if v.L > 0.001 and v.w > R - v.L then                        -- crossfade zone: the tail trades with the head
    v.g = clamp((v.w - (R - v.L)) / v.L, 0, 1)
    local w2 = v.w - cycle
    local w2pos = v.rev and (R - w2) or w2
    v.pos2 = v.a + v.dir * (w2pos / l.len)
  end
  v.tp[#v.tp + 1] = v.pos
  v.tc[#v.tc + 1] = l.cents
  if #v.tp > 10 then table.remove(v.tp, 1); table.remove(v.tc, 1) end
end

local function update_lane(l, dt)
  -- age the sparks FIRST, so a spark created below is drawn at age 0 (the bright cross) before it ages
  for i = #l.sparks, 1, -1 do
    local sp = l.sparks[i]
    sp.age = sp.age + 1
    if sp.age >= 3 then table.remove(l.sparks, i) end
  end
  read_settings(l, dt)
  l.ramp = (l.ramp + l.toggle * dt) % 1
  local uni = params:get("buffrice_saw_mode") == 2
  for vi = 1, 2 do
    local v = l.v[vi]
    local u = (l.ramp + ((vi == 1) and (l.phase / TWO_PI) or 0)) % 1
    local saw = uni and u or (u * 2 - 1)
    local x = saw * (1 - l.overlap) + l.overlap
    local playing = x > 0
    if playing and not v.playing then start_grain(l, v) end
    v.playing, v.x = playing, x
    if playing then
      advance(l, v, vi, dt)
    elseif #v.tp > 0 then
      clear(v.tp); clear(v.tc)
    end
  end
end

-- step the model by dt seconds (called by the RICE page every ui tick)
function M.update(dt)
  M.time = M.time + dt
  local level = 0
  for r = 1, C.NUM_RICE do
    local l = M.lanes[r]
    update_lane(l, dt)
    for vi = 1, 2 do
      local v = l.v[vi]
      if v.playing and not v.skipped then level = level + M.brightness(l, v) end
    end
  end
  M.level = level                                              -- a rough overall level, used if no system meter
end

return M
