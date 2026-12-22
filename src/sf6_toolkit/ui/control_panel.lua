-- =============================================================================
-- sf6_toolkit/ui/control_panel.lua
-- REFramework ImGui Control Panel for SF6Toolkit.
-- Guided setup workflow:
--   STEP 1: Setup & Calibration (1-Button Parry/DRC Macro, KK Macro, & Character Moves)
--   STEP 2: Select Character & Combo + Session Stats
--   STEP 3: HUD & Rhythm Bar Settings
--   STEP 4: Live SF6 Telemetry & Diagnostics
-- =============================================================================

local C           = require("sf6_toolkit.core.constants")
local config      = require("sf6_toolkit.core.config")
local sfx         = require("sf6_toolkit.core.sfx")
local game_bridge = require("sf6_toolkit.core.game_bridge")
local registry    = require("sf6_toolkit.combo.registry")
local schema      = require("sf6_toolkit.combo.schema")
local tracker     = require("sf6_toolkit.combo.tracker")

local M = {}

local _selected_cat_idx = 1
local _last_cat_char_id = nil
local _diag_message = nil
local _char_switch_status = nil
local _char_switch_ok = true

local function build_category_options(ch)
  local opts = { "All" }
  local seen = { All = true }
  if ch and ch.combos then
    for _, cb in ipairs(ch.combos) do
      local cat = cb.category
      if cat and not seen[cat] then
        seen[cat] = true
        opts[#opts + 1] = cat
      end
    end
  end
  return opts
end

local function format_buttons(mask)
  if not mask or mask == 0 then return "Neutral (0x0)" end
  local dirs = {}
  for _, d in ipairs(C.DIRECTION_NAMES or {}) do
    if (mask & d.bit) ~= 0 then
      dirs[#dirs + 1] = d.label
    end
  end
  local btns = {}
  for _, b in ipairs(C.BUTTON_NAMES or {}) do
    if (mask & b.bit) ~= 0 then
      btns[#btns + 1] = b.label
    end
  end
  local parts = {}
  if #dirs > 0 then parts[#parts + 1] = table.concat(dirs, "+") end
  if #btns > 0 then parts[#parts + 1] = table.concat(btns, "+") end
  if #parts > 0 then
    return table.concat(parts, " ") .. string.format(" (0x%X)", mask)
  end
  return string.format("0x%X", mask)
end

local function format_macro_mask(mask)
  if not mask or mask == 0 then return "Not Bound" end
  return format_buttons(mask)
end

-- Safe wrapped text helper: REFramework Lua bindings do not expose imgui.text_wrapped.
local function text_wrapped_safe(str, max_chars)
  if not str or #str == 0 then return end
  max_chars = max_chars or 68
  if #str <= max_chars then
    imgui.text(str)
    return
  end
  local rem = str
  while #rem > max_chars do
    local cut = max_chars
    while cut > 1 and rem:sub(cut, cut) ~= " " do
      cut = cut - 1
    end
    if cut <= 1 then cut = max_chars end
    imgui.text(rem:sub(1, cut):match("^(.-)%s*$"))
    rem = rem:sub(cut + 1):match("^%s*(.*)")
  end
  if #rem > 0 then
    imgui.text(rem)
  end
end

local function slider_float_safe(label, val, min_v, max_v)
  if imgui.slider_float then
    return imgui.slider_float(label, val, min_v, max_v)
  elseif imgui.drag_float then
    return imgui.drag_float(label, val, 0.01, min_v, max_v)
  end
  return false, val
end

local function slider_int_safe(label, val, min_v, max_v)
  if imgui.slider_int then
    return imgui.slider_int(label, val, min_v, max_v)
  elseif imgui.drag_int then
    return imgui.drag_int(label, val, 1, min_v, max_v)
  elseif imgui.drag_float then
    local chg, fval = imgui.drag_float(label, val, 2.0, min_v, max_v)
    return chg, math.floor(fval + 0.5)
  end
  return false, val
end

local function format_ids(ids)
  if not ids or #ids == 0 then return "Unbound" end
  local parts = {}
  for i, id in ipairs(ids) do
    parts[i] = tostring(id)
  end
  return table.concat(parts, ", ")
end

local function count_uncalibrated_moves(ch, combo)
  if not ch or not combo then return 0, false end
  local seen = {}
  local missing = 0
  local uses_drc = false
  for _, step in ipairs(combo.steps) do
    if not seen[step.move] then
      seen[step.move] = true
      local mv = ch.moves[step.move]
      if mv then
        if mv.is_drc then uses_drc = true end
        if not mv.calibrated then
          missing = missing + 1
        end
      end
    end
  end
  return missing, uses_drc
end

local function draw_contents(last_snap)
  if not imgui then return end

  local cfg   = config.get()
  local state = tracker.get_state()
  local ch    = state.character
  local combo = state.combo

  imgui.text_colored("SF6Toolkit v" .. C.VERSION .. "  —  Combo Timing Trainer", C.COLORS.TEXT_GOLD)

  local missing_moves, uses_drc = count_uncalibrated_moves(ch, combo)
  if missing_moves == 0 then
    imgui.text_colored("Status: READY — All moves for this combo are calibrated!", C.COLORS.GOOD)
  else
    imgui.text_colored(
      string.format("Status: Complete STEP 1 below (%d move(s) need calibration for this combo)", missing_moves),
      C.COLORS.WARN
    )
  end
  imgui.separator()

  -- -------------------------------------------------------------------------
  -- STEP 1: Setup & Calibration (Macro Buttons + Character Moves)
  -- Always shown first so new characters & macro buttons (1-button Parry/DRC)
  -- are configured cleanly before training.
  -- -------------------------------------------------------------------------
  local step1_label = (missing_moves > 0)
    and string.format("STEP 1: Setup & Calibration (%d Needed)###step1", missing_moves)
    or  "STEP 1: Setup & Calibration (All Verified)###step1"

  if imgui.tree_node(step1_label) then
    local is_learning = (state.learn_move_key ~= nil) or (state.learn_macro_key ~= nil)

    if state.learn_status then
      imgui.text_colored(state.learn_status, is_learning and C.COLORS.WARN or C.COLORS.GOOD)
    end
    if is_learning then
      if imgui.button("Cancel Calibration") then
        tracker.cancel_learn_move()
      end
      imgui.separator()
    end

    -- 1A. Controller & Macro Button Calibration (Haute42 / Pad / Stick)
    imgui.text_colored("1A. Macro Buttons (1-Button Parry/DRC, KK, PP)", C.COLORS.TEXT_GOLD)
    text_wrapped_safe("Using a 1-button Drive Parry macro for DRC, a KK macro (Quick Dash / OD Burn), or a PP macro (OD Seismo / 6PP Tracer)? Bind it once here so early/late timing tracks your macro.")

    -- Drive Parry / DRC Macro
    local parry_lbl = format_macro_mask(cfg.macro_parry_mask)
    local parry_col = (cfg.macro_parry_mask and cfg.macro_parry_mask > 0) and C.COLORS.GOOD
      or (uses_drc and C.COLORS.WARN or C.COLORS.TEXT_MUTED)
    imgui.text_colored(string.format("  Parry / DRC Macro:  %-22s", parry_lbl), parry_col)
    imgui.same_line()
    local pb_txt = (state.learn_macro_key == "macro_parry_mask") and "Press Parry...##parry" or "Bind Macro##parry"
    if imgui.button(pb_txt) then
      tracker.start_learn_macro("macro_parry_mask", "Parry / DRC Macro")
    end
    if cfg.macro_parry_mask and cfg.macro_parry_mask > 0 then
      imgui.same_line()
      if imgui.button("Clear##parry") then
        cfg.macro_parry_mask = 0
        config.save()
      end
    end

    -- 2-Kick (KK) Macro
    local kk_lbl = format_macro_mask(cfg.macro_kk_mask)
    local kk_col = (cfg.macro_kk_mask and cfg.macro_kk_mask > 0) and C.COLORS.GOOD or C.COLORS.TEXT_MUTED
    imgui.text_colored(string.format("  2-Kick (KK) Macro:  %-22s", kk_lbl), kk_col)
    imgui.same_line()
    local kk_txt = (state.learn_macro_key == "macro_kk_mask") and "Press KK...##kk" or "Bind Macro##kk"
    if imgui.button(kk_txt) then
      tracker.start_learn_macro("macro_kk_mask", "2-Kick (KK) Macro")
    end
    if cfg.macro_kk_mask and cfg.macro_kk_mask > 0 then
      imgui.same_line()
      if imgui.button("Clear##kk") then
        cfg.macro_kk_mask = 0
        config.save()
      end
    end

    -- 2-Punch (PP) Macro (C. Viper Tracer 6PP / OD Seismo / Knuckled Pursuit)
    local pp_lbl = format_macro_mask(cfg.macro_pp_mask)
    local pp_col = (cfg.macro_pp_mask and cfg.macro_pp_mask > 0) and C.COLORS.GOOD or C.COLORS.TEXT_MUTED
    imgui.text_colored(string.format("  2-Punch (PP) Macro: %-22s", pp_lbl), pp_col)
    imgui.same_line()
    local pp_txt = (state.learn_macro_key == "macro_pp_mask") and "Press PP...##pp" or "Bind Macro##pp"
    if imgui.button(pp_txt) then
      tracker.start_learn_macro("macro_pp_mask", "2-Punch (PP) Macro")
    end
    if cfg.macro_pp_mask and cfg.macro_pp_mask > 0 then
      imgui.same_line()
      if imgui.button("Clear##pp") then
        cfg.macro_pp_mask = 0
        config.save()
      end
    end

    if last_snap then
      imgui.text_colored(
        string.format("  Live Controller Input: %s  [src: %s]",
          format_buttons(last_snap.input_mask), tostring(last_snap.input_source or "?")),
        C.COLORS.TEXT_MUTED
      )
    end

    imgui.spacing()
    imgui.separator()

    -- 1B. Character Move ActionID Calibration (Active Combo)
    if ch and combo then
      imgui.text_colored(string.format("1B. %s Moves for Active Combo", ch.name), C.COLORS.TEXT_GOLD)
      text_wrapped_safe("Click 'Learn' on any unverified move, then perform it in Training Mode. For follow-ups (Chin Buster, STOP, 6PP Tracer, PP Pursuit), perform the cancel. HJC & DRC auto-detect out of the box (optional Learn available).")

      local seen = {}
      for _, step in ipairs(combo.steps) do
        if not seen[step.move] then
          seen[step.move] = true
          local mv = ch.moves[step.move]
          if mv then
            local status_tag
            if mv.is_hjc and #(mv.action_ids or {}) == 0 then
              status_tag = "[Auto-HJC]"
            else
              status_tag = mv.calibrated and "[Verified]" or "[Needs Learn]"
            end
            local col = mv.calibrated and C.COLORS.GOOD or C.COLORS.WARN
            local id_text = (mv.is_hjc and #(mv.action_ids or {}) == 0) and "Auto (Jump)" or format_ids(mv.action_ids)
            imgui.text_colored(string.format("  %-9s %-24s ID: %-11s %s",
              mv.notation, mv.name:sub(1, 24), id_text, status_tag), col)
            imgui.same_line()
            local btn_label = (state.learn_move_key == mv.key) and ("Waiting...##" .. mv.key) or ("Learn##" .. mv.key)
            if imgui.button(btn_label) then
              tracker.start_learn_move(mv.key, false)
            end
            if mv.calibrated and not mv.is_drc then
              imgui.same_line()
              if imgui.button("+Add##" .. mv.key) then
                tracker.start_learn_move(mv.key, true)
              end
            end
          end
        end
      end

      -- Recent P1 Attacks live ring buffer (helpful for verifying cancels & DRC IDs)
      if state.recent_attacks and #state.recent_attacks > 0 then
        imgui.spacing()
        imgui.separator()
        imgui.text_colored("Recent P1 Actions (newest at bottom):", C.COLORS.TEXT_GOLD)
        for _, atk in ipairs(state.recent_attacks) do
          local known = registry.identify_action_id(ch.id, atk.action_id)
          local known_str = known and (" [" .. known.notation .. "]") or ""
          local cancel_str = atk.cancelled_from and string.format("  <-- CANCELLED from #%d", atk.cancelled_from) or ""
          local st_str = C.ACT_ST_NAMES[atk.act_st] or tostring(atk.act_st)
          imgui.text(string.format("  #%d  (%df, %s)%s%s", atk.action_id, atk.end_frame, st_str, known_str, cancel_str))
        end
      end

      imgui.spacing()
      if imgui.button("Reset " .. ch.name .. " IDs to Defaults") then
        registry.reset_character_calibrations(ch.id)
      end
    end

    imgui.tree_pop()
  end

  imgui.spacing()

  -- -------------------------------------------------------------------------
  -- STEP 2: Select Character & Combo
  -- -------------------------------------------------------------------------
  if imgui.tree_node("STEP 2: Character & Combo Selection###step2") then
    local chars = registry.list_characters()
    local char_names = {}
    local cur_char_idx = 1
    for i, c in ipairs(chars) do
      char_names[i] = c.name .. " (" .. c.controls .. ")"
      if ch and c.id == ch.id then
        cur_char_idx = i
      end
    end

    local changed_c, new_char_idx = imgui.combo("Character", cur_char_idx, char_names)
    if changed_c and chars[new_char_idx] then
      local picked = chars[new_char_idx]
      local first_combo = picked.combos[1]
      cfg.active_character = picked.id
      cfg.active_combo_id  = first_combo and first_combo.id or ""
      _selected_cat_idx = 1
      _last_cat_char_id = picked.id
      tracker.set_active_combo(cfg.active_character, cfg.active_combo_id)
      config.save()

      if cfg.auto_switch_char ~= false and picked.fighter_id then
        local ok_sw, sw_msg = game_bridge.switch_p1_fighter(picked.fighter_id)
        _char_switch_ok = ok_sw
        _char_switch_status = ok_sw
          and ("In-Game Switch: " .. picked.name .. " (" .. tostring(sw_msg) .. ")")
          or  ("In-Game Switch Skipped: " .. tostring(sw_msg))
      else
        _char_switch_status = nil
      end

      state = tracker.get_state()
      ch    = state.character
      combo = state.combo
    end

    -- Show mismatch quick-switch button if live Training P1 differs from selected SF6Toolkit character
    if ch and ch.fighter_id then
      local live_fid = game_bridge.get_p1_fighter_id()
      if live_fid ~= nil and live_fid ~= ch.fighter_id then
        imgui.text_colored(
          string.format("In-Game P1 (ID #%d) differs from %s", live_fid, ch.name),
          C.COLORS.WARN
        )
        imgui.same_line()
        if imgui.button("Switch P1 to " .. ch.name .. " Now") then
          local ok_sw, sw_msg = game_bridge.switch_p1_fighter(ch.fighter_id)
          _char_switch_ok = ok_sw
          _char_switch_status = ok_sw
            and ("In-Game Switch: " .. ch.name .. " (" .. tostring(sw_msg) .. ")")
            or  ("In-Game Switch Failed: " .. tostring(sw_msg))
        end
      end
    end
    if _char_switch_status then
      imgui.text_colored(_char_switch_status, _char_switch_ok and C.COLORS.GOOD or C.COLORS.WARN)
    end

    if ch and _last_cat_char_id ~= ch.id then
      _selected_cat_idx = 1
      _last_cat_char_id = ch.id
    end
    local cat_options = build_category_options(ch)
    if _selected_cat_idx > #cat_options then
      _selected_cat_idx = 1
    end

    local changed_cat, new_cat_idx = imgui.combo("Category Filter", _selected_cat_idx, cat_options)
    if changed_cat then
      _selected_cat_idx = new_cat_idx
    end

    local active_cat = cat_options[_selected_cat_idx]
    local combos = ch and registry.list_combos(ch.id, active_cat) or {}
    if #combos == 0 and ch then
      combos = ch.combos
    end

    local combo_names = {}
    local cur_combo_idx = 1
    for i, cb in ipairs(combos) do
      combo_names[i] = cb.name .. "  [" .. cb.difficulty .. "]"
      if combo and cb.id == combo.id then
        cur_combo_idx = i
      end
    end

    local changed_cb, new_combo_idx = imgui.combo("Active Combo", cur_combo_idx, combo_names)
    if changed_cb and combos[new_combo_idx] then
      cfg.active_combo_id = combos[new_combo_idx].id
      tracker.set_active_combo(ch.id, cfg.active_combo_id)
      config.save()
      state = tracker.get_state()
      combo = state.combo
    end

    if ch and combo then
      imgui.spacing()
      imgui.text_colored("Route: " .. schema.format_notation(combo, ch.moves), C.COLORS.PERFECT)
      text_wrapped_safe(combo.description)
      imgui.text("Cost: " .. combo.meter_cost .. "   |   Category: " .. combo.category)

      local req_counter = schema.resolve_counter_mode(combo)
      if req_counter == "punish" then
        local pc_tag = cfg.auto_dummy_counter and "PUNISH COUNTER (Auto-Set on Dummy)" or "PUNISH COUNTER (Auto-Set Off)"
        imgui.text_colored("Dummy Counter: " .. pc_tag, C.COLORS.TEXT_GOLD)
      else
        imgui.text_colored("Dummy Counter: Normal Hit", C.COLORS.TEXT_MUTED)
      end

      local st = state.stats
      local pct = st.attempts > 0 and math.floor((st.completed / st.attempts) * 100) or 0
      imgui.text(string.format("Session: %d / %d (%d%%)   |   Streak: %d (Best: %d)",
        st.completed, st.attempts, pct, st.streak, st.best_streak))

      if imgui.button("Reset Session Stats") then
        tracker.reset_stats()
      end
      imgui.same_line()
      if imgui.button("Reset Current Attempt") then
        tracker.reset_attempt()
      end
    end

    imgui.tree_pop()
  end

  imgui.spacing()

  -- -------------------------------------------------------------------------
  -- STEP 3: HUD Display, Rhythm Bar & Sound Settings
  -- -------------------------------------------------------------------------
  if imgui.tree_node("STEP 3: HUD, Rhythm Bar & Sound Settings###step3") then
    local chg = false
    local v

    v, cfg.hud_visible = imgui.checkbox("Show On-Screen HUD", cfg.hud_visible); chg = chg or v
    v, cfg.show_playhead = imgui.checkbox("Show Live Sweeping Beat Playhead", cfg.show_playhead); chg = chg or v
    v, cfg.show_ghost_markers = imgui.checkbox("Show Last-5 Attempt Ghost Markers", cfg.show_ghost_markers); chg = chg or v
    v, cfg.show_step_history = imgui.checkbox("Show Per-Step Frame Delta Strip", cfg.show_step_history); chg = chg or v
    v, cfg.auto_switch_char = imgui.checkbox("Auto-Switch P1 Fighter in Training Mode", cfg.auto_switch_char ~= false); chg = chg or v
    local chg_pc
    chg_pc, cfg.auto_dummy_counter = imgui.checkbox("Auto-Set Dummy Counter State (Punish Counter combos)", cfg.auto_dummy_counter)
    if chg_pc then
      chg = true
      tracker.sync_dummy_settings(true)
    end
    v, cfg.show_window_overlay = imgui.checkbox("Pop Out Control Panel Window", cfg.show_window_overlay); chg = chg or v

    v, cfg.hud_x = slider_float_safe("HUD X Position", cfg.hud_x, 0.0, 0.80); chg = chg or v
    v, cfg.hud_y = slider_float_safe("HUD Y Position", cfg.hud_y, 0.0, 0.85); chg = chg or v
    v, cfg.hud_width = slider_int_safe("HUD Width (px)", math.floor(cfg.hud_width), 420, 780); chg = chg or v
    v, cfg.feedback_hold_sec = slider_float_safe("Feedback Hold (sec)", cfg.feedback_hold_sec, 1.0, 6.0); chg = chg or v

    imgui.spacing()
    imgui.separator()
    imgui.text_colored("Sound Effects (Subtle Audio Feedback):", C.COLORS.TEXT_GOLD)
    if sfx.is_plugin_ready() then
      imgui.text_colored("Audio Engine: Active (sf6_toolkit_audio.dll)", C.COLORS.GOOD)
    else
      imgui.text_colored("Audio Engine: Restart SF6 once to load sf6_toolkit_audio.dll", C.COLORS.WARN)
    end

    v, cfg.sfx_enabled = imgui.checkbox("Enable Sound Effects", cfg.sfx_enabled ~= false); chg = chg or v
    v, cfg.sfx_step_cues = imgui.checkbox("Soft Chime on Each Correct Step", cfg.sfx_step_cues ~= false); chg = chg or v
    v, cfg.sfx_error_cues = imgui.checkbox("Soft Low Cue on Incorrect / Dropped Action", cfg.sfx_error_cues ~= false); chg = chg or v

    local vol_pct = math.floor(((tonumber(cfg.sfx_volume) or 0.40) * 100) + 0.5)
    local chg_vol, new_vol_pct = slider_int_safe("SFX Volume (%)", vol_pct, 0, 100)
    if chg_vol then
      cfg.sfx_volume = math.max(0.0, math.min(1.0, new_vol_pct / 100.0))
      chg = true
    end

    if imgui.button("Test Correct Step") then
      sfx.play("step_perfect", 3, { force = true })
    end
    imgui.same_line()
    if imgui.button("Test Complete") then
      sfx.play("combo_complete", 5, { force = true })
    end
    imgui.same_line()
    if imgui.button("Test Incorrect") then
      sfx.play("drop_late", 3, { force = true })
    end

    imgui.spacing()
    if imgui.button("Save Settings") or chg then
      config.save()
    end

    imgui.tree_pop()
  end

  -- -------------------------------------------------------------------------
  -- STEP 4: Live SF6 Telemetry & Diagnostics
  -- -------------------------------------------------------------------------
  if imgui.tree_node("Live SF6 Battle Telemetry & Diagnostics###step4") then
    if not last_snap then
      imgui.text_colored("Status: Waiting for Training Mode / Active Match...", C.COLORS.WARN)
    else
      local p1 = last_snap.p1
      local p2 = last_snap.p2
      local known_mv = ch and registry.identify_action_id(ch.id, p1.action_id)
      local mv_label = known_mv and (known_mv.notation .. " (" .. known_mv.name .. ")") or "Unmapped"
      local st_name = C.ACT_ST_NAMES[p1.act_st] or tostring(p1.act_st)

      imgui.text_colored("Status: Connected to gBattle", C.COLORS.GOOD)
      imgui.text(string.format("Battle Frame: %d (%s)", last_snap.battle_frame, last_snap.is_native_clock and "Native" or "Fallback"))
      imgui.text(string.format("P1 ActionID: %d  [%s]  State: %s", p1.action_id, mv_label, st_name))
      imgui.text(string.format("P1 Frame: %d / %d  (Margin: %d | Actionable: %d)",
        p1.action_frame, p1.end_frame, p1.margin_frame, p1.actionable_frame))
      imgui.text(string.format("P1 HitStop: %d / %d   |   Drive: %d   |   Super: %d",
        p1.hit_stop, p1.hit_stop_org, p1.drive, p1.super_gauge))
      imgui.text(string.format("P2 ActionID: %d   |   Hitstun: %d   |   Blockstun: %d",
        p2.action_id, p2.damage_time, p2.guard_time))
      imgui.text(string.format("Combo Count: %d   |   P1 Input: %s  [src: %s]",
        last_snap.combo_count, format_buttons(last_snap.input_mask), tostring(last_snap.input_source or "?")))
      imgui.text("Tracker Phase: " .. tostring(state.phase) .. " (Step " .. tostring(state.step_idx) .. ")")
      local live_counter = game_bridge.get_dummy_counter_mode()
      if live_counter then
        imgui.text("Dummy Counter State (Live): " .. tostring(live_counter))
      end
    end

    imgui.spacing()
    if imgui.button("Dump gBattle Diagnostics to File") then
      local dump = game_bridge.build_diagnostic_dump()
      local ok = config.write_debug_dump(dump)
      _diag_message = ok and ("Saved to reframework/data/" .. config.get_data_dir() .. "/debug_dump.txt") or "Failed to write dump!"
    end
    if _diag_message then
      imgui.text_colored(_diag_message, C.COLORS.TEXT_GOLD)
    end

    imgui.tree_pop()
  end
end

function M.draw_script_ui(last_snap)
  if not imgui then return end
  if imgui.tree_node("SF6Toolkit — Combo Timing Trainer") then
    draw_contents(last_snap)
    imgui.tree_pop()
  end
end

function M.draw_floating_window(last_snap)
  if not imgui then return end
  local cfg = config.get()
  if not cfg.show_window_overlay then return end

  local open = imgui.begin_window("SF6Toolkit — Combo Trainer", true)
  if open then
    draw_contents(last_snap)
  end
  imgui.end_window()
  if not open then
    cfg.show_window_overlay = false
    config.save()
  end
end

return M
