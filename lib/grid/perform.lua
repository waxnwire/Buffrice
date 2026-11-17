-- grid/perform.lua -- PERFORM page: hold-to-glitch pads (the Oval end of the loop-fade dial).
--   Columns 1-4 = rice 1-4.   Column 6 = ALL rices at once.
--   Rows (the same action on every column):
--     1 FREEZE    toggle  stop recording; the buffers keep looping what they last captured
--     2 CUT       hold    loop fade -> 0: a hard cut at every repeat of the window
--     3 SCATTER   hold    window start / end jitter up (by the intensity)
--     4 SKIP      hold    skip probability up (by the intensity): dropouts
--     5 REVERSE   hold    play the window backwards
--     6 DOUBLE    hold    speed x2
--     7 HALF      hold    speed x0.5
--     8 MUTE      toggle  mute / unmute
--   Column 8 = INTENSITY (bar of 8): how strong SCATTER and SKIP are (jitter 0..0.5, skip 0..1).
--   Hold pads send their effect straight to the engine and restore the real param values on
--   release; they never change your params. FREEZE and MUTE toggle the real params (so they show
--   up on the norns screen and are saved). If two holders overlap (a rice pad + ALL), the effect
--   stays on until both are released.
local B = ...
local C, S, K, G = B.cfg, B.s, B.core, B.grid
local P = {}

local ROW = C.PERF                                   -- row numbers, shared with the RICE view (config.lua)
local COL_ALL, COL_INT = 6, 8

local active = S.perf                                -- active[r][row] = number of pads holding it (shared state)

local function targets(x)
  if x >= 1 and x <= C.NUM_RICE then return {x} end
  if x == COL_ALL then
    local t = {}
    for r = 1, C.NUM_RICE do t[r] = r end
    return t
  end
  return nil
end

-- send one rice's effective values (real params + held pads, see K.effective) to the engine
local function refresh(r)
  local e = K.effective(r)
  engine.loop_fade(r, e.loop_fade)
  engine.jit_start(r, e.jit_s)
  engine.jit_end(r, e.jit_e)
  engine.skip(r, e.skip)
  engine.win_speed(r, e.speed)
end

local function is_on(r, row)
  if row == ROW.freeze then return params:get(K.pid(r, "freeze")) == 2 end
  if row == ROW.mute then return params:get(K.pid(r, "mute")) == 2 end
  return active[r][row] > 0
end

function P.draw()
  for row = 1, 8 do
    local all_on = true
    for r = 1, C.NUM_RICE do
      local on = is_on(r, row)
      G.led(r, row, on and 15 or 4)
      all_on = all_on and on
    end
    G.led(COL_ALL, row, all_on and 15 or 4)
  end
  for y = 1, 8 do                                    -- intensity bar, bottom up
    local lvl = 9 - y
    G.led(COL_INT, y, (lvl == S.perf_intensity) and 15 or ((lvl < S.perf_intensity) and 7 or 1))
  end
end

local NAMES = {"FREEZE", "CUT", "SCATTER", "SKIP", "REV", "DBL", "HALF", "MUTE"}
-- text for the toast, e.g. "R1 CUT" or "ALL SKIP"
function P.label(x, y)
  return ((x == COL_ALL) and "ALL" or ("R" .. x)) .. " " .. NAMES[y]
end

function P.key(x, y, z)
  if x == COL_INT then
    if z == 1 then
      S.perf_intensity = 9 - y
      for r = 1, C.NUM_RICE do refresh(r) end        -- re-apply to anything currently held
    end
    return
  end
  local t = targets(x)
  if not t then return end

  if y == ROW.freeze or y == ROW.mute then
    if z ~= 1 then return end
    local id = (y == ROW.freeze) and "freeze" or "mute"
    local all_on = true
    for _, r in ipairs(t) do all_on = all_on and is_on(r, y) end
    for _, r in ipairs(t) do params:set(K.pid(r, id), all_on and 1 or 2) end   -- all on -> off, else on
    K.notify(P.label(x, y) .. (all_on and " OFF" or " ON"))
  else
    if z == 1 then K.notify(P.label(x, y)) end
    for _, r in ipairs(t) do
      if z == 1 then
        active[r][y] = active[r][y] + 1
      else
        active[r][y] = math.max(0, active[r][y] - 1)
      end
      refresh(r)
    end
  end
end

-- leaving the page (or the script): release everything that is held
function P.leave()
  for r = 1, C.NUM_RICE do
    local any = false
    for row = 1, 8 do
      if active[r][row] > 0 then any = true end
      active[r][row] = 0
    end
    if any then refresh(r) end
  end
end

return P
