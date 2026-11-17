-- layer GRAINS (mock-up #2 #3 #4 #5 #7): the rice grains themselves.
--   #2 #3  SIZE = pitch: slow playback (1/2, 1/4 speed) is a BIG grain, fast (2x, 4x) is small
--   #4     BRIGHTNESS = the drawn envelope (x the rice's level; dim when muted)
--   #5     WOBBLE = live pitch warble: the grain rides up / down with the modulated cents
--   #7     GHOST = a skipped grain, drawn dithered and dim
--   also: a comet tail shows speed and direction; the loop-fade crossfade shows as two grains trading brightness.
-- Each effect has a switch in OPTIONS at the top of pages/rice.lua.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local L = {}

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function L.draw(ctx)
  local o = ctx.opts
  for r = 1, C.NUM_RICE do
    local l = M.lanes[r]
    for vi = 1, 2 do
      local v = l.v[vi]
      if v.playing then
        local row = G.row_y(r, vi)
        local br = o.brightness_by_envelope and M.brightness(l, v) or (l.level * l.dim)
        local lev = 15 * clamp((br ^ 0.7) * 1.1, 0, 1)
        local size = o.size_by_pitch and v.size or 1.6
        local function wob(cents) return o.wobble and clamp(cents / 200 * 3.0, -3, 3) or 0 end   -- pitch up = up the screen
        local cy = row - wob(l.cents)
        local cx = G.pos_x(v.pos)
        local move = v.dir * (v.rev and -1 or 1)                  -- which way the grain is travelling along x
        local tail = (math.abs(v.spd0) < 1.5) and 1 or 2

        -- comet trail (older positions, fainter)
        if o.trails and not v.skipped then
          local n = #v.tp
          local fast = math.min(1, math.abs(v.spd0) ^ 0.5)
          for k = 1, n - 1 do
            local i = n - k
            G.px(G.pos_x(v.tp[i]), row - wob(v.tc[i]), lev * (0.72 ^ k) * 0.8 * fast)
          end
        end

        if v.skipped then
          if o.ghosts then G.sprite(cx, cy, size, v.angle, math.max(3, lev * 0.45), true, move, 0) end
        elseif o.crossfade and v.g > 0 then
          G.sprite(cx, cy, size, v.angle, lev * math.cos(v.g * 1.5708), false, move, tail)
          G.sprite(G.pos_x(v.pos2), cy, size, v.angle, lev * math.sin(v.g * 1.5708), false, move, tail)
        else
          G.sprite(cx, cy, size, v.angle, lev, false, move, tail)
        end
      end
    end
  end
end

return L
