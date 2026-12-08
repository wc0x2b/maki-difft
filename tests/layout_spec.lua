-- Tests for the panel layout. Run with `just quick-test`.

package.path = (arg[0]:match("(.*/)") or "./") .. "?.lua;" .. package.path

local th = require("helper")
local layout = require("maki_difft.layout")

local case = th.case
local eq = th.eq

-- One byte is one cell in these tests.
local function measure(text)
  return #text
end

local function cut(text, cells)
  return text:sub(1, math.max(0, cells))
end

local function texts(lines)
  local out = {}
  for i, line in ipairs(lines) do
    local parts = {}
    for _, span in ipairs(line) do
      parts[#parts + 1] = span[1]
    end
    out[i] = table.concat(parts)
  end
  return out
end

local function joined(lines)
  return table.concat(texts(lines), "|")
end

-- panel_width and fits -------------------------------------------------

case("the panel width is a percent of the terminal", function()
  eq(layout.panel_width(160, 45), 72)
  eq(layout.panel_width(100, 45), 45)
  eq(layout.panel_width(0, 45), 0)
end)

case("the panel fits when the chat keeps min_chat columns", function()
  eq(layout.fits(160, 72, 80), true)
  eq(layout.fits(152, 72, 80), true)
  eq(layout.fits(151, 72, 80), false)
end)

case("min_cols is the smallest width at which the panel fits", function()
  eq(layout.min_cols(45, 80), 144)
  eq(layout.fits(143, layout.panel_width(143, 45), 80), false)
  eq(layout.min_cols(10, 20), 22)
end)

-- parse_status ---------------------------------------------------------

case("parse_status reads codes and paths", function()
  local files = layout.parse_status(" M a.rs\0M  b.rs\0?? new file.txt\0 D gone\0A  added\0")
  eq(#files, 5)
  eq(files[1][1] .. ":" .. files[1][2], "M:a.rs")
  eq(files[2][1] .. ":" .. files[2][2], "M:b.rs")
  eq(files[3][1] .. ":" .. files[3][2], "??:new file.txt")
  eq(files[4][1], "D")
  eq(files[5][1], "A")
end)

case("parse_status keeps the new path of a rename and skips the old one", function()
  local files = layout.parse_status("R  new.rs\0old.rs\0 M next.rs\0")
  eq(#files, 2)
  eq(files[1][1] .. ":" .. files[1][2], "R:new.rs")
  eq(files[2][2], "next.rs")
end)

case("parse_status gives no files for empty or cut output", function()
  eq(#layout.parse_status(""), 0)
  eq(#layout.parse_status("M"), 0)
  eq(#layout.parse_status(" M a.rs"), 0, "no NUL at the end")
  eq(#layout.parse_status("ab\0"), 0, "too short")
end)

-- wrap -----------------------------------------------------------------

case("wrap keeps a short line", function()
  eq(joined(layout.wrap({ { "abc" } }, 10, measure, cut)), "abc")
end)

case("wrap splits long text over lines and keeps the style", function()
  local lines = layout.wrap({ { "abcd", "s1" }, { "efgh", "s2" } }, 3, measure, cut)
  eq(joined(lines), "abc|def|gh")
  eq(lines[2][1][2], "s1")
  eq(lines[2][2][2], "s2")
end)

case("wrap of an empty line gives one empty line", function()
  local lines = layout.wrap({}, 5, measure, cut)
  eq(#lines, 1)
  eq(#lines[1], 0)
end)

case("wrap drops a character that is wider than the panel", function()
  local wide_measure = function(text)
    return #text * 2
  end
  local wide_cut = function(text, cells)
    return text:sub(1, math.floor(cells / 2))
  end
  eq(joined(layout.wrap({ { "ab" } }, 1, wide_measure, wide_cut)), "")
end)

-- Fuzz: no wrapped line is wider than the panel, and no text is lost.
case("wrap keeps all text, and each line fits", function()
  math.randomseed(99)
  for _ = 1, 500 do
    local spans = {}
    for i = 1, math.random(0, 6) do
      spans[i] = { string.rep("x", math.random(0, 30)) }
    end
    local width = math.random(1, 20)
    local all = {}
    for _, line in ipairs(texts(layout.wrap(spans, width, measure, cut))) do
      eq(#line <= width, true, "line fits")
      all[#all + 1] = line
    end
    local want = {}
    for i, span in ipairs(spans) do
      want[i] = span[1]
    end
    eq(table.concat(all), table.concat(want))
  end
end)

-- lines ----------------------------------------------------------------

local MODEL = {
  files = { { "M", "src/main.rs" }, { "??", "notes.txt" } },
  diff = { { { "main.rs --- Rust" } }, { { "1 fn main() {" } } },
}

case("lines show the files, then the diff", function()
  eq(joined(layout.lines(MODEL, 100, 40, measure, cut)),
    "FILES  2|M  src/main.rs|?? notes.txt||DIFF|main.rs --- Rust|1 fn main() {")
end)

case("lines cut a long path to the width", function()
  local model = { files = { { "M", "a/very/long/path.rs" } }, diff = {} }
  eq(texts(layout.lines(model, 100, 10, measure, cut))[2], "M  a/very/")
end)

case("lines of a clean tree", function()
  eq(joined(layout.lines({ files = {}, diff = {} }, 100, 40, measure, cut)), "FILES  clean")
end)

case("lines give a git error in place of the diff", function()
  local model = { files = { { "M", "a" } }, diff = {}, error = "fatal: bad" }
  eq(joined(layout.lines(model, 100, 40, measure, cut)), "FILES  1|M  a||DIFF|fatal: bad")
  eq(joined(layout.lines({ files = {}, diff = {}, error = "not a repo" }, 100, 40, measure, cut)),
    "FILES|not a repo")
end)

case("lines that do not fit end with a note", function()
  local lines = texts(layout.lines(MODEL, 4, 40, measure, cut))
  eq(#lines, 4)
  eq(lines[4], "... 4 more lines, see /diff")
end)

case("lines with no room give nothing", function()
  eq(#layout.lines(MODEL, 0, 40, measure, cut), 0)
  eq(#layout.lines(MODEL, 10, 0, measure, cut), 0)
end)

th.finish()
