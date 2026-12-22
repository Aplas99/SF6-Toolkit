-- =============================================================================
-- sf6_toolkit/core/config.lua
-- Persistent configuration and calibrated per-character Action ID storage.
-- Saves JSON under <SF6>/reframework/data/sf6_toolkit/.
-- =============================================================================

local json = require("sf6_toolkit.core.json")

local M = {}

M.DEFAULTS = {
  hud_visible         = true,
  hud_x               = 0.24,  -- normalized X (0..1), centered horizontally
  hud_y               = 0.08,  -- normalized Y (0..1), top-center below health/timer
  hud_width           = 540,
  hud_scale           = 1.0,
  show_playhead       = true,  -- live sweeping beat cursor during active moves
  show_ghost_markers  = true,  -- last 5 timing markers on the rhythm bar
  show_step_history   = true,  -- per-step delta strip (e.g., 5MP>5HP: 0f)
  show_window_overlay = false, -- standalone floating ImGui panel
  feedback_hold_sec   = 3.0,   -- seconds to keep last result highlighted
  active_character    = "ken",
  active_combo_id     = "ken_bnb_tc_dp",
  auto_detect_char    = false, -- keep selected character locked unless toggled
  auto_switch_char    = true,  -- auto-switch P1 fighter in Training Mode when picking a character in SF6Toolkit
  auto_dummy_counter  = true,  -- auto-set Training dummy to Punish Counter for Punish Counter combos
  debug_telemetry     = false,
  -- User-calibrated controller / SF6 macro button bitmasks (Haute42, pad, stick)
  -- Stored as integer bitmasks (0 = not yet calibrated)
  macro_parry_mask    = 0,     -- 1-button Drive Parry / Drive Rush Cancel macro
  macro_kk_mask       = 0,     -- Optional 2-kick (KK) / Quick Dash / OD Kick macro
  macro_pp_mask       = 0,     -- Optional 2-punch (PP) / C. Viper Tracer / OD Punch macro
  -- Subtle, pleasant audio feedback settings (powered by sf6_toolkit_audio.dll)
  sfx_enabled         = true,  -- master toggle for combo trainer sound effects
  sfx_volume          = 0.40,  -- gentle default volume (0.0 .. 1.0)
  sfx_step_cues       = true,  -- subtle ascending marimba cue on each correct step
  sfx_error_cues      = true,  -- soft low descending cue on incorrect / dropped actions
}

local _data_dir = "reframework/data/sf6_toolkit"
local _config = {}
local _calibrated_ids = {} -- [char_id] = { [move_key] = { id1, id2, ... } }

local function ensure_dir(path)
  local sentinel = path .. "/.keep"
  local f = io.open(sentinel, "w")
  if f then f:close() end
  if _G.fs and _G.fs.write then
    pcall(_G.fs.write, sentinel, "")
  end
end

local function read_file(path)
  local f = io.open(path, "r")
  if f then
    local content = f:read("*a")
    f:close()
    return content
  end
  return nil
end

local function write_file(path, content)
  ensure_dir(_data_dir)
  local f = io.open(path, "w")
  if f then
    f:write(content)
    f:close()
    return true
  end
  if _G.fs and _G.fs.write then
    local ok = pcall(_G.fs.write, path, content)
    if ok then return true end
  end
  return false
end

local function load_json_table(rel_name)
  local raw = read_file(_data_dir .. "/" .. rel_name)
  if raw then
    local parsed = json.decode(raw)
    if type(parsed) == "table" then return parsed end
  end
  if _G.json and _G.json.load_file then
    local ok, tbl = pcall(_G.json.load_file, "sf6_toolkit/" .. rel_name)
    if ok and type(tbl) == "table" then return tbl end
  end
  return nil
end

local function save_json_table(rel_name, tbl)
  local ok = write_file(_data_dir .. "/" .. rel_name, json.encode(tbl, true))
  if ok then return true end
  if _G.json and _G.json.dump_file then
    local ok_rf = pcall(_G.json.dump_file, "sf6_toolkit/" .. rel_name, tbl)
    return ok_rf
  end
  return false
end

function M.init(data_dir)
  if data_dir and #data_dir > 0 then
    _data_dir = data_dir
  end
  ensure_dir(_data_dir)
  M.load()
end

function M.get_data_dir()
  return _data_dir
end

function M.load()
  _config = {}
  local parsed = load_json_table("config.json")
  if type(parsed) == "table" then
    for k, v in pairs(parsed) do
      _config[k] = v
    end
  end
  for k, v in pairs(M.DEFAULTS) do
    if _config[k] == nil then
      _config[k] = v
    end
  end
  return _config
end

function M.save()
  return save_json_table("config.json", _config)
end

function M.get()
  return _config
end

-- ---------------------------------------------------------------------------
-- Per-Character Calibrated Action IDs
-- Allows 1-click in-game verification/binding of SF6 Action IDs across patches.
-- ---------------------------------------------------------------------------

function M.load_character_ids(char_id)
  local parsed = load_json_table("moves_" .. tostring(char_id) .. ".json")
  if type(parsed) == "table" then
    _calibrated_ids[char_id] = parsed
    return parsed
  end
  _calibrated_ids[char_id] = {}
  return _calibrated_ids[char_id]
end

function M.save_character_ids(char_id, map)
  _calibrated_ids[char_id] = map or _calibrated_ids[char_id] or {}
  return save_json_table("moves_" .. tostring(char_id) .. ".json", _calibrated_ids[char_id])
end

function M.get_character_ids(char_id)
  if not _calibrated_ids[char_id] then
    M.load_character_ids(char_id)
  end
  return _calibrated_ids[char_id]
end

function M.write_debug_dump(text)
  return write_file(_data_dir .. "/debug_dump.txt", text)
end

function M.write_combo_trace(text)
  return write_file(_data_dir .. "/combo_trace.txt", text)
end

return M
