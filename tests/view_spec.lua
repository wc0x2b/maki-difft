-- Tests for the ANSI parser, the pager and /diff. Run with `just quick-test` from the repo root.

package.path = (arg[0]:match("(.*/)") or "./") .. "?.lua;" .. package.path

local th = require("helper")
local ansi = require("maki_difft.ansi")
local pager = require("maki_difft.pager")

local case = th.case
local eq = th.eq

local ESC = "\27"

local function sgr(params)
  return ESC .. "[" .. params .. "m"
end

local function style_text(style)
  if style == nil then
    return "nil"
  end
  local keys = {}
  for key in pairs(style) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  local parts = {}
  for _, key in ipairs(keys) do
    parts[#parts + 1] = key .. "=" .. tostring(style[key])
  end
  return table.concat(parts, ",")
end

-- Writes spans as "text|style;text|style", so one eq shows the whole result.
local function render(spans)
  local parts = {}
  for _, span in ipairs(spans) do
    parts[#parts + 1] = span[1] .. "|" .. style_text(span[2])
  end
  return table.concat(parts, ";")
end

-- ansi ------------------------------------------------------------------

case("plain text is one span with no style", function()
  eq(render(ansi.spans("fn main() {")), "fn main() {|nil")
end)

case("an empty line has no spans", function()
  eq(#ansi.spans(""), 0)
end)

case("the difft file header gives a bold yellow name and a dim language", function()
  local line = sgr("1") .. sgr("93") .. "m.rs" .. sgr("39") .. sgr("0") .. sgr("2") .. " --- Rust" .. sgr("0")
  eq(render(ansi.spans(line)), "m.rs|bold=true,fg=11; --- Rust|dim=true")
end)

case("several codes in one escape all apply", function()
  eq(render(ansi.spans(sgr("91;1") .. "2 " .. sgr("0") .. "x")), "2 |bold=true,fg=9;x|nil")
end)

case("basic and bright colors map to palette indexes", function()
  eq(render(ansi.spans(sgr("30") .. "a" .. sgr("37") .. "b" .. sgr("90") .. "c" .. sgr("97") .. "d")),
    "a|fg=0;b|fg=7;c|fg=8;d|fg=15")
  eq(render(ansi.spans(sgr("41") .. "a" .. sgr("101") .. "b" .. sgr("49") .. "c")),
    "a|bg=1;b|bg=9;c|nil")
end)

case("39 clears the color and keeps bold", function()
  eq(render(ansi.spans(sgr("1;92") .. "a" .. sgr("39") .. "b")), "a|bold=true,fg=10;b|bold=true")
end)

case("22 clears bold and dim, and other codes clear their attribute", function()
  eq(render(ansi.spans(sgr("1;2;3;4;7;9") .. "a" .. sgr("22;23;24;27;29") .. "b")),
    "a|bold=true,dim=true,italic=true,reversed=true,strikethrough=true,underline=true;b|nil")
end)

case("an empty SGR resets", function()
  eq(render(ansi.spans(sgr("1") .. "a" .. ESC .. "[m" .. "b")), "a|bold=true;b|nil")
end)

case("256 colors and true colors", function()
  eq(render(ansi.spans(sgr("38;5;196") .. "a" .. sgr("48;5;17") .. "b")), "a|fg=196;b|bg=17,fg=196")
  eq(render(ansi.spans(sgr("38;2;1;2;255") .. "a")), "a|fg=#0102ff")
end)

case("out of range color values are clamped", function()
  eq(render(ansi.spans(sgr("38;5;999") .. "a")), "a|fg=255")
  eq(render(ansi.spans(sgr("38;2;300;0;0") .. "a")), "a|fg=#ff0000")
end)

case("a cut extended color is skipped without an error", function()
  eq(render(ansi.spans(sgr("38;5") .. "a")), "a|nil")
  eq(render(ansi.spans(sgr("38;2;1;2") .. "a")), "a|nil")
  eq(render(ansi.spans(sgr("38") .. "a")), "a|nil")
  eq(render(ansi.spans(sgr("1;38;9;31") .. "a")), "a|bold=true")
end)

case("unknown codes are ignored", function()
  eq(render(ansi.spans(sgr("5;31") .. "a")), "a|fg=1")
end)

case("other escape sequences are dropped", function()
  eq(render(ansi.spans("a" .. ESC .. "[K" .. "b")), "a|nil;b|nil")
  eq(render(ansi.spans("a" .. ESC .. "(B" .. "b")), "a|nil;Bb|nil")
  eq(render(ansi.spans("a" .. ESC)), "a|nil")
  eq(render(ansi.spans(ESC .. "[")), "")
  eq(render(ansi.spans(ESC .. "[12")), "12|nil")
end)

case("a span style does not change when a later code changes the state", function()
  local spans = ansi.spans(sgr("1") .. "a" .. sgr("31") .. "b")
  eq(spans[1][2].fg, nil, "fg of the first span")
  eq(spans[2][2].fg, "1", "fg of the second span")
end)

-- Fuzz: the span texts are the input without its SGR escapes, for random
-- lines of text, codes and cut escapes.
case("span text is the input without SGR escapes", function()
  math.randomseed(1234)
  local pieces = { "a", "bc", " ", ";", "m", "[", "1", "\t", "é", sgr("1"), sgr("91;1"), sgr(""),
    sgr("38;5;12"), sgr("38;2;1;2;3"), sgr("38"), sgr("0"), sgr("22;39") }
  for _ = 1, 2000 do
    local parts = {}
    for _ = 1, math.random(0, 12) do
      parts[#parts + 1] = pieces[math.random(#pieces)]
    end
    local line = table.concat(parts)
    local texts = {}
    for _, span in ipairs(ansi.spans(line)) do
      eq(span[1] ~= "", true, "empty span in " .. line)
      texts[#texts + 1] = span[1]
    end
    eq(table.concat(texts), (line:gsub(ESC .. "%[[0-9;]*m", "")), "text of " .. line)
  end
end)

-- pager -----------------------------------------------------------------

case("clamp keeps the page full and in range", function()
  eq(pager.clamp(1, 100, 10), 1)
  eq(pager.clamp(95, 100, 10), 91)
  eq(pager.clamp(-3, 100, 10), 1)
  eq(pager.clamp(5, 3, 10), 1)
  eq(pager.clamp(5, 0, 10), 1)
end)

case("scroll moves by a line, half a page and a page", function()
  eq(pager.scroll(1, "j", 100, 10), 2)
  eq(pager.scroll(1, "<Down>", 100, 10), 2)
  eq(pager.scroll(5, "k", 100, 10), 4)
  eq(pager.scroll(1, "<C-d>", 100, 10), 6)
  eq(pager.scroll(11, "<C-u>", 100, 10), 6)
  eq(pager.scroll(1, "<Space>", 100, 10), 11)
  eq(pager.scroll(21, "<PageUp>", 100, 10), 11)
end)

case("scroll stops at the ends", function()
  eq(pager.scroll(1, "k", 100, 10), 1)
  eq(pager.scroll(91, "j", 100, 10), 91)
  eq(pager.scroll(85, "<Space>", 100, 10), 91)
  eq(pager.scroll(50, "g", 100, 10), 1)
  eq(pager.scroll(1, "G", 100, 10), 91)
  eq(pager.scroll(1, "G", 5, 10), 1)
end)

case("scroll moves at least one line in a small window", function()
  eq(pager.scroll(1, "<C-d>", 100, 1), 2)
  eq(pager.scroll(1, "<Space>", 100, 0), 2)
end)

case("move takes a number of lines or a name", function()
  eq(pager.move(5, 2, 100, 10), 7)
  eq(pager.move(5, -9, 100, 10), 1)
  eq(pager.move(5, "page", 100, 10), 15)
  eq(pager.move(50, "top", 100, 10), 1)
  eq(pager.move(1, "bottom", 100, 10), 91)
end)

case("a key that does not scroll gives nil", function()
  eq(pager.scroll(1, "x", 100, 10), nil)
  eq(pager.scroll(1, "q", 100, 10), nil)
end)

case("page gives the lines that fit", function()
  local lines = { "a", "b", "c", "d", "e" }
  eq(table.concat(pager.page(lines, 2, 2)), "bc")
  eq(table.concat(pager.page(lines, 4, 10)), "de")
  eq(#pager.page({}, 1, 10), 0)
end)

case("position gives the shown range", function()
  eq(pager.position(1, 100, 10), "1-10 of 100")
  eq(pager.position(95, 100, 10), "95-100 of 100")
  eq(pager.position(1, 0, 10), "0 of 0")
end)

-- /diff -----------------------------------------------------------------

-- Installs fake jobs and a fake window. `events` are what win:recv returns,
-- in turn. `diffs[n]` is the output of the nth git run: { lines, exit_code,
-- stderr }, or { start_error }.
local function setup(events, diffs)
  local fake = th.load_plugin("maki_difft.view")
  require("maki_difft.view").register()
  fake.jobs, fake.flashes, fake.titles, fake.pages = {}, {}, {}, {}
  fake.closed = 0
  local pending = {}
  maki.session.read = function()
    return { cwd = "/repo" }
  end
  maki.fn = {
    jobstart = function(cmd, opts)
      local diff = diffs[#fake.jobs + 1]
      fake.jobs[#fake.jobs + 1] = { cmd = cmd, opts = opts }
      if diff.start_error then
        return nil, diff.start_error
      end
      pending[#fake.jobs] = { diff = diff, opts = opts }
      return #fake.jobs
    end,
    jobwait = function(id)
      local job = pending[id]
      for _, line in ipairs(job.diff.lines or {}) do
        job.opts.on_stdout(id, line, "stdout", #line)
      end
      return { exit_code = job.diff.exit_code or 0, stderr = job.diff.stderr or "", stdout = "" }
    end,
  }
  local next_event = 0
  maki.ui = {
    flash = function(text)
      fake.flashes[#fake.flashes + 1] = text
    end,
    buf = function(opts)
      eq(opts and opts.scratch, true, "scratch buffer")
      return {
        line = function() end,
        set_lines = function(_, lines)
          fake.pages[#fake.pages + 1] = lines
        end,
      }
    end,
    open_win = function(_, opts)
      fake.win_opts = opts
      return {
        width = 80,
        height = 3,
        recv = function()
          next_event = next_event + 1
          return events[next_event]
        end,
        set_config = function(_, config)
          fake.titles[#fake.titles + 1] = config.title
        end,
        close = function()
          fake.closed = fake.closed + 1
        end,
      }
    end,
  }
  return fake
end

local function key(name)
  return { type = "key", key = name }
end

local function first_texts(page)
  local texts = {}
  for _, line in ipairs(page) do
    texts[#texts + 1] = line[1] and line[1][1] or ""
  end
  return table.concat(texts, ",")
end

local FIVE = { lines = { "l1", "l2", "l3", "l4", sgr("92") .. "l5" .. sgr("0") } }

case("/diff runs git with difft at the width of the float", function()
  local fake = setup({ key("q") }, { FIVE })
  fake.commands["/diff"].handler({ args = "", fargs = {} })
  eq(#fake.jobs, 1, "git runs")
  eq(table.concat(fake.jobs[1].cmd, " "), "git --no-optional-locks -c diff.external=difft diff")
  eq(fake.jobs[1].opts.cwd, "/repo")
  eq(fake.jobs[1].opts.env.DFT_WIDTH, "80")
  eq(fake.jobs[1].opts.env.DFT_COLOR, "always")
  eq(fake.jobs[1].opts.env.DFT_DISPLAY, "side-by-side")
  eq(fake.win_opts.width, "90%")
  eq(first_texts(fake.pages[1]), "l1,l2,l3")
  eq(fake.titles[1], "git diff (difft)  1-3 of 5")
  eq(fake.closed, 1, "closes on q")
end)

case("/diff scrolls and keeps the page full", function()
  local fake = setup({ key("j"), key("G"), key("j"), key("x"), key("<Esc>") }, { FIVE })
  fake.commands["/diff"].handler({})
  eq(#fake.pages, 3, "draws: first page, j, G")
  eq(first_texts(fake.pages[2]), "l2,l3,l4")
  eq(fake.pages[3][3][1][1], "l5")
  eq(fake.pages[3][3][1][2].fg, "10", "difft colors")
  eq(fake.titles[3], "git diff (difft)  3-5 of 5")
  eq(fake.closed, 1)
end)

case("/diff runs git again for a new width, and keeps the position", function()
  local fake = setup({ key("j"), { type = "resize", width = 120, height = 3 }, key("q") }, { FIVE, FIVE })
  fake.commands["/diff"].handler({})
  eq(#fake.jobs, 2, "git runs again")
  eq(fake.jobs[2].opts.env.DFT_WIDTH, "120")
  eq(first_texts(fake.pages[3]), "l2,l3,l4")
end)

case("/diff does not run git again for a new height", function()
  local fake = setup({ { type = "resize", width = 80, height = 4 }, key("q") }, { FIVE })
  fake.commands["/diff"].handler({})
  eq(#fake.jobs, 1)
  eq(first_texts(fake.pages[2]), "l1,l2,l3,l4")
end)

case("/diff with no changes closes the float and says so", function()
  local fake = setup({}, { { lines = {} } })
  fake.commands["/diff"].handler({})
  eq(fake.flashes[1], "diff: no changes in tracked files")
  eq(fake.closed, 1)
  eq(#fake.pages, 0)
end)

case("/diff gives the first line of a git error", function()
  local fake = setup({}, { { exit_code = 128, stderr = "fatal: not a git repository\nmore\n" } })
  fake.commands["/diff"].handler({})
  eq(fake.flashes[1], "diff: fatal: not a git repository")
  eq(fake.closed, 1)
end)

case("/diff gives the exit code when git writes no error", function()
  local fake = setup({}, { { exit_code = 1 } })
  fake.commands["/diff"].handler({})
  eq(fake.flashes[1], "diff: git exited with code 1")
end)

case("/diff says when git does not start", function()
  local fake = setup({}, { { start_error = "git: not found" } })
  fake.commands["/diff"].handler({})
  eq(fake.flashes[1], "diff: git: not found")
  eq(fake.closed, 1)
end)

case("/diff stops when a new width gives an error", function()
  local fake = setup({ { type = "resize", width = 50, height = 3 }, key("j") },
    { FIVE, { exit_code = 2, stderr = "boom" } })
  fake.commands["/diff"].handler({})
  eq(fake.flashes[1], "diff: boom")
  eq(fake.closed, 1)
end)

case("/diff stops when the window closes", function()
  local fake = setup({ { type = "close" } }, { FIVE })
  fake.commands["/diff"].handler({})
  eq(fake.closed, 1)
  fake = setup({}, { FIVE })
  fake.commands["/diff"].handler({})
  eq(fake.closed, 1, "recv gives nil")
end)

th.finish()
