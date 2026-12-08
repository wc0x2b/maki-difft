-- Scrolls a list of lines in a window of a fixed height. maki scrolls only
-- the chat transcript, so a float shows one page at a time.
--
-- This module has no dependency on the `maki` global, so plain LuaJIT can
-- run its tests.

local M = {}

--- The keys that scroll, and how far: a number of lines, "page", "half",
--- "top" or "bottom". A negative distance scrolls up.
M.KEYS = {
  ["j"] = 1, ["<Down>"] = 1,
  ["k"] = -1, ["<Up>"] = -1,
  ["<C-d>"] = "half", ["<C-u>"] = "-half",
  ["<Space>"] = "page", ["<PageDown>"] = "page", ["<C-f>"] = "page",
  ["<PageUp>"] = "-page", ["<C-b>"] = "-page",
  ["g"] = "top", ["<Home>"] = "top",
  ["G"] = "bottom", ["<End>"] = "bottom",
}

--- The keys that close the window.
M.CLOSE_KEYS = { ["q"] = true, ["<Esc>"] = true }

--- Returns the first line to show, so that the page is full when there are
--- enough lines. `top` is 1 for the first line.
function M.clamp(top, total, height)
  local last_top = math.max(1, total - height + 1)
  return math.max(1, math.min(top, last_top))
end

--- Returns the new first line after a move of `step`: a number of lines,
--- or one of the names in KEYS.
function M.move(top, step, total, height)
  if step == "top" then
    return 1
  elseif step == "bottom" then
    return M.clamp(total, total, height)
  end
  local page = math.max(1, height)
  local half = math.max(1, math.floor(page / 2))
  local distance = ({ page = page, ["-page"] = -page, half = half, ["-half"] = -half })[step]
  return M.clamp(top + (distance or step), total, height)
end

--- Returns the new first line after `key`, or nil when `key` does not scroll.
function M.scroll(top, key, total, height)
  local step = M.KEYS[key]
  if step == nil then
    return nil
  end
  return M.move(top, step, total, height)
end

--- Returns the lines from `top` that fit in `height`.
function M.page(lines, top, height)
  local shown = {}
  for i = top, math.min(#lines, top + height - 1) do
    shown[#shown + 1] = lines[i]
  end
  return shown
end

--- Returns the position text for the window title, for example "41-80 of 200".
function M.position(top, total, height)
  if total == 0 then
    return "0 of 0"
  end
  return string.format("%d-%d of %d", top, math.min(total, top + height - 1), total)
end

return M
