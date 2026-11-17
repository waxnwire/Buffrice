-- pages/speed.lua -- the SPEED page: the ratio bar graph (coarse speed) and the fine warble amount.
--   E2 pick a ratio bar (the last slot is "fine")
--   E3 change that bar's weight (or the fine warble amount)
--   K2 previous ratio set      K3 next ratio set
-- Bar height = weight; weights are normalised, so the percentage shown is the chance of that
-- ratio per grain. "fine" is how much modulator 1 warbles the speed (full scale = 200 cents).
local B = ...
local C, S, K, W = B.cfg, B.s, B.core, B.widgets
local P = {}

function P.title() return "SPEED " .. K.cur_set(S.rice).name end

function P.enc(n, d)
  local n_slots = #K.cur_set(S.rice).r
  if n == 2 then
    S.spd_sel[S.rice] = util.clamp(S.spd_sel[S.rice] + d, 1, n_slots + 1)
  elseif n == 3 then
    local sel = util.clamp(S.spd_sel[S.rice], 1, n_slots + 1)
    if sel <= n_slots then
      local id = K.wid(S.rice, sel)
      local step = S.alt and 0.01 or 0.05
      params:set(id, util.clamp(params:get(id) + d * step, 0, 1))
    else
      local id = K.pid(S.rice, "m1_a1")
      local step = S.alt and 0.005 or 0.02
      params:set(id, util.clamp(params:get(id) + d * step, -1, 1))
    end
  end
end

function P.key(n)
  if n == 2 then K.step_set(S.rice, -1)
  elseif n == 3 then K.step_set(S.rice, 1) end
end

function P.draw()
  local r = S.rice
  local set = K.cur_set(r)
  local n = #set.r
  local sel = util.clamp(S.spd_sel[r], 1, n + 1)
  local ws, total = {}, 0
  for k = 1, n do
    ws[k] = params:get(K.wid(r, k))
    total = total + ws[k]
  end
  local bw = math.floor(124 / n)
  local x0 = math.floor((128 - bw * n) / 2)
  for k = 1, n do
    local x = x0 + (k - 1) * bw
    local h = math.max(math.floor(ws[k] * 22 + 0.5), 1)
    screen.level(sel == k and 15 or 5)
    screen.rect(x + 1, 38 - h, bw - 2, h)
    screen.fill()
    screen.level(sel == k and 15 or 3)
    screen.move(x + bw / 2, 46)
    screen.text_center(set.l[k])
  end
  screen.level(15)
  screen.move(0, 55)
  local ct = params:get(K.pid(r, "m1_a1")) * 200
  if sel <= n then
    local pct = (total > 0) and (ws[sel] / total * 100) or 0
    screen.text(set.d[sel] .. "  " .. string.format("%.0f%%", pct))
    screen.level(4)
    screen.move(127, 55)
    screen.text_right(string.format("fine %.0fct", ct))
  else
    screen.text(string.format("fine +/-%.0f ct", math.abs(ct)))
    screen.move(127, 55)
    screen.text_right("m1 " .. params:string(K.pid(r, "m1_shape")))
  end
  W.hint("K2/K3: ratio set")
end

return P
