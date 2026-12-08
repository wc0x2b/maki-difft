-- Tests for the diff panel. Run with `just quick-test`.

package.path = (arg[0]:match("(.*/)") or "./") .. "?.lua;" .. package.path

local th = require("helper")

local case = th.case
local eq = th.eq

local OPTS = { width_percent = 45, min_chat = 80 }

-- Loads the panel with a fake maki. `git` holds the output of each git
-- command: `status`, `plain` and `difft`, a list of lines, or `status_error`.
-- Tasks from maki.async.spawn wait in `fake.tasks` until run_tasks.
local function setup(git)
  local fake = th.fake_maki()
  package.loaded["maki_difft.panel"] = nil
  fake.tasks, fake.wins, fake.flashes, fake.difft_runs = {}, {}, {}, {}
  fake.cols, fake.rows = 160, 30
  maki.api.create_autocmd = function(_, opts)
    fake.event = opts.callback
  end
  maki.session.current = function()
    return "s1"
  end
  maki.session.read = function()
    return { cwd = "/repo" }
  end
  maki.async = {
    spawn = function(fn)
      fake.tasks[#fake.tasks + 1] = fn
    end,
    sleep = function()
      error("stop the poll")
    end,
  }
  maki.fn = {
    jobstart = function(cmd, opts)
      local out, code, stderr = {}, 0, ""
      local args = table.concat(cmd, " ")
      if args:find("diff.external=difft", 1, true) then
        fake.difft_runs[#fake.difft_runs + 1] = opts.env
        out = git.difft
      elseif args:find("status", 1, true) then
        if git.status_error then
          code, stderr = 128, git.status_error
        else
          out = { git.status }
        end
      else
        out = { git.plain }
      end
      return { out = out, opts = opts, code = code, stderr = stderr }
    end,
    jobwait = function(job)
      for _, line in ipairs(job.out) do
        job.opts.on_stdout(1, line)
      end
      return { exit_code = job.code, stderr = job.stderr }
    end,
  }
  maki.ui = {
    terminal_size = function()
      return { cols = fake.cols, rows = fake.rows }
    end,
    display_width = function(text)
      return #text
    end,
    truncate_text = function(text, cells)
      return { head = text:sub(1, cells), tail = text:sub(cells + 1) }
    end,
    flash = function(text)
      fake.flashes[#fake.flashes + 1] = text
    end,
    buf = function()
      local buf = { shown = {} }
      function buf:set_lines(lines)
        self.shown = lines
      end
      return buf
    end,
    open_win = function(buf, opts)
      local win = { buf = buf, opts = opts, visible = opts.visible, open = true,
        events = fake.next_events or {} }
      function win:recv()
        return table.remove(self.events, 1)
      end
      function win:is_open()
        return self.open
      end
      function win:is_visible()
        return self.visible
      end
      function win:show()
        self.visible = true
      end
      function win:hide()
        self.visible = false
      end
      function win:close()
        self.open = false
      end
      function win:set_config(config)
        self.opts.width = config.width or self.opts.width
      end
      fake.wins[#fake.wins + 1] = win
      return win
    end,
  }
  fake.panel = require("maki_difft.panel")
  fake.panel.register(OPTS)
  return fake
end

-- Runs the waiting tasks. The poll task stops at its first sleep.
local function run_tasks(fake)
  while #fake.tasks > 0 do
    pcall(table.remove(fake.tasks, 1))
  end
end

-- The text of each row on screen, without the margin.
local function rows(win)
  local out = {}
  for i, row in ipairs(win.buf.shown) do
    local parts = {}
    for j = 2, #row do
      parts[#parts + 1] = row[j][1]
    end
    out[i] = table.concat(parts)
  end
  return table.concat(out, "|")
end

local function git_output()
  return {
    status = " M a.rs\0?? b.txt\0",
    plain = "diff --git a/a.rs b/a.rs",
    difft = { "a.rs --- Rust", "1 x", "2 y", "3 z" },
  }
end

case("the panel docks right at a percent of the terminal, and keeps the chat keys", function()
  local fake = setup(git_output())
  run_tasks(fake)
  local win = fake.wins[1]
  eq(win.opts.split, "right")
  eq(win.opts.width, 72)
  eq(win.opts.focus, false)
  eq(table.concat(win.opts.keys, ","), "<M-Down>,<M-Up>,<M-PageDown>,<M-PageUp>")
  eq(win.visible, true)
end)

case("the panel shows the files and the difft lines", function()
  local fake = setup(git_output())
  run_tasks(fake)
  eq(rows(fake.wins[1]), "FILES  2|M  a.rs|?? b.txt||DIFF|a.rs --- Rust|1 x|2 y|3 z")
  eq(fake.difft_runs[1].DFT_DISPLAY, "inline")
  eq(fake.difft_runs[1].DFT_WIDTH, "71", "the panel width less the margin")
end)

case("difft runs again only when the diff or the width changes", function()
  local git = git_output()
  local fake = setup(git)
  run_tasks(fake)
  fake.event()
  eq(#fake.difft_runs, 1, "same diff")
  git.plain = "diff --git a/a.rs b/a.rs\n+new"
  fake.event()
  eq(#fake.difft_runs, 2, "new diff")
  fake.cols = 200
  fake.event()
  eq(#fake.difft_runs, 3, "new width")
  eq(fake.wins[1].opts.width, 90)
end)

case("the panel hides when the chat would get too few columns", function()
  local fake = setup(git_output())
  fake.cols = 140
  run_tasks(fake)
  eq(fake.wins[1].visible, false)
  eq(#fake.difft_runs, 0, "a hidden panel runs no git")
  fake.cols = 160
  fake.event()
  eq(fake.wins[1].visible, true)
end)

case("/sidebar hides the panel and shows it again", function()
  local fake = setup(git_output())
  run_tasks(fake)
  local toggle = fake.commands["/sidebar"].handler
  toggle({})
  eq(fake.wins[1].visible, false)
  fake.event()
  eq(fake.wins[1].visible, false, "stays hidden after an event")
  toggle({})
  eq(fake.wins[1].visible, true)
end)

case("/sidebar says how many columns the panel needs", function()
  local fake = setup(git_output())
  fake.cols = 140
  run_tasks(fake)
  fake.commands["/sidebar"].handler({})
  eq(fake.flashes[1], "maki-difft: the panel needs 143 terminal columns")
end)

case("the scroll keys move the panel", function()
  local fake = setup(git_output())
  fake.next_events = {
    { type = "resize", width = 72, height = 3 },
    { type = "key", key = "<M-Down>" },
    { type = "key", key = "<M-Down>" },
    { type = "key", key = "j" },
    { type = "key", key = "<M-PageDown>" },
  }
  run_tasks(fake)
  eq(rows(fake.wins[1]), "a.rs --- Rust|1 x|2 y", "2 lines and 1 page down")
end)

case("Alt+Up scrolls back, and stops at the first line", function()
  local fake = setup(git_output())
  fake.next_events = {
    { type = "resize", width = 72, height = 3 },
    { type = "key", key = "<M-PageDown>" },
    { type = "key", key = "<M-Up>" },
    { type = "key", key = "<M-PageUp>" },
    { type = "key", key = "<M-Up>" },
  }
  run_tasks(fake)
  eq(rows(fake.wins[1]), "FILES  2|M  a.rs|?? b.txt")
end)

case("the listen task ends when the window closes", function()
  local fake = setup(git_output())
  fake.next_events = { { type = "close" }, { type = "key", key = "<M-Down>" } }
  run_tasks(fake)
  eq(#fake.wins[1].events, 1, "stops at close")
end)

case("a git error shows in the panel", function()
  local fake = setup({ status_error = "fatal: not a git repository" })
  run_tasks(fake)
  eq(rows(fake.wins[1]), "FILES|fatal: not a git repository")
end)

case("a new session gets a new window", function()
  local fake = setup(git_output())
  run_tasks(fake)
  maki.session.current = function()
    return "s2"
  end
  fake.event()
  eq(#fake.wins, 2)
  eq(fake.wins[1].open, false, "the old window closes")
  eq(fake.wins[2].opts.session, "s2")
end)

case("an error in a draw is logged and does not stop the next draw", function()
  local fake = setup(git_output())
  run_tasks(fake)
  local read = maki.session.read
  maki.session.read = function()
    error("boom")
  end
  fake.event()
  eq(#fake.warnings, 1)
  maki.session.read = read
  fake.event()
  eq(#fake.warnings, 1)
end)

th.finish()
