-- params_setup.lua -- creates every norns parameter and wires it to the engine.
-- (Everything is also in the PARAMETERS menu: MIDI-mappable and saved in PSETs.)
--
-- NOTE on ids: on norns a param GROUP's id is its name, so a group must never share an id with
-- a control. All ids here are namespaced ("buffrice_...", "r1_...") so they cannot collide with
-- the system or other scripts.
--
-- B.reg[r] lists every param of rice r ({base, id, kind, mixer}); the snapshot code uses it.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local M = {}

B.reg = {}

local function register(r, base, id, kind, def)
  table.insert(B.reg[r], {base = base, id = id, kind = kind, def = def, mixer = C.MIXER_IDS[base] and true or false})
end

-- Every param action also calls K.touch, which shows a toast ("R1 WIN START 0.32") on the RICE view --
-- but only for changes that did NOT come from our own UI (those run inside K.quietly), so in practice
-- it shows what a MIDI controller touched. Ratio weights are skipped (too chatty).
local function add_control(r, base, name, spec, on_set)
  local id = K.pid(r, base)
  params:add_control(id, name, spec)
  params:set_action(id, function(v)
    on_set(v)
    if not base:match("^w%d") then K.touch(r, name, string.format("%.2f", v)) end
  end)
  register(r, base, id, "control", spec.default)
end

local function add_option(r, base, name, options, default, on_set)
  local id = K.pid(r, base)
  params:add_option(id, name, options, default)
  params:set_action(id, function(v)
    on_set(v)
    K.touch(r, name, tostring(options[v]))
  end)
  register(r, base, id, "option", default)
end

