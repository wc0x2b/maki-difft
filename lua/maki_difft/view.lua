-- Gives the `/diff` command, which shows `git diff` of the session directory
-- in a float, with difft (difftastic) as the diff tool. difft compares the
-- syntax trees of each file, so a moved or reformatted line does not show as
-- a change.
--
-- git runs difft with DFT_WIDTH set to the width of the float, so difft fits
-- its two columns to the float. When the float gets a new width, the command
-- runs git again.

local ansi = require("maki_difft.ansi")
local diff = require("maki_difft.diff")
local pager = require("maki_difft.pager")

local M = {}

local TITLE = "git diff (difft)"
local FOOTER = { { "j/k", "line" }, { "Space/PgUp", "page" }, { "g/G", "ends" }, { "q", "close" } }

local function styled(raw)
  local lines = {}
  for i, line in ipairs(raw) do
    lines[i] = ansi.spans(line)
  end
  return lines
end

local function show(cwd)
  local buf = maki.ui.buf({ scratch = true })
  buf:line("Running git diff...")
  local win = maki.ui.open_win(buf, {
    title = TITLE,
    width = "90%",
    height = "90%",
    footer = FOOTER,
  })
  local width, height = win.width, win.height
  local lines, top

  local function load()
    local raw, err = diff.run(cwd, width, diff.Display.SIDE_BY_SIDE)
    if not raw then
      return "diff: " .. err
    end
    if #raw == 0 then
      return "diff: no changes in tracked files"
    end
    -- A new width keeps the line at the top, and clamp keeps it in range.
    lines, top = styled(raw), top or 1
  end

  local function draw()
    top = pager.clamp(top, #lines, height)
    buf:set_lines(pager.page(lines, top, height))
    win:set_config({ title = TITLE .. "  " .. pager.position(top, #lines, height) })
  end

  local problem = load()
  if problem then
    win:close()
    maki.ui.flash(problem)
    return
  end
  draw()

  while true do
    local ev = win:recv()
    if not ev or ev.type == "close" then
      break
    end
    if ev.type == "key" then
      if pager.CLOSE_KEYS[ev.key] then
        break
      end
      local new_top = pager.scroll(top, ev.key, #lines, height)
      if new_top and new_top ~= top then
        top = new_top
        draw()
      end
    elseif ev.type == "resize" and (ev.width ~= width or ev.height ~= height) then
      local new_width = ev.width ~= width
      width, height = ev.width, ev.height
      problem = new_width and load()
      if problem then
        maki.ui.flash(problem)
        break
      end
      draw()
    end
  end
  win:close()
end

--- Registers the `/diff` command.
function M.register()
  maki.api.register_command({
    name = "/diff",
    description = "Show git diff with difft",
    handler = function()
      show(maki.session.read().cwd)
    end,
  })
end

return M
