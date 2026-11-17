-- layer METER (mock-up #11): two thin bars along the top edge = the real output level, left and right.
-- Uses the norns system meters (polls amp_out_l / amp_out_r), which are started only while the RICE page
-- is on screen. If those polls are unavailable it falls back to a level estimated from the grains.
-- Scale: 48 dB range across 120 px; ticks at -12 dB and -6 dB; a peak mark holds for ~0.7 s.
local B = ...
local C, S, K = B.cfg, B.s, B.core
local G, M = B.load("viz/gfx"), B.load("viz/model")
local L = {}

local polls = {}
local amp = {0, 0}                 -- latest linear amplitude per channel (0..1)
local last_poll_frame = -1000
local shown = {0, 0}               -- smoothed bar (0..1)
local peak = {0, 0}
local peak_hold = {0, 0}

local function to_frac(a)
  if a > 1.5 then a = a / 100 end                              -- some versions report a percentage
  local db = 20 * math.log(math.max(a, 1e-5), 10)
  return math.max(0, math.min(1, (db + 48) / 48))
end

function L.enter()
  if #polls > 0 then return end
  for ch, name in ipairs({"amp_out_l", "amp_out_r"}) do
    pcall(function()
      local p = poll.set(name)
      p.time = 1 / 30
      p.callback = function(v)
        amp[ch] = v
        last_poll_frame = S.frame
      end
      p:start()
      polls[#polls + 1] = p
    end)
  end
end

function L.leave()
  for _, p in ipairs(polls) do pcall(function() p:stop() end) end
  polls = {}
end

function L.draw(ctx)
  local have_poll = (S.frame - last_poll_frame) < 30
  for ch = 1, 2 do
    local target
    if have_poll then target = to_frac(amp[ch]) else target = 1 - math.exp(-M.level * 0.5) end     -- soft curve: never pins
    shown[ch] = (target > shown[ch]) and target or (shown[ch] * 0.85 + target * 0.15)   -- fast attack, slow release
    if shown[ch] >= peak[ch] then peak[ch] = shown[ch]; peak_hold[ch] = 20
    elseif peak_hold[ch] > 0 then peak_hold[ch] = peak_hold[ch] - 1
    else peak[ch] = math.max(shown[ch], peak[ch] - 0.02) end
    local w = math.floor(shown[ch] * 120 + 0.5)
    for x = 0, w - 1 do G.px(x, ch - 1, (x < w - 1) and 11 or 15) end
    G.px(math.floor(peak[ch] * 120), ch - 1, 15)
    G.px(90, ch - 1, 3)
    G.px(105, ch - 1, 3)
  end
end

return L
