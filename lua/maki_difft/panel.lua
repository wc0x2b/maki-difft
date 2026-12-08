-- Docks a panel beside the chat that shows the files that git reports as
-- changed, and below them `git diff` drawn by difft in one column. The panel
-- is a percent of the terminal width, so it grows with the terminal.
--
-- The panel does not take the focus, so the chat input keeps the keys. It
-- claims only Alt+Up, Alt+Down, Alt+PageUp and Alt+PageDown, which maki does
-- not use, and scrolls with them.
--
-- git runs when a turn ends, when a tool starts, when the session status or
-- directory changes, and when the panel gets a new size. difft runs only when
-- the plain diff or the width changed since the last run.

local ansi = require("maki_difft.ansi")
local diff = require("maki_difft.diff")
local layout = require("maki_difft.layout")
local pager = require("maki_difft.pager")

local M = {}

local SCROLL_KEYS = {
  ["<M-Down>"] = 1,
  ["<M-Up>"] = -1,
  ["<M-PageDown>"] = "page",
  ["<M-PageUp>"] = "-page",
}
-- maki sends no resize event to a plugin, so the panel checks the size.
local RESIZE_POLL_MS = 1000
local GIT_TIMEOUT_MS = 10000

--- What the user asked for with /sidebar.
M.Toggle = {
  AUTO = "auto", -- show when the chat keeps min_chat columns
  HIDDEN = "hidden",
}

local opts
local state = {
  toggle = M.Toggle.AUTO,
  win = nil,
  buf = nil,
  session = nil,
  width = 0,
  rows = 0,
  top = 1,
  lines = {},
  -- The plain diff, the content width and the cwd of the last difft run.
  diff_key = nil,
  diff_lines = {},
  running = false,
  again = false,
}

local function measure(text)
  return maki.ui.display_width(text)
end

local function cut(text, cells)
  return maki.ui.truncate_text(text, cells).head
end

