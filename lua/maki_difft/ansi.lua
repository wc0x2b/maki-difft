-- Turns a line of text with ANSI SGR escapes, as difft writes it, into maki
-- spans: `{ { text, style? }, ... }`.
--
-- This module has no dependency on the `maki` global, so plain LuaJIT can
-- run its tests.

local M = {}

local ESC = "\27"

-- The attributes that an SGR code sets, and the codes that clear them.
local SET = { [1] = "bold", [2] = "dim", [3] = "italic", [4] = "underline",
  [7] = "reversed", [9] = "strikethrough" }
local CLEAR = { [22] = { "bold", "dim" }, [23] = { "italic" }, [24] = { "underline" },
  [27] = { "reversed" }, [29] = { "strikethrough" } }

local function split_codes(params)
  local codes = {}
  if params == "" then
    return { 0 }
  end
  for field in (params .. ";"):gmatch("([^;]*);") do
    codes[#codes + 1] = tonumber(field) or 0
  end
  return codes
end

-- Reads an extended color (38 or 48) that starts at codes[i]. maki takes a
-- palette index as a string, and uses the terminal palette for "0" to "15".
-- Returns the color, or nil for a malformed code, and the index of the last
-- code that it used.
local function extended_color(codes, i)
  local kind = codes[i + 1]
  if kind == 5 and codes[i + 2] then
    return tostring(math.min(codes[i + 2], 255)), i + 2
  end
  if kind == 2 and codes[i + 4] then
    local r, g, b = codes[i + 2], codes[i + 3], codes[i + 4]
    return string.format("#%02x%02x%02x", math.min(r, 255), math.min(g, 255), math.min(b, 255)), i + 4
  end
  return nil, #codes
end

local function apply(state, codes)
  local i = 1
  while i <= #codes do
    local code = codes[i]
    if code == 0 then
      for key in pairs(state) do
        state[key] = nil
      end
    elseif SET[code] then
      state[SET[code]] = true
    elseif CLEAR[code] then
      for _, key in ipairs(CLEAR[code]) do
        state[key] = nil
      end
    elseif code >= 30 and code <= 37 then
      state.fg = tostring(code - 30)
    elseif code >= 90 and code <= 97 then
      state.fg = tostring(code - 90 + 8)
    elseif code >= 40 and code <= 47 then
      state.bg = tostring(code - 40)
    elseif code >= 100 and code <= 107 then
      state.bg = tostring(code - 100 + 8)
    elseif code == 39 then
      state.fg = nil
    elseif code == 49 then
      state.bg = nil
    elseif code == 38 or code == 48 then
      local color
      color, i = extended_color(codes, i)
      if color then
        state[code == 38 and "fg" or "bg"] = color
      end
    end
    i = i + 1
  end
end

local function snapshot(state)
  local style = nil
  for key, value in pairs(state) do
    style = style or {}
    style[key] = value
  end
  return style
end

local function push(spans, text, state)
  if text ~= "" then
    spans[#spans + 1] = { text, snapshot(state) }
  end
end

--- Returns the spans of `line`. SGR escapes set the style of the text after
--- them. Other escape sequences, and an escape at the end of the line, are
--- dropped.
function M.spans(line)
  local spans = {}
  local state = {}
  local pos = 1
  while pos <= #line do
    local esc = line:find(ESC, pos, true)
    if not esc then
      push(spans, line:sub(pos), state)
      break
    end
    push(spans, line:sub(pos, esc - 1), state)
    -- A CSI sequence is ESC [, parameter bytes, then one final byte.
    local params, final, after = line:match("^%[([0-9;:<=>?]*)[ -/]*([@-~])()", esc + 1)
    if params then
      if final == "m" then
        apply(state, split_codes(params))
      end
      pos = after
    else
      -- Not a CSI sequence: drop the escape byte and the byte after it.
      pos = esc + 2
    end
  end
  return spans
end

return M
