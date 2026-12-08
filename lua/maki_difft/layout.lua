-- Builds the lines of the diff panel: the changed files, then the diff.
--
-- This module has no dependency on the `maki` global, so plain LuaJIT can
-- run its tests. The functions that measure and cut text are parameters, so
-- that the panel can give the ones of maki, which count terminal cells.

local M = {}

-- Palette indexes, which maki gives to the terminal: red, green, yellow, cyan.
local STATUS_COLORS = { D = "1", A = "2", ["??"] = "2", M = "3", R = "6", C = "6" }
local HEADER_STYLE = { bold = true }
local DIM_STYLE = { dim = true }

--- Returns the width of the panel in columns: `percent` of `cols`.
function M.panel_width(cols, percent)
  return math.floor(cols * percent / 100)
end

--- Returns true when the chat keeps at least `min_chat` columns beside a
--- panel `width` columns wide.
function M.fits(cols, width, min_chat)
  return cols - width >= min_chat
end

--- Returns the smallest terminal width at which the panel fits.
function M.min_cols(percent, min_chat)
  local cols = min_chat
  while not M.fits(cols, M.panel_width(cols, percent), min_chat) do
    cols = cols + 1
  end
  return cols
end

--- Parses the output of `git status --porcelain -z` into a list of
--- `{ code, path }`. `code` is "??" for an untracked file, else the first
--- status letter. A rename or copy keeps its new path.
function M.parse_status(text)
  local fields = {}
  for field in text:gmatch("([^%z]*)%z") do
    fields[#fields + 1] = field
  end
  local files = {}
  local i = 1
  while fields[i] do
    local entry = fields[i]
    if #entry > 3 then
      local xy = entry:sub(1, 2)
      local code = xy == "??" and "??" or xy:gsub(" ", ""):sub(1, 1)
      files[#files + 1] = { code, entry:sub(4) }
      -- The next field of a rename or a copy is the old path.
      if xy:find("[RC]") then
        i = i + 1
      end
    end
    i = i + 1
  end
  return files
end

-- Splits `spans` into lines of at most `width` cells. `measure(text)`
-- gives the cells of a text, and `cut(text, cells)` gives the part of a
-- text that fits in `cells`.
local function wrap(spans, width, measure, cut)
  local out = { {} }
  local used = 0
  for _, span in ipairs(spans) do
    local text, style = span[1], span[2]
    while text ~= "" do
      local room = width - used
      local head = measure(text) <= room and text or cut(text, room)
      if head == "" then
        if used == 0 then
          -- One character is wider than the panel. Drop it, so the loop ends.
          text = text:sub(2)
        else
          out[#out + 1] = {}
          used = 0
        end
      else
        local line = out[#out]
        line[#line + 1] = { head, style }
        used = used + measure(head)
        text = text:sub(#head + 1)
      end
    end
  end
  return out
end

M.wrap = wrap

local function header(text, badge)
  local line = { { text, HEADER_STYLE } }
  if badge then
    line[#line + 1] = { "  " .. badge, DIM_STYLE }
  end
  return line
end

local function file_line(file, width, cut)
  local code, path = file[1], file[2]
  local mark = code .. (code == "??" and " " or "  ")
  return { { mark, { fg = STATUS_COLORS[code] or "8" } }, { cut(path, math.max(0, width - #mark)) } }
end

--- Returns the lines of the panel, at most `rows` of at most `width` cells.
--- `model` has `files` from parse_status, `diff`, a list of span lines, and
--- `error`, a text that replaces the diff. `measure` and `cut` are as for
--- wrap.
function M.lines(model, rows, width, measure, cut)
  if rows <= 0 or width <= 0 then
    return {}
  end
  local lines = {}
  if #model.files == 0 then
    lines[1] = header("FILES", not model.error and "clean" or nil)
    if model.error then
      for _, line in ipairs(wrap({ { model.error, DIM_STYLE } }, width, measure, cut)) do
        lines[#lines + 1] = line
      end
    end
    return M.fit(lines, rows, width, cut)
  end
  lines[1] = header("FILES", tostring(#model.files))
  for _, file in ipairs(model.files) do
    lines[#lines + 1] = file_line(file, width, cut)
  end
  lines[#lines + 1] = {}
  lines[#lines + 1] = header("DIFF")
  if model.error then
    for _, line in ipairs(wrap({ { model.error, DIM_STYLE } }, width, measure, cut)) do
      lines[#lines + 1] = line
    end
  else
    for _, spans in ipairs(model.diff) do
      for _, line in ipairs(wrap(spans, width, measure, cut)) do
        lines[#lines + 1] = line
      end
    end
  end
  return M.fit(lines, rows, width, cut)
end

--- Returns `lines` when they fit in `rows`. Else it returns the first ones,
--- and on the last row a note of how many lines did not fit.
function M.fit(lines, rows, width, cut)
  if #lines <= rows then
    return lines
  end
  local shown = {}
  for i = 1, rows - 1 do
    shown[i] = lines[i]
  end
  local note = string.format("... %d more lines, see /diff", #lines - (rows - 1))
  shown[rows] = { { cut(note, width), DIM_STYLE } }
  return shown
end

return M