-- Returns the output of a git command, or nil and the first line of its
-- error.
local function git(cwd, args)
  local out = {}
  local cmd = { "git", "--no-optional-locks" }
  for _, arg in ipairs(args) do
    cmd[#cmd + 1] = arg
  end
  local id, err = maki.fn.jobstart(cmd, {
    cwd = cwd,
    on_stdout = function(_, line)
      out[#out + 1] = line
    end,
  })
  if not id then
    return nil, tostring(err)
  end
  local result, wait_err = maki.fn.jobwait(id, GIT_TIMEOUT_MS)
  if not result then
    return nil, tostring(wait_err)
  end
  if result.exit_code ~= 0 then
    return nil, (result.stderr or ""):match("[^\n]+") or ("git exited with code " .. tostring(result.exit_code))
  end
  return table.concat(out, "\n")
end

-- Reads git, and returns the model for layout.lines.
local function read_model(cwd, content_width)
  local status, status_err = git(cwd, { "status", "--porcelain", "-z" })
  if not status then
    return { files = {}, diff = {}, error = status_err }
  end
  local model = { files = layout.parse_status(status), diff = {} }
  local plain, plain_err = git(cwd, { "diff", "--no-ext-diff" })
  if not plain then
    model.error = plain_err
    return model
  end
  local key = table.concat({ cwd, tostring(content_width), plain }, "\0")
  if key ~= state.diff_key then
    local raw, err = diff.run(cwd, content_width, diff.Display.INLINE)
    if not raw then
      model.error = err
      return model
    end
    local lines = {}
    for i, line in ipairs(raw) do
      lines[i] = ansi.spans(line)
    end
    state.diff_key, state.diff_lines = key, lines
  end
  model.diff = state.diff_lines
  return model
end

-- A margin of one column on the chat side.
local function content_width()
  return state.width - 1
end

local function paint()
  state.top = pager.clamp(state.top, #state.lines, state.rows)
  local out = {}
  for i, line in ipairs(pager.page(state.lines, state.top, state.rows)) do
    -- A row with no cells makes the split shrink, so give it a space.
    local row = { { " " } }
    for _, span in ipairs(line) do
      row[#row + 1] = span
    end
    out[i] = row
  end
  state.buf:set_lines(out)
end

local function scroll(step)
  local top = pager.move(state.top, step, #state.lines, state.rows)
  if top ~= state.top then
    state.top = top
    paint()
  end
end

local render

-- Reads the claimed keys and the size of one window until it closes.
local function listen(win)
  maki.async.spawn(function()
    while true do
      local ev = win:recv()
      if not ev or ev.type == "close" or win ~= state.win then
        return
      end
      if ev.type == "key" and SCROLL_KEYS[ev.key] then
        scroll(SCROLL_KEYS[ev.key])
      elseif ev.type == "resize" and ev.height ~= state.rows then
        state.rows = ev.height
        paint()
      end
    end
  end)
end

local function open(session, shown)
  if state.win then
    state.win:close()
  end
  state.win, state.buf, state.session, state.top = nil, nil, session, 1
  if not session then
    return
  end
  state.buf = maki.ui.buf({ scratch = true })
  state.win = maki.ui.open_win(state.buf, {
    split = "right",
    width = state.width,
    border = "none",
    focus = false,
    visible = shown,
    session = session,
    keys = { "<M-Down>", "<M-Up>", "<M-PageDown>", "<M-PageUp>" },
  })
  listen(state.win)
end

local function draw()
  local session = maki.session.current()
  local size = maki.ui.terminal_size()
  local width = layout.panel_width(size.cols, opts.width_percent)
  local want = state.toggle == M.Toggle.AUTO and layout.fits(size.cols, width, opts.min_chat)
  if width ~= state.width then
    state.width = width
    if state.win then
      state.win:set_config({ width = width })
    end
  end
  if not state.win or not state.win:is_open() or session ~= state.session then
    open(session, want)
  end
  if not state.win then
    return
  end
  if want then
    -- maki draws its status bar on the bottom row, under the split.
    state.rows = state.rows > 0 and state.rows or size.rows - 1
    local cwd = maki.session.read().cwd
    local model = read_model(cwd, content_width())
    state.lines = layout.lines(model, math.huge, content_width(), measure, cut)
    paint()
  end
  if want ~= state.win:is_visible() then
    if want then
      state.win:show()
    else
      state.win:hide()
    end
  end
end

-- git yields while it runs, so a second event can come in. It runs the
-- draw again after the first one, so the newest state shows.
render = function()
  if state.running then
    state.again = true
    return
  end
  state.running = true
  repeat
    state.again = false
    local ok, err = pcall(draw)
    if not ok then
      maki.log.warn("maki-difft: " .. tostring(err))
    end
  until not state.again
  state.running = false
end

--- Registers the panel, its events and the `/sidebar` command.
function M.register(options)
  opts = options
  maki.api.create_autocmd({
    "TurnEnd",
    "TurnError",
    "ToolStart",
    "SessionStatusChanged",
    "SessionFocusChanged",
    "SessionCwdChanged",
  }, {
    callback = function()
      render()
    end,
  })

  maki.api.register_command({
    name = "/sidebar",
    description = "Show or hide the diff panel",
    handler = function()
      local shown = state.win ~= nil and state.win:is_visible()
      state.toggle = shown and M.Toggle.HIDDEN or M.Toggle.AUTO
      render()
      if state.toggle == M.Toggle.AUTO and not (state.win and state.win:is_visible()) then
        local size = maki.ui.terminal_size()
        maki.ui.flash(string.format("maki-difft: the panel needs %d terminal columns",
          layout.panel_width(size.cols, opts.width_percent) + opts.min_chat))
      end
    end,
  })

  -- A buffer cannot be made at the top level of a plugin, so the first
  -- draw runs in a task.
  maki.async.spawn(function()
    render()
    local last = maki.ui.terminal_size()
    while true do
      maki.async.sleep(RESIZE_POLL_MS)
      local size = maki.ui.terminal_size()
      if size.cols ~= last.cols or size.rows ~= last.rows then
        last = size
        render()
      end
    end
  end)
end

M.state = state

return M
