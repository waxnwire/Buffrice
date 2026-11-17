-- snapshots.lua -- store and recall snapshots (used by the grid's SNAP page).
--
--   * RICE snapshots: one rice's whole sound -- every grain / ratio / modulator param and both
--     envelope curves. They leave that buffer's mixer strip alone (input, level, in gain, pan, mute,
--     solo, freeze; see C.MIXER_IDS) so recalling a sound never mutes or re-pans a buffer.
--   * SCENES: all four rices INCLUDING their mixer strips, plus the master level.
--
-- Recall can glide: numeric params move linearly over the chosen glide time; options (input, ratio
-- set, mod shapes, ...) and envelope curves switch at the start. Recall can also be quantized to the
-- norns clock (next beat / next bar). Snapshots are saved to disk and survive restarts.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local M = {}

M.data = {rice = {}, scene = {}}         -- data.rice[r][slot], data.scene[slot]
M.last = {rice = {}, scene = nil}        -- last stored / recalled slot per row (for the grid LEDs)
M.glide_i = 1                            -- index into C.GLIDE_TIMES (1 = instant)
M.quant_i = 1                            -- index into C.QUANT_BEATS (1 = none)

local FPS = 30                           -- glide update rate
local glides = {}                        -- running glide coroutines, one per rice (key 0 = scene)

for r = 1, C.NUM_RICE do M.data.rice[r] = {} end

-- ---- persistence ------------------------------------------------------------------------------
local function file()
  return _path.data .. "buffrice/snapshots.data"
end

function M.save()
  pcall(function()
    util.make_dir(_path.data .. "buffrice")
    tab.save({data = M.data, glide_i = M.glide_i, quant_i = M.quant_i}, file())
  end)
end

function M.load()
  local ok, t = pcall(function() return tab.load(file()) end)
  if not (ok and type(t) == "table" and type(t.data) == "table") then return end
  if type(t.data.rice) == "table" and type(t.data.scene) == "table" then
    M.data = t.data
    for r = 1, C.NUM_RICE do M.data.rice[r] = M.data.rice[r] or {} end
  end
  if type(t.glide_i) == "number" and C.GLIDE_TIMES[t.glide_i] then M.glide_i = t.glide_i end
  if type(t.quant_i) == "number" and C.QUANT_BEATS[t.quant_i] then M.quant_i = t.quant_i end
end

-- ---- capture ----------------------------------------------------------------------------------
local function capture_rice(r, include_mixer)
  local snap = {p = {}, A = K.copy_curve(S.env[r].A), B = K.copy_curve(S.env[r].B)}
  for _, e in ipairs(B.reg[r]) do
    if include_mixer or not e.mixer then snap.p[e.base] = params:get(e.id) end
  end
  return snap
end

function M.filled_rice(r, slot) return M.data.rice[r][slot] ~= nil end
function M.filled_scene(slot) return M.data.scene[slot] ~= nil end

function M.store_rice(r, slot)
  M.data.rice[r][slot] = capture_rice(r, false)
  M.last.rice[r] = slot
  M.save()
  K.notify("STORE R" .. r .. " S" .. slot)
  K.dirty()
end

function M.store_scene(slot)
  local sc = {rice = {}, master = params:get("buffrice_master"),
              dry = {params:get("buffrice_dry_send_a"), params:get("buffrice_dry_send_b")}}
  for r = 1, C.NUM_RICE do sc.rice[r] = capture_rice(r, true) end
  M.data.scene[slot] = sc
  M.last.scene = slot
  M.save()
  K.notify("STORE SCENE " .. slot)
  K.dirty()
end

function M.clear_rice(r, slot)
  M.data.rice[r][slot] = nil
  if M.last.rice[r] == slot then M.last.rice[r] = nil end
  M.save()
  K.dirty()
end

function M.clear_scene(slot)
  M.data.scene[slot] = nil
  if M.last.scene == slot then M.last.scene = nil end
  M.save()
  K.dirty()
end

