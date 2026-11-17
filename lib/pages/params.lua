-- pages/params.lua -- the PARAMS page: a scrolling list of one rice's controls.
--   E2 pick a row      E3 change value (K1 held = fine)
--   K2 previous factory preset      K3 next factory preset
-- The top rows are that buffer's own master strip (input, level, in gain, pan, mute, solo, freeze);
-- below them are the grain controls. The list itself is C.PARAMS in config.lua.
local B = ...
local C, S, K, W = B.cfg, B.s, B.core, B.widgets
local P = {}

function P.title() return "PARAMS" end

function P.enc(n, d)
  if n == 2 then
    S.row = util.clamp(S.row + d, 1, #C.PARAMS)
  elseif n == 3 then
    local p = C.PARAMS[S.row]
    local id = K.pid(S.rice, p.id)
    if p.opt then
      params:delta(id, d)                          -- option: one choice per click
    else
      local step = p.step * (S.alt and 1 or 4)
      params:set(id, util.clamp(params:get(id) + d * step, p.min, p.max))
    end
  end
end

function P.key(n)
  if n == 2 then K.step_preset(S.rice, -1)
  elseif n == 3 then K.step_preset(S.rice, 1) end
end

function P.draw()
  local top = util.clamp(S.row - 2, 1, #C.PARAMS - W.ROWS + 1)
  W.draw_rows(#C.PARAMS, top, S.row,
    function(i) return C.PARAMS[i].name end,
    function(i)
      local p = C.PARAMS[i]
      if p.opt then return params:string(K.pid(S.rice, p.id)) end
      return W.fmt_param(p, params:get(K.pid(S.rice, p.id)))
    end)
  local pn = S.preset_i[S.rice] > 0 and C.PRESETS[S.preset_i[S.rice]].name or "-"
  W.hint("K2/K3: " .. pn:sub(1, 16))
end

return P
