-- layer TOAST (mock-up #12): the last grid / MIDI action, in a small box at the bottom right for ~1.5 s.
-- What sets it: grid PERFORM pads ("R1 CUT", "ALL FREEZE ON"), snapshot store / recall ("SNAP R1 S3",
-- "SCENE 5"), and parameters changed from OUTSIDE the norns UI, i.e. a MIDI controller ("R2 WIN START 0.32").
-- It fades out over its last few frames.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G = B.load("viz/gfx")
local L = {}

function L.draw(ctx)
  local t = S.toast
  if not t or S.frame >= t.expire then return end
  local fade = math.min(1, (t.expire - S.frame) / 8)
  local w = G.text_width(t.text) + 4
  local x, y = 128 - w - 2, 53
  G.mask(x, y, x + w, y + 8)
  local lb, lt = 12 * fade, 15 * fade
  for xx = x, x + w do G.px(xx, y, lb); G.px(xx, y + 8, lb) end
  for yy = y, y + 8 do G.px(x, yy, lb); G.px(x + w, yy, lb) end
  G.text(x + 3, y + 2, t.text, lt)
end

return L
