-- A scroll bar drawn in cells, as the strip at the right edge of a window
-- (lua/taka/overview.lua) draws one: its colours and where its thumb is.
local M = {}

local bit = require("bit")

-- A colour, as 0xrrggbb, `amount` of `top` over `under`.
function M.blend(top, under, amount)
  local out = 0
  for shift = 0, 16, 8 do
    local a, b = bit.band(bit.rshift(top, shift), 255), bit.band(bit.rshift(under, shift), 255)
    out = out + bit.lshift(math.floor(a * amount + b * (1 - amount) + 0.5), shift)
  end
  return out
end

-- The relative luminance of a colour, as WCAG reckons it.
local function luminance(colour)
  local function linear(c)
    c = c / 255
    return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
  end
  return 0.2126 * linear(bit.band(bit.rshift(colour, 16), 255))
    + 0.7152 * linear(bit.band(bit.rshift(colour, 8), 255))
    + 0.0722 * linear(bit.band(colour, 255))
end

-- The colours of the bar, from the background of the text, so that a light
-- scheme and a dark one each get a bar: the rail, a shade off the background
-- and quieter than the borders of the windows, and the thumb, the grey
-- nearest the rail that still stands 1.8:1 from it. The rail is kept faint
-- and the thumb, a quiet grey rather than a colour, gives the contrast that
-- finds the bar. Returns the rail, the thumb and the background.
function M.colours()
  local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  local dark = vim.o.background == "dark"
  local background = normal.bg or (dark and 0x202020 or 0xffffff)
  local rail = M.blend(dark and 0xffffff or 0x000000, background, 0.02)
  local under = luminance(rail)
  local best, distance = 128, math.huge
  for value = 0, 255 do
    local light = luminance(value * 0x010101)
    local contrast = (math.max(light, under) + 0.05) / (math.min(light, under) + 0.05)
    if contrast >= 1.8 and math.abs(light - under) < distance then
      best, distance = value, math.abs(light - under)
    end
  end
  return rail, best * 0x010101, background
end

-- The thumb of a bar `height` cells tall over `total` lines, the first shown
-- `top`: its first row (from 0) and its size in rows. The size goes by the
-- share of the lines a window as tall holds, not by the lines left below the
-- top, so it does not shrink at the end of the file; it is 2 rows at least,
-- 1 in a window of one row, and the whole bar at most. At the end of the
-- file it rests at the foot of the bar.
function M.thumb(height, total, top)
  height, total = math.max(1, height), math.max(1, total)
  local size = math.min(height, math.max(2, math.floor(height * math.min(height, total) / total + 0.5)))
  local range = math.max(0, total - height)
  local progress = range > 0 and math.max(0, math.min(1, (top - 1) / range)) or 0
  return math.floor(progress * (height - size) + 0.5), size
end

return M