-- create all params (call once, from init, before params:bang)
function M.create()
  params:add_group("master mixer", 3)
  params:add_control("buffrice_master", "master level", controlspec.new(0, 2, "lin", 0.01, 1))
  params:set_action("buffrice_master", function(v)
    engine.master(v)
    K.dirty()
  end)
  -- the raw norns input ("dry") to the fx mod sends; each rice has its own send A / send B in its main group
  for k, ab in ipairs({"a", "b"}) do
    params:add_control("buffrice_dry_send_" .. ab, "dry > send " .. string.upper(ab), controlspec.new(0, 1, "lin", 0.01, 0))
    params:set_action("buffrice_dry_send_" .. ab, function(v)
      engine["dry_send_" .. ab](v)
      if S.quiet == 0 then K.notify(string.format("DRY SEND %s %.2f", string.upper(ab), v)) end
      K.dirty()
    end)
  end

  -- tools for chasing clicks in the buffers (README: "Buffer tools")
  params:add_group("buffer tools", 7)
  params:add_option("buffrice_fresh", "window plays", {"recorded part", "whole buffer (old)"}, 1)
  params:set_action("buffrice_fresh", function(v) engine.fresh_mode(v == 1 and 1 or 0) end)
  params:add_control("buffrice_dump_slices", "print: slices", controlspec.new(8, 256, "lin", 1, 64))
  local function dump(which)
    return function()
      if not S.booted then return end                       -- trigger params may fire during params:bang
      engine.dump(which, math.floor(params:get("buffrice_dump_slices") + 0.5))
      print("buffrice: printing buffers; the numbers appear in maiden's sclang tab (after a moment)")
    end
  end
  params:add_trigger("buffrice_dump_all", "print all buffers")
  params:set_action("buffrice_dump_all", dump(0))
  for r = 1, C.NUM_RICE do
    params:add_trigger("buffrice_dump_" .. r, "print rice " .. r .. " buffers A+B")
    params:set_action("buffrice_dump_" .. r, dump(r))
  end

  for r = 1, C.NUM_RICE do
    S.env[r] = {A = K.copy_curve(C.DEFAULT_ENV.A), B = K.copy_curve(C.DEFAULT_ENV.B)}
    S.env_sel[r] = 1
    S.spd_sel[r] = 1
    S.preset_i[r] = 0
    B.reg[r] = {}

    -- main controls (option rows -- input / mute / solo / freeze -- are created in the mixer group below)
    local nctl = 0
    for _, p in ipairs(C.PARAMS) do if not p.opt then nctl = nctl + 1 end end
    params:add_group("rice " .. r, nctl)
    for _, p in ipairs(C.PARAMS) do
      if not p.opt then
        local def = p.def
        if p.id == "out_gain" and r > 1 then def = 0 end   -- only rice 1 sounds at start
        add_control(r, p.id, p.name, controlspec.new(p.min, p.max, "lin", p.step, def), function(v)
          engine[p.id](r, v)
          K.dirty()
        end)
      end
    end

    -- mixer: which input the rice listens to, mute, solo, freeze (level and pan are in the main group)
    params:add_group("rice " .. r .. " mixer", 4)
    add_option(r, "in_sel", "input", {"stereo", "L", "R"}, 1, function(v)
      engine.in_sel(r, v - 1)
      K.dirty()
    end)
    add_option(r, "mute", "mute", {"off", "on"}, 1, function(v)
      K.send_mutes()
      K.dirty()
    end)
    add_option(r, "solo", "solo", {"off", "on"}, 1, function(v)
      K.send_mutes()
      K.dirty()
    end)
    add_option(r, "freeze", "freeze", {"off", "on"}, 1, function(v)
      engine.freeze(r, v - 1)
      K.dirty()
    end)

    -- speed: ratio set + one probability weight per slot
    params:add_group("rice " .. r .. " speed", 1 + C.NSLOTS)
    local names = {}
    for i, s in ipairs(C.SETS) do names[i] = s.name end
    add_option(r, "set", "ratio set", names, C.DEFAULT_SET, function(v)
      K.send_ratios(r)
      K.send_weights(r)
      K.dirty()
    end)
    local u = K.unity_slot(C.SETS[C.DEFAULT_SET])
    for k = 1, C.NSLOTS do
      add_control(r, "w" .. k, "weight " .. k, controlspec.new(0, 1, "lin", 0.01, (k == u) and 1 or 0), function(v)
        if not S.suppress_w then K.send_weights(r) end
        K.dirty()
      end)
    end

    -- two modulators
    for m = 1, 2 do
      local mp = "m" .. m .. "_"
      params:add_group("rice " .. r .. " mod " .. m, 6 + #C.DESTS)
      add_option(r, mp .. "shape", "shape", C.SHAPES, m == 1 and 6 or 1, function(v)
        engine["m" .. m .. "_shape"](r, v - 1)
        K.dirty()
      end)
      add_control(r, mp .. "rate", "rate", controlspec.new(0.01, 20, "exp", 0, 0.5, "hz"), function(v)
        K.send_mod_rate(r, m)
        K.dirty()
      end)
      add_option(r, mp .. "sync", "clock sync", {"off", "on"}, 1, function(v)
        K.send_mod_rate(r, m)
        K.dirty()
      end)
      add_option(r, mp .. "div", "sync div (beats)", C.DIV_NAMES, 4, function(v)
        K.send_mod_rate(r, m)
        K.dirty()
      end)
      add_control(r, mp .. "step", "walk step", controlspec.new(0, 1, "lin", 0.01, 0.3), function(v)
        engine["m" .. m .. "_step"](r, v)
        K.dirty()
      end)
      add_control(r, mp .. "pull", "walk pull", controlspec.new(0, 1, "lin", 0.01, 0.2), function(v)
        engine["m" .. m .. "_pull"](r, v)
        K.dirty()
      end)
      for d = 1, #C.DESTS do
        add_control(r, mp .. "a" .. d, "-> " .. C.DESTS[d], controlspec.new(-1, 1, "lin", 0.01, 0), function(v)
          engine.mod_amt(r, m, d, v)
          K.dirty()
        end)
      end
    end
  end

  params:add_option("buffrice_saw_mode", "saw mode", {"bipolar", "unipolar"}, 1)
  params:set_action("buffrice_saw_mode", function(v)
    for r = 1, C.NUM_RICE do engine.saw_uni(r, v - 1) end
  end)
end

-- send everything to the engine (call after create, and after installing the persist hooks)
function M.finish()
  K.quietly(params.bang, params)
  engine.fx_rescan(0)                            -- (re)look for the fx mod's send buses
  S.booted = true
  for r = 1, C.NUM_RICE do
    K.send_env(r, 1)
    K.send_env(r, 2)
  end
end

-- ---- drawn envelopes ride along with PSETs --------------------------------------------------------
local function valid_curve(c)
  if type(c) ~= "table" or #c < C.MIN_PTS or #c > C.MAX_PTS then return false end
  for _, p in ipairs(c) do
    if type(p) ~= "table" or type(p[1]) ~= "number" or type(p[2]) ~= "number" then return false end
  end
  return true
end
M.valid_curve = valid_curve

local function env_file(filename) return filename .. ".buffrice-env" end

function M.install_persist()
  params.action_write = function(filename, name, number)
    pcall(function() tab.save(S.env, env_file(filename)) end)
  end
  params.action_read = function(filename, silent, number)
    local ok, t = pcall(function() return tab.load(env_file(filename)) end)
    if ok and type(t) == "table" then
      for r = 1, C.NUM_RICE do
        if t[r] and valid_curve(t[r].A) and valid_curve(t[r].B) then
          S.env[r] = {A = K.copy_curve(t[r].A), B = K.copy_curve(t[r].B)}
          S.env_sel[r] = 1
          K.send_env(r, 1)
          K.send_env(r, 2)
        end
      end
      K.dirty()
    end
  end
end

return M
