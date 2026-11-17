-- pages/master.lua -- the MASTER page: a simple mixer (position 1 on the E1 walk).
-- 5 vertical faders (rices 1-4 and the master), level 0..2 with a tick at unity (1.0).
--   E2 pick a fader     E3 change its level
--   K2 cycle that rice's input LR > L > R (K1+K2 = backwards)
--   K3 mute that rice   K1+K3 solo that rice
local B = ...
local C, S, K, W = B.cfg, B.s, B.core, B.widgets
local P = {}

P.full_header = true          -- this page draws its own header

local FADER_TOP, FADER_BOT = 14, 40

function P.enc(n, d)
  if n == 2 then
    S.mix_sel = util.clamp(S.mix_sel + d, 1, C.NUM_RICE + 1)
  elseif n == 3 then
    local id = (S.mix_sel <= C.NUM_RICE) and K.pid(S.mix_sel, "out_gain") or "buffrice_master"
    local step = S.alt and 0.01 or 0.05
    params:set(id, util.clamp(params:get(id) + d * step, 0, 2))
  end
end

function P.key(n)
  if n == 2 then
    K.cycle_input(S.mix_sel, S.alt and -1 or 1)
  elseif n == 3 then
    if S.mix_sel <= C.NUM_RICE then
      K.toggle_param(K.pid(S.mix_sel, S.alt and "solo" or "mute"))
    end
  end
end

function P.draw()
  screen.level(15)
  screen.move(0, 10)
  screen.text("MASTER")
  screen.move(127, 10)
  if S.mix_sel <= C.NUM_RICE then
    screen.text_right(string.format("r%d %.2f %s", S.mix_sel, params:get(K.pid(S.mix_sel, "out_gain")),
      params:string(K.pid(S.mix_sel, "in_sel"))))
  else
    screen.text_right(string.format("master %.2f", params:get("buffrice_master")))
  end

  local unity_y = FADER_BOT - (FADER_BOT - FADER_TOP) / 2
  for c = 1, C.NUM_RICE + 1 do
    local cx = 15 + (c - 1) * 25
    local is_master = (c == C.NUM_RICE + 1)
    local sel = (c == S.mix_sel)
    local gain = is_master and params:get("buffrice_master") or params:get(K.pid(c, "out_gain"))
    local muted = (not is_master) and K.eff_mute(c)
    local h = math.max(math.floor(gain / 2 * (FADER_BOT - FADER_TOP) + 0.5), 1)

    -- fader: filled bar, or an empty outline when the rice is silent (muted / not soloed)
    if muted then
      screen.level(sel and 8 or 4)
      screen.rect(cx - 3, FADER_BOT - h, 7, h)
      screen.stroke()
    else
      screen.level(sel and 15 or 8)
      screen.rect(cx - 3, FADER_BOT - h, 7, h)
      screen.fill()
    end
    -- tick marks either side of the bar at unity gain
    screen.level(6)
    screen.move(cx - 8, unity_y)
    screen.line(cx - 5, unity_y)
    screen.move(cx + 5, unity_y)
    screen.line(cx + 8, unity_y)
    screen.stroke()

    -- label: "1 LR" / "2 L" / "3 R" / "MST"
    screen.level(sel and 15 or 4)
    screen.move(cx, 47)
    if is_master then
      screen.text_center("MST")
    else
      screen.text_center(c .. " " .. C.IN_LABELS[params:get(K.pid(c, "in_sel"))])
    end

    -- flags: M = muted, S = soloed, F = frozen (not recording)
    if not is_master then
      local flags = ""
      if params:get(K.pid(c, "mute")) == 2 then flags = flags .. "M" end
      if params:get(K.pid(c, "solo")) == 2 then flags = flags .. "S" end
      if params:get(K.pid(c, "freeze")) == 2 then flags = flags .. "F" end
      if flags ~= "" then
        screen.level(15)
        screen.move(cx, 55)
        screen.text_center(flags)
      end
    end
  end
  W.hint("K2:in K3:mute K1+K3:solo")
end

return P
