-- =============================================================================
-- sf6_toolkit/core/json.lua
-- Minimal, dependency-free JSON encoder/decoder for REFramework Lua 5.4.
-- Used for saving user settings and calibrated per-character Action IDs.
-- =============================================================================

local M = {}

local escape_char_map = {
  ["\\"] = "\\\\",
  ["\""] = "\\\"",
  ["\b"] = "\\b",
  ["\f"] = "\\f",
  ["\n"] = "\\n",
  ["\r"] = "\\r",
  ["\t"] = "\\t",
}

local function escape_str(s)
  return s:gsub('[%z\1-\31\\"]', function(c)
    return escape_char_map[c] or string.format("\\u%04x", c:byte())
  end)
end

local function is_array(tbl)
  local count = 0
  local max_idx = 0
  for k, _ in pairs(tbl) do
    if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
      return false
    end
    if k > max_idx then max_idx = k end
    count = count + 1
  end
  return count > 0 and max_idx == count
end

local function encode_value(val, indent, depth)
  local t = type(val)
  if val == nil then
    return "null"
  elseif t == "boolean" then
    return val and "true" or "false"
  elseif t == "number" then
    if val ~= val or val == math.huge or val == -math.huge then
      return "null"
    end
    if math.floor(val) == val and math.abs(val) < 9007199254740992 then
      return string.format("%d", val)
    end
    return tostring(val)
  elseif t == "string" then
    return '"' .. escape_str(val) .. '"'
  elseif t == "table" then
    local next_depth = depth + 1
    local pad = indent and string.rep("  ", next_depth) or ""
    local close_pad = indent and string.rep("  ", depth) or ""
    local sep = indent and ",\n" or ","
    local nl = indent and "\n" or ""

    if next(val) == nil then
      return "{}"
    end

    if is_array(val) then
      local parts = {}
      for i = 1, #val do
        parts[i] = pad .. encode_value(val[i], indent, next_depth)
      end
      return "[" .. nl .. table.concat(parts, sep) .. nl .. close_pad .. "]"
    else
      local keys = {}
      for k, _ in pairs(val) do
        keys[#keys + 1] = k
      end
      table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
      local parts = {}
      for _, k in ipairs(keys) do
        local encoded_key = '"' .. escape_str(tostring(k)) .. '"'
        local colon = indent and ": " or ":"
        parts[#parts + 1] = pad .. encoded_key .. colon .. encode_value(val[k], indent, next_depth)
      end
      return "{" .. nl .. table.concat(parts, sep) .. nl .. close_pad .. "}"
    end
  end
  return "null"
end

function M.encode(val, pretty)
  return encode_value(val, pretty == true, 0)
end

-- ---------------------------------------------------------------------------
-- Decoder
-- ---------------------------------------------------------------------------

local function skip_ws(str, pos)
  local _, next_pos = str:find("^[ \t\r\n]*", pos)
  return (next_pos or (pos - 1)) + 1
end

local parse_value

local function parse_string(str, pos)
  pos = pos + 1 -- skip opening quote
  local out = {}
  local len = #str
  while pos <= len do
    local c = str:sub(pos, pos)
    if c == '"' then
      return table.concat(out), pos + 1
    elseif c == "\\" then
      local esc = str:sub(pos + 1, pos + 1)
      if esc == '"' or esc == "\\" or esc == "/" then
        out[#out + 1] = esc
        pos = pos + 2
      elseif esc == "b" then out[#out + 1] = "\b"; pos = pos + 2
      elseif esc == "f" then out[#out + 1] = "\f"; pos = pos + 2
      elseif esc == "n" then out[#out + 1] = "\n"; pos = pos + 2
      elseif esc == "r" then out[#out + 1] = "\r"; pos = pos + 2
      elseif esc == "t" then out[#out + 1] = "\t"; pos = pos + 2
      elseif esc == "u" then
        local hex = str:sub(pos + 2, pos + 5)
        local code = tonumber(hex, 16)
        if code and code < 128 then
          out[#out + 1] = string.char(code)
        else
          out[#out + 1] = "?"
        end
        pos = pos + 6
      else
        return nil, "Invalid escape at position " .. tostring(pos)
      end
    else
      out[#out + 1] = c
      pos = pos + 1
    end
  end
  return nil, "Unterminated string"
end

local function parse_number(str, pos)
  local s, e = str:find("^%-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
  if not s then return nil, "Invalid number at position " .. tostring(pos) end
  local num = tonumber(str:sub(s, e))
  if not num then return nil, "Malformed number at position " .. tostring(pos) end
  return num, e + 1
end

local function parse_array(str, pos)
  pos = skip_ws(str, pos + 1)
  local arr = {}
  if str:sub(pos, pos) == "]" then
    return arr, pos + 1
  end
  while true do
    local val, next_pos = parse_value(str, pos)
    if type(next_pos) ~= "number" then return nil, next_pos end
    arr[#arr + 1] = val
    pos = skip_ws(str, next_pos)
    local c = str:sub(pos, pos)
    if c == "]" then
      return arr, pos + 1
    elseif c == "," then
      pos = skip_ws(str, pos + 1)
    else
      return nil, "Expected ',' or ']' at position " .. tostring(pos)
    end
  end
end

local function parse_object(str, pos)
  pos = skip_ws(str, pos + 1)
  local obj = {}
  if str:sub(pos, pos) == "}" then
    return obj, pos + 1
  end
  while true do
    if str:sub(pos, pos) ~= '"' then
      return nil, "Expected string key at position " .. tostring(pos)
    end
    local key, next_pos = parse_string(str, pos)
    if type(next_pos) ~= "number" then return nil, next_pos end
    pos = skip_ws(str, next_pos)
    if str:sub(pos, pos) ~= ":" then
      return nil, "Expected ':' at position " .. tostring(pos)
    end
    pos = skip_ws(str, pos + 1)
    local val
    val, next_pos = parse_value(str, pos)
    if type(next_pos) ~= "number" then return nil, next_pos end
    obj[key] = val
    pos = skip_ws(str, next_pos)
    local c = str:sub(pos, pos)
    if c == "}" then
      return obj, pos + 1
    elseif c == "," then
      pos = skip_ws(str, pos + 1)
    else
      return nil, "Expected ',' or '}' at position " .. tostring(pos)
    end
  end
end

parse_value = function(str, pos)
  pos = skip_ws(str, pos)
  local c = str:sub(pos, pos)
  if c == '"' then
    return parse_string(str, pos)
  elseif c == "{" then
    return parse_object(str, pos)
  elseif c == "[" then
    return parse_array(str, pos)
  elseif c == "-" or (c >= "0" and c <= "9") then
    return parse_number(str, pos)
  elseif str:sub(pos, pos + 3) == "true" then
    return true, pos + 4
  elseif str:sub(pos, pos + 4) == "false" then
    return false, pos + 5
  elseif str:sub(pos, pos + 3) == "null" then
    return nil, pos + 4
  end
  return nil, "Unexpected character '" .. c .. "' at position " .. tostring(pos)
end

function M.decode(str)
  if type(str) ~= "string" or #str == 0 then
    return nil, "Empty JSON input"
  end
  local val, next_pos = parse_value(str, 1)
  if type(next_pos) ~= "number" then
    return nil, next_pos
  end
  return val, nil
end

return M
