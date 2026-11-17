-- widgets.lua -- small drawing helpers shared by the norns screen pages.
local B = ...
local W = {}

W.ROWS = 5                              -- rows visible in a scrolling list

function W.fmt_param(p, v)
  return string.format(p.fmt or "%.2f", v)
end

-- the dim hint line at the bottom of the screen
function W.hint(txt)
  screen.level(3)
  screen.move(0, 63)
  screen.text(txt)
end

-- a scrolling list: row idx shows name_fn(idx) on the left and value_fn(idx) on the right
function W.draw_rows(count, top, sel, name_fn, value_fn)
  for i = 0, W.ROWS - 1 do
    local idx = top + i
    if idx <= count then
      local y = 20 + i * 9
      screen.level(idx == sel and 15 or 4)
      screen.move(0, y)
      screen.text((idx == sel and "> " or "  ") .. name_fn(idx))
      screen.move(127, y)
      screen.text_right(value_fn(idx))
    end
  end
end

return W
