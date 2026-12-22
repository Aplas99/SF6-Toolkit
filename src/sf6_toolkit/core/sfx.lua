-- =============================================================================
-- sf6_toolkit/core/sfx.lua
-- Audio cue dispatcher for SF6Toolkit.
-- Sends lightweight trigger events to the native REFramework audio plugin
-- (reframework/plugins/sf6_toolkit_audio.dll) via the sandboxed data folder
-- (<data_dir>/sfx_trigger.txt) for <1ms polyphonic, pleasant sound effects.
-- =============================================================================

local config = require("sf6_toolkit.core.config")

local M = {}

local _session_id = tostring(math.floor(((os and os.time and os.time()) or 1) % 1000000))
  .. tostring(math.floor(((os and os.clock and os.clock()) or 0) * 1000))
local _seq = 0
local _last_event = nil
local _ready_cache = false
local _ready_checked_at = -999

local function now_sec()
  return (os and os.clock and os.clock()) or 0
end

local function write_trigger(rel_path, content)
  local f = io.open(rel_path, "w")
  if f then
    f:write(content)
    f:close()
    return true
  end
  if _G.fs and _G.fs.write then
    local ok = pcall(_G.fs.write, rel_path, content)
    if ok then return true end
  end
  return false
end

local function file_exists(rel_path)
  local f = io.open(rel_path, "r")
  if f then
    f:close()
    return true
  end
  if _G.fs and _G.fs.read then
    local ok, data = pcall(_G.fs.read, rel_path)
    if ok and data and #data > 0 then
      return true
    end
  end
  return false
end

-- Returns true if the native sf6_toolkit_audio.dll plugin has signaled ready
function M.is_plugin_ready(force_refresh)
  local t = now_sec()
  if not force_refresh and (t - _ready_checked_at) < 1.5 then
    return _ready_cache
  end
  _ready_checked_at = t
  local data_dir = config.get_data_dir()
  _ready_cache = file_exists(data_dir .. "/audio_plugin_ready.txt")
  return _ready_cache
end

-- Play a named pleasant SFX cue:
--   "step_perfect", "step_good", "combo_complete",
--   "drop_early", "drop_late", "drop_wrong", "calibrate_ok"
function M.play(event_name, step_idx, opts)
  if not event_name or #event_name == 0 then return false end

  local cfg = config.get()
  local force = opts and opts.force

  if not force then
    if not cfg.sfx_enabled then return false end
    if (event_name == "step_perfect" or event_name == "step_good") and cfg.sfx_step_cues == false then
      return false
    end
    if (event_name == "drop_early" or event_name == "drop_late" or event_name == "drop_wrong") and cfg.sfx_error_cues == false then
      return false
    end
  end

  local vol_f = tonumber(cfg.sfx_volume)
  if vol_f == nil then vol_f = 0.40 end
  local vol_pct = math.max(0, math.min(100, math.floor((vol_f * 100) + 0.5)))
  if vol_pct <= 0 and not force then return false end
  if vol_pct <= 0 and force then vol_pct = 40 end

  local step = math.max(1, math.min(16, math.floor(tonumber(step_idx) or 1)))
  _seq = _seq + 1

  local token = _session_id .. ":" .. tostring(_seq)
  _last_event = {
    token  = token,
    event  = event_name,
    volume = vol_pct,
    step   = step,
  }

  -- Skip disk I/O during headless unit tests unless explicitly forced
  if not _G.re and not (opts and opts.write_in_headless) then
    return true
  end

  local data_dir = config.get_data_dir()
  local payload = string.format("%s %s %d %d\n", token, event_name, vol_pct, step)
  return write_trigger(data_dir .. "/sfx_trigger.txt", payload)
end

function M.get_last_event()
  return _last_event
end

function M.clear_last_event()
  _last_event = nil
end

return M
