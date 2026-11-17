-- pages/mod.lua -- the MOD page: two modulators per rice and where they are routed.
--   E2 pick a row      E3 change value (K1 held = fine)
--   K2 edit modulator 1      K3 edit modulator 2
-- Rows: shape, sync, rate (or beat division), walk step, walk pull, then one amount (-1..1) per
-- destination in C.DESTS. The scaling of each destination is documented in Engine_BuffRice.sc.
local B = ...
local C, S, K, W = B.cfg, B.s, B.core, B.widgets
local P = {}

function P.title()
  return "MOD " .. S.mod_sel .. " " .. params:string(K.pid(S.rice, "m" .. S.mod_sel .. "_shape"))
end

local function synced(r, m)
  return params:get(K.pid(r, "m" .. m .. "_sync")) == 2
end

-- param id behind a row
local function row_id(r, m, k)
  local mp = "m" .. m .. "_"
  if k == 1 then return K.pid(r, mp .. "shape")
  elseif k == 2 then return K.pid(r, mp .. "sync")
  elseif k == 3 then return K.pid(r, mp .. (synced(r, m) and "div" or "rate"))
  elseif k == 4 then return K.pid(r, mp .. "step")
  elseif k == 5 then return K.pid(r, mp .. "pull")
  end
  return K.pid(r, mp .. "a" .. (k - 5))
end

local function row_name(r, m, k)
  if k == 3 then return synced(r, m) and "div beats" or "rate" end
  if k <= 5 then return C.MOD_NAMES[k] end
  return "-> " .. C.DESTS[k - 5]
end

local function row_value(r, m, k)
  local id = row_id(r, m, k)
  if k <= 3 then return params:string(id) end
  if k <= 5 then return string.format("%.2f", params:get(id)) end
  return string.format("%+.2f", params:get(id))
end

function P.enc(n, d)
  if n == 2 then
    S.mod_row = util.clamp(S.mod_row + d, 1, C.NMODROWS)
  elseif n == 3 then
    local id = row_id(S.rice, S.mod_sel, S.mod_row)
    local is_opt = (S.mod_row <= 2) or (S.mod_row == 3 and synced(S.rice, S.mod_sel))
    if is_opt then
      params:delta(id, d)
    else
      params:delta(id, d * (S.alt and 1 or 4))
    end
  end
end

function P.key(n)
  if n == 2 then S.mod_sel = 1
  elseif n == 3 then S.mod_sel = 2 end
end

function P.draw()
  local top = util.clamp(S.mod_row - 2, 1, C.NMODROWS - W.ROWS + 1)
  W.draw_rows(C.NMODROWS, top, S.mod_row,
    function(i) return row_name(S.rice, S.mod_sel, i) end,
    function(i) return row_value(S.rice, S.mod_sel, i) end)
  W.hint("K2: mod 1   K3: mod 2")
end

return P
