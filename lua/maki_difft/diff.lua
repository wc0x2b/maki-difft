-- Runs `git diff` with difft (difftastic) as the external diff tool.

local M = {}

--- The two layouts of difft, the values of DFT_DISPLAY.
M.Display = {
  SIDE_BY_SIDE = "side-by-side",
  INLINE = "inline",
}

-- difft can take some seconds on a large diff.
local TIMEOUT_MS = 60000

--- Returns the lines of `git diff` in `cwd`, drawn by difft for `width`
--- columns in the layout `display`, or nil and an error text.
function M.run(cwd, width, display)
  local lines = {}
  local id, start_err = maki.fn.jobstart(
    { "git", "--no-optional-locks", "-c", "diff.external=difft", "diff" },
    {
      cwd = cwd,
      env = { DFT_COLOR = "always", DFT_WIDTH = tostring(width), DFT_DISPLAY = display },
      on_stdout = function(_, line)
        lines[#lines + 1] = line
      end,
    }
  )
  if not id then
    return nil, tostring(start_err)
  end
  local result, wait_err = maki.fn.jobwait(id, TIMEOUT_MS)
  if not result then
    return nil, tostring(wait_err)
  end
  if result.exit_code ~= 0 then
    local first = (result.stderr or ""):match("[^\n]+")
    return nil, first or ("git exited with code " .. tostring(result.exit_code))
  end
  return lines
end

return M