-- ---- recall -----------------------------------------------------------------------------------
-- Apply the options and envelopes of a rice snapshot right away; return the list of numeric moves
-- ({id, from, to, r}) so the caller can glide them.
local function plan_rice(r, snap)
  local moves = {}
  for _, e in ipairs(B.reg[r]) do                 -- options first (the ratio set before its weights)
    local v = snap.p[e.base]
    if v ~= nil and e.kind == "option" and params:get(e.id) ~= v then params:set(e.id, v) end
  end
  S.env[r] = {A = K.copy_curve(snap.A), B = K.copy_curve(snap.B)}
  S.env_sel[r] = 1
  K.send_env(r, 1)
  K.send_env(r, 2)
  for _, e in ipairs(B.reg[r]) do
    local v = snap.p[e.base]
    if v ~= nil and e.kind == "control" then
      local from = params:get(e.id)
      if from ~= v then moves[#moves + 1] = {id = e.id, from = from, to = v, r = r} end
    end
  end
  return moves
end

local function send_affected_weights(affected)
  for r in pairs(affected) do
    if r > 0 then K.send_weights(r) end
  end
end

-- move the params to their targets, instantly or as a glide of `secs` seconds
local function run_moves(moves, secs, key)
  if glides[key] then clock.cancel(glides[key]); glides[key] = nil end
  local affected = {}
  for _, mv in ipairs(moves) do affected[mv.r] = true end

  if secs <= 0 or #moves == 0 then
    S.suppress_w = true                           -- weights are sent once per rice at the end
    K.quietly(function() for _, mv in ipairs(moves) do params:set(mv.id, mv.to) end end)
    S.suppress_w = false
    send_affected_weights(affected)
    return
  end

  local steps = math.max(1, math.floor(secs * FPS))
  glides[key] = clock.run(function()
    for i = 1, steps do
      clock.sleep(1 / FPS)
      local t = i / steps
      S.suppress_w = true
      K.quietly(function() for _, mv in ipairs(moves) do params:set(mv.id, mv.from + (mv.to - mv.from) * t) end end)
      S.suppress_w = false
      send_affected_weights(affected)
    end
    glides[key] = nil
  end)
end

-- wait for the next beat / bar (if quantize is on), then call fn
local function when_due(fn)
  local q = C.QUANT_BEATS[M.quant_i]
  if q > 0 then
    clock.run(function()
      clock.sync(q)
      fn()
    end)
  else
    fn()
  end
end

function M.recall_rice(r, slot)
  local snap = M.data.rice[r][slot]
  if not snap then return end
  M.last.rice[r] = slot
  K.notify("SNAP R" .. r .. " S" .. slot)
  K.dirty()
  when_due(function()
    K.quietly(function() run_moves(plan_rice(r, snap), C.GLIDE_TIMES[M.glide_i], r) end)
  end)
end

function M.recall_scene(slot)
  local sc = M.data.scene[slot]
  if not sc then return end
  M.last.scene = slot
  K.notify("SCENE " .. slot)
  K.dirty()
  when_due(function()
    local moves = {}
    for r = 1, C.NUM_RICE do
      if sc.rice[r] then
        for _, mv in ipairs(plan_rice(r, sc.rice[r])) do moves[#moves + 1] = mv end
      end
    end
    local m = params:get("buffrice_master")
    if sc.master and sc.master ~= m then moves[#moves + 1] = {id = "buffrice_master", from = m, to = sc.master, r = 0} end
    for k, id in ipairs({"buffrice_dry_send_a", "buffrice_dry_send_b"}) do   -- scenes include the dry sends
      local to, from = sc.dry and sc.dry[k], params:get(id)
      if to and to ~= from then moves[#moves + 1] = {id = id, from = from, to = to, r = 0} end
    end
    K.quietly(function() run_moves(moves, C.GLIDE_TIMES[M.glide_i], 0) end)
  end)
end

-- stop any running glide (used when the script unloads)
function M.cancel_all()
  for key, id in pairs(glides) do clock.cancel(id); glides[key] = nil end
end

return M
