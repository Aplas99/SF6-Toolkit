-- =============================================================================
-- sf6_toolkit/init.lua
-- Main SF6Toolkit bootstrapper & REFramework lifecycle manager.
-- Registers character modules, wires the 60Hz combo tracker, HUD overlay, and
-- ImGui Control Panel.
-- =============================================================================

local C             = require("sf6_toolkit.core.constants")
local config        = require("sf6_toolkit.core.config")
local game_bridge   = require("sf6_toolkit.core.game_bridge")
local registry      = require("sf6_toolkit.combo.registry")
local tracker       = require("sf6_toolkit.combo.tracker")
local hud_overlay   = require("sf6_toolkit.ui.hud_overlay")
local control_panel = require("sf6_toolkit.ui.control_panel")

-- Registered character modules (add new characters here as SF6Toolkit grows)
local CHARACTER_MODULES = {
  "sf6_toolkit.characters.ken.init",
  "sf6_toolkit.characters.c_viper.init",
}

local M = {}

local _started     = false
local _last_snap   = nil
local _logged_errs = {}

local function log_info(msg)
  local full = "[" .. C.TOOLKIT_NAME .. "] " .. tostring(msg)
  if _G.log and log.info then
    pcall(log.info, full)
  end
end

-- Log each unique runtime error once to REFramework log (never spam modal re.msg popups!)
local function log_error_once(msg)
  local key = tostring(msg)
  if _logged_errs[key] then return end
  _logged_errs[key] = true
  local full = "[" .. C.TOOLKIT_NAME .. "] " .. key
  if _G.log and log.error then
    pcall(log.error, full)
  elseif _G.log and log.info then
    pcall(log.info, full)
  end
end

local function register_all_characters()
  for _, mod_name in ipairs(CHARACTER_MODULES) do
    local ok, mod = pcall(require, mod_name)
    if ok and mod and mod.register then
      local ok_reg, err = pcall(mod.register)
      if not ok_reg then
        log_error_once("Failed to register character module '" .. mod_name .. "': " .. tostring(err))
      end
    else
      log_error_once("Failed to load character module '" .. mod_name .. "': " .. tostring(mod))
    end
  end
end

function M.start(data_dir)
  if _started then return end
  _started = true

  config.init(data_dir)
  register_all_characters()

  local cfg = config.get()
  local ch = registry.get_character(cfg.active_character) or registry.list_characters()[1]
  if ch then
    local cb = registry.get_combo(ch.id, cfg.active_combo_id)
    cfg.active_character = ch.id
    cfg.active_combo_id  = cb and cb.id or ""
    tracker.set_active_combo(cfg.active_character, cfg.active_combo_id)
  end

  if not _G.re then
    log_info("Loaded outside REFramework (headless/test mode).")
    return
  end

  -- 1. Per-frame battle polling, combo tracking & HUD draw
  re.on_frame(function()
    local ok_poll, snap = pcall(game_bridge.poll_snapshot)
    if ok_poll and snap then
      local returned_from_reload = (_last_snap == nil)
      _last_snap = snap
      if returned_from_reload or tracker.needs_dummy_sync() then
        pcall(tracker.sync_dummy_settings, returned_from_reload)
      end
      if snap.is_new_tick then
        local ok_upd, err = pcall(tracker.update, snap)
        if not ok_upd then
          log_error_once("Tracker error: " .. tostring(err))
        end
      end
    else
      if _last_snap ~= nil then
        -- Battle temporarily unloaded (e.g. Training Mode character reload): reset active attempt cleanly
        pcall(tracker.reset_attempt)
      end
      _last_snap = nil
    end

    local ok_hud, err_hud = pcall(hud_overlay.render, _last_snap ~= nil)
    if not ok_hud then
      log_error_once("HUD render error: " .. tostring(err_hud))
    end

    -- Optional popped-out floating ImGui control window
    pcall(control_panel.draw_floating_window, _last_snap)
  end)

  -- 2. REFramework Script Generated UI panel (Insert key -> Script Generated UI)
  re.on_draw_ui(function()
    local ok_ui, err_ui = pcall(control_panel.draw_script_ui, _last_snap)
    if not ok_ui then
      log_error_once("UI error: " .. tostring(err_ui))
    end
  end)

  -- 3. Clean cache reset on REFramework script reload
  if re.on_script_reset then
    re.on_script_reset(function()
      game_bridge.clear_cache()
      tracker.reset_attempt()
      _last_snap = nil
      _logged_errs = {}
    end)
  end

  log_info("Loaded v" .. C.VERSION .. " successfully (Active: " .. tostring(cfg.active_character) .. " / " .. tostring(cfg.active_combo_id) .. ")")
end

return M
