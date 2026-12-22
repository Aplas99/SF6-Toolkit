-- =============================================================================
-- sf6_toolkit/combo/tracker.lua
-- Real-time 60Hz combo execution state machine & drop diagnostic engine.
-- Watches P1 & P2 snapshots, tracks progress through the selected combo route,
-- computes exact frame deltas via timing_math, maintains last-5 ghost markers
-- per transition, and powers 1-click in-game ActionID calibration.
-- =============================================================================

local C           = require("sf6_toolkit.core.constants")
local config      = require("sf6_toolkit.core.config")
local sfx         = require("sf6_toolkit.core.sfx")
local game_bridge = require("sf6_toolkit.core.game_bridge")
local registry    = require("sf6_toolkit.combo.registry")
local schema      = require("sf6_toolkit.combo.schema")
local timing_math = require("sf6_toolkit.combo.timing_math")

local M = {}

-- State machine phases
local PHASE = {
  IDLE         = "IDLE",         -- Waiting for Step 1 to begin
  IN_STEP      = "IN_STEP",      -- Currently executing step N; waiting for hit / cancel / link
  RECOVERY_GAP = "RECOVERY_GAP", -- Step N finished recovery; waiting briefly for link or late follow-up
  COMPLETED    = "COMPLETED",    -- Full combo landed!
  DROPPED      = "DROPPED",      -- Combo dropped at step N+1
}

M.PHASE = PHASE

-- Active tracker state
local _char_id       = "ken"
local _combo_id      = "ken_bnb_tc_dp"
local _phase         = PHASE.IDLE
local _step_idx      = 0           -- index of current step being executed (1..#steps)
local _failed_step   = nil         -- step index where drop occurred

-- Per-step timing telemetry
local _step_start_battle_frame = 0
local _step_hit_battle_frame   = nil
local _step_hit_action_frame   = nil
local _step_hitstop_total      = 0
local _step_connected          = false
local _step_was_blocked        = false
local _step_actionable_frame   = 0
local _step_recovery_end_bf    = nil -- battle frame when Move A finished recovery
local _step_link_slack         = 2
local _step_drive_at_start     = C.DRIVE_GAUGE_MAX
local _step_combo_at_start     = 0
local _step_last_hit_combo     = 0
local _step_hits_seen          = 0
local _step_last_act_id        = -1

-- Raw button press capture during current transition
local _early_press_bf          = nil -- battle frame of earliest matching button press
local _last_press_bf           = nil -- battle frame of most recent matching button press
local _last_press_mask         = 0   -- input_mask on most recent matching button press

-- Results & rolling history
local _last_result             = nil -- latest TimingResult for HUD banner + marker
local _last_result_time        = 0   -- os.clock() timestamp
local _live_playhead           = nil -- live playhead table while mid-combo
local _attempt_deltas          = {}  -- { { label, delta_label, grade }, ... } for current attempt
local _ghost_history           = {}  -- [transition_key] = { marker_rel1, ... } (max 5)
local _stats                   = { attempts = 0, completed = 0, streak = 0, best_streak = 0 }

-- Calibration ("Learn Move ID" & "Bind Macro Button") + Recent Attacks telemetry
local _learn_move_key          = nil
local _learn_append            = false
local _learn_macro_key         = nil
local _learn_macro_label       = nil
local _learn_status            = nil
local _learn_awaiting_cancel   = false
local _learn_prev_id           = -1
local _learn_last_btn_mask     = 0
local _recent_attacks          = {} -- ring buffer of last 6 attacks: { action_id, end_frame, act_st, cancelled_from }
local _prev_p1_action_id       = -1
local _prev_p1_action_frame    = 0
local _prev_p1_end_frame       = 0
local _prev_p1_act_st          = C.ACT_ST.NONE
local _prev_p1_was_attack      = false
local _prev_p2_dmg_time        = 0
local _prev_p2_guard_time      = 0
local _prev_combo_count        = 0
local _last_attack_btn_mask    = 0
local _last_attack_dir_mask    = 0
local _last_attack_bf          = -999
local _pending_dummy_sync      = true
local _applied_counter_mode    = nil
local _trace_lines             = {}
local _trace_max_lines         = 120

local function trace_event(tag, snap, extra)
  local p1 = snap and snap.p1
  local p2 = snap and snap.p2
  local ch, combo = nil, nil
  if _char_id then
    ch = registry.get_character(_char_id)
    combo = ch and registry.get_combo(_char_id, _combo_id)
  end
  local st1 = p1 and (C.ACT_ST_NAMES[p1.act_st] or tostring(p1.act_st)) or "?"
  local st2 = p2 and (C.ACT_ST_NAMES[p2.act_st] or tostring(p2.act_st)) or "?"
  local line = string.format(
    "[%s] bf=%s phase=%s step=%d/%d | p1: id=%s st=%s fr=%s/%s(act=%s) hs=%s hj=%s | p2: dmg=%s grd=%s st=%s | combo=%s | in=0x%X%s",
    tostring(tag),
    tostring(snap and snap.battle_frame or -1),
    tostring(_phase),
    _step_idx,
    combo and #combo.steps or 0,
    tostring(p1 and p1.action_id or -1),
    st1,
    tostring(p1 and p1.action_frame or 0),
    tostring(p1 and p1.end_frame or 0),
    tostring(p1 and p1.actionable_frame or 0),
    tostring(p1 and p1.hit_stop or 0),
    tostring(p1 and p1.high_jump_flag or false),
    tostring(p2 and p2.damage_time or 0),
    tostring(p2 and p2.guard_time or 0),
    st2,
    tostring(snap and snap.combo_count or 0),
    snap and snap.input_mask or 0,
    extra and (" | " .. tostring(extra)) or ""
  )
  _trace_lines[#_trace_lines + 1] = line
  if #_trace_lines > _trace_max_lines then
    table.remove(_trace_lines, 1)
  end
end

local function flush_trace()
  if #_trace_lines > 0 then
    pcall(config.write_combo_trace, table.concat(_trace_lines, "\n") .. "\n")
  end
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function now_sec()
  return os and os.clock and os.clock() or 0
end

local function get_active_char_and_combo()
  local ch = registry.get_character(_char_id)
  if not ch then return nil, nil end
  local combo = registry.get_combo(_char_id, _combo_id)
  return ch, combo
end

local function is_attack_state(p1)
  local st = p1.act_st
  return st == C.ACT_ST.ATCK
    or st == C.ACT_ST.SPECIAL
    or st == C.ACT_ST.SUPER
    or st == C.ACT_ST.JUMP_NORM
end

local function is_landing_state(p1)
  local st = p1.act_st
  return st == C.ACT_ST.ATCK_LAND
    or st == C.ACT_ST.JUMP_LAND
end

local function is_p2_juggled(snap)
  if not snap or not snap.p2 then return false end
  return (snap.p2.act_st == C.ACT_ST.DAMAGE) and ((snap.combo_count or 0) > 0)
end

local function list_contains(list, val)
  if type(list) ~= "table" or val == nil then return false end
  for _, item in ipairs(list) do
    if item == val then return true end
  end
  return false
end

local function is_idle_or_neutral(p1)
  local st = p1.act_st
  return st == C.ACT_ST.STAND
    or st == C.ACT_ST.SIT
    or st == C.ACT_ST.SITD
    or st == C.ACT_ST.WALK
    or st == C.ACT_ST.DUCK_WALK
    or st == C.ACT_ST.FOOTWORK
    or st == C.ACT_ST.STAND_TURN
    or st == C.ACT_ST.SIT_TURN
end

local function is_drc_transition(snap, prev_drive)
  local p1 = snap.p1
  local drive_spent = (prev_drive or p1.drive) - p1.drive
  local is_dash_st = (p1.act_st == C.ACT_ST.DASH or p1.act_st == C.ACT_ST.KDASH)

  -- 0. SF6 universal Drive Rush Cancel ActionID (#501)
  if p1.action_id == 501 then
    return true
  end

  -- 1. Direct cancel out of a connecting attack into Dash/Rush state
  --    (works even when Training Mode Drive Gauge is set to Full / Never Drain!)
  if is_dash_st and _step_connected and p1.action_id ~= _step_last_act_id then
    return true
  end

  -- 2. Significant Drive gauge spend (DRC spends 3 bars = 30,000; threshold 10,000 handles partial ticks)
  if drive_spent >= 10000 and p1.action_id ~= _step_last_act_id then
    return true
  end

  return false
end

local function is_hjc_prejump_variant(snap)
  local p1 = snap and snap.p1
  if not p1 or p1.action_id < 0 or p1.action_id == _step_last_act_id then return false end
  -- Capcom encodes C. Viper's High Jump prejump as a short ACT_ST.SPECIAL (~7f, e.g. #1037 for 2~9)
  -- before transitioning into airborne jump. Never hijack an ID calibrated to another move!
  if p1.act_st == C.ACT_ST.SPECIAL and p1.end_frame >= 4 and p1.end_frame <= 12 then
    local cal_other = registry.identify_calibrated_action_id(_char_id, p1.action_id)
    if not cal_other or cal_other.is_hjc then
      return true
    end
  end
  return false
end

local function is_hjc_transition(snap, prev_drive)
  local p1 = snap.p1
  local is_jump_st = (p1.act_st == C.ACT_ST.JUMP)
    or (p1.high_jump_flag == true and not is_attack_state(p1))
    or is_hjc_prejump_variant(snap)
  if not is_jump_st then
    return false
  end

  -- 1. Direct cancel from a connecting move into Jump / High Jump prejump state
  --    Works for BOTH Neutral (2~8) and Forward (2~9) High Jump, even with
  --    Infinite Drive in Training Mode or during SA1 Install (0 Drive cost)!
  if (_step_connected or (snap.p2 and snap.p2.damage_time > 0) or (snap.combo_count > _step_combo_at_start))
     and p1.action_id ~= _step_last_act_id then
    return true
  end

  -- 2. Late jump during RECOVERY_GAP (so missed HJC reports exact +Nf LATE cancel drop!)
  if _phase == PHASE.RECOVERY_GAP then
    return true
  end

  return false
end

local function is_chain_variant_match(ch, next_step, next_mv, snap)
  if not next_step or next_step.transition ~= C.TRANSITION.CHAIN then return false end
  if not next_mv or not _step_connected then return false end
  local p1 = snap.p1
  if not p1 or p1.act_st ~= C.ACT_ST.ATCK or p1.action_id < 0 then return false end
  if p1.action_id == _step_last_act_id then return false end

  -- Never hijack an ActionID already calibrated to a different move!
  local cal_other = registry.identify_calibrated_action_id(_char_id, p1.action_id)
  if cal_other and cal_other.key ~= next_mv.key then
    return false
  end

  -- Verify player input matches expected light button + crouch/stand posture
  local bf = snap.battle_frame or 0
  local has_recent_press = (_last_press_bf ~= nil) and ((bf - _last_press_bf) <= 8)
  local mask_to_check = has_recent_press and _last_press_mask or (snap.input_mask or 0)

  local btn_ok = has_recent_press
  if not btn_ok and next_mv.input_buttons and #next_mv.input_buttons > 0 then
    for _, bit in ipairs(next_mv.input_buttons) do
      if (mask_to_check & bit) ~= 0 then
        btn_ok = true
        break
      end
    end
  end
  if not btn_ok then return false end

  local prefix = next_mv.key:sub(1, 3)
  if prefix == "CR." and (mask_to_check & C.KEY_FLAG.LEVER_DOWN) == 0 then
    return false
  elseif prefix == "ST." and (mask_to_check & C.KEY_FLAG.LEVER_DOWN) ~= 0 then
    return false
  end

  return true
end

local function is_super_variant_match(ch, next_step, next_mv, snap)
  if not next_mv or next_mv.category ~= "super" then return false end
  if not _step_connected then return false end
  local p1 = snap.p1
  if not p1 or p1.act_st ~= C.ACT_ST.SUPER or p1.action_id < 0 then return false end
  if p1.action_id == _step_last_act_id then return false end

  -- Never hijack an ActionID already calibrated to a DIFFERENT Super Art (e.g. SA1 vs SA2)!
  local cal_other = registry.identify_calibrated_action_id(_char_id, p1.action_id)
  if cal_other and cal_other.key ~= next_mv.key then
    return false
  end

  return true
end

local function is_hjc_air_continuation(ch, cur_mv, snap)
  local p1 = snap and snap.p1
  if not p1 or p1.action_id < 0 then return false end
  if p1.act_st == C.ACT_ST.JUMP then return true end

  -- Check declared airborne High Jump ActionIDs on HJC move (e.g. C. Viper #1022, #1023, #1024)
  local hjc_mv = (cur_mv and cur_mv.is_hjc) and cur_mv or (ch and ch.moves and ch.moves["HJC"])
  if hjc_mv and list_contains(hjc_mv.air_continuation_ids, p1.action_id) then
    return true
  end

  local cal_other = registry.identify_calibrated_action_id(_char_id, p1.action_id)
  if cal_other and not cal_other.is_hjc then
    return false
  end

  if p1.high_jump_flag == true then
    return true
  end

  -- Generic SF6 High Jump prejump -> airborne liftoff detection:
  -- Prejump ended naturally (~fr 5 of 7f) and transitioned into an unmapped ~36-45f SPECIAL with no attack button pressed!
  if p1.act_st == C.ACT_ST.SPECIAL
     and _prev_p1_end_frame >= 4 and _prev_p1_end_frame <= 12
     and _prev_p1_action_frame >= (_prev_p1_end_frame - 2)
     and p1.end_frame >= 35 and p1.end_frame <= 45
     and ((snap.input_mask or 0) & C.ALL_ATTACK_BUTTONS) == 0 then
    return true
  end

  return false
end

local function is_hjc_internal_id(ch, p1)
  if not ch or not p1 then return false end
  local hjc_mv = ch.moves and ch.moves["HJC"]
  if not hjc_mv then return false end
  if registry.matches_move_id(hjc_mv, p1.action_id) then return true end
  if list_contains(hjc_mv.air_continuation_ids, p1.action_id) then return true end
  if p1.act_st == C.ACT_ST.SPECIAL and p1.end_frame >= 4 and p1.end_frame <= 12 then
    local cal = registry.identify_calibrated_action_id(_char_id, p1.action_id)
    if not cal or cal.is_hjc then return true end
  end
  return false
end

local function is_aerial_hjc_variant_match(ch, cur_mv, next_step, next_mv, snap)
  if not cur_mv or not cur_mv.is_hjc then return false end
  if not next_step or next_step.transition ~= C.TRANSITION.AIR_CANCEL then return false end
  if not next_mv or not next_mv.is_aerial then return false end
  local p1 = snap and snap.p1
  if not p1 or p1.action_id < 0 or p1.action_id == _step_last_act_id then return false end
  if is_hjc_air_continuation(ch, cur_mv, snap) then return false end
  if next_mv.expected_act_st and p1.act_st ~= next_mv.expected_act_st then return false end

  -- Must be airborne (past prejump) so we don't accidentally learn an early grounded move!
  local bf = snap.battle_frame or 0
  local elapsed = bf - (_step_hit_battle_frame or _step_start_battle_frame)
  local geom = timing_math.compute_cancel_window(next_step.transition, 0, next_step)
  if elapsed < geom.win_start then return false end

  -- Never hijack an ActionID already calibrated to a different move!
  local cal_other = registry.identify_calibrated_action_id(_char_id, p1.action_id)
  if cal_other and cal_other.key ~= next_mv.key then return false end

  -- Verify button press/hold matches the expected aerial move (e.g. HK for j.H.BURN, MK for j.M.BURN)
  local has_recent_press = (_last_press_bf ~= nil) and ((bf - _last_press_bf) <= 8)
  if not has_recent_press and next_mv.input_buttons and #next_mv.input_buttons > 0 then
    local mask = snap.input_mask or 0
    for _, bit in ipairs(next_mv.input_buttons) do
      if (mask & bit) ~= 0 then
        has_recent_press = true
        break
      end
    end
  end
  return has_recent_press
end

local function is_special_variant_match(ch, next_step, next_mv, snap)
  if not next_mv or next_mv.category ~= "special" then return false end
  if not _step_connected then return false end
  -- Only multi-button / any-strength specials (OD PP/KK, 6PP Tracer, PP Pursuit, 214K Focus) have button-combo ID variants!
  -- Single-strength specials (L.THUNDER, M.THUNDER, H.THUNDER, L.SEISMO, j.M.BURN, j.H.BURN) stay strictly distinct.
  if not next_mv.input_buttons or #next_mv.input_buttons < 2 then return false end
  if not next_mv.calibrated or not next_mv.action_ids or #next_mv.action_ids == 0 then return false end

  local p1 = snap.p1
  if not p1 or p1.act_st ~= C.ACT_ST.SPECIAL or p1.action_id < 0 then return false end
  if p1.action_id == _step_last_act_id then return false end

  -- Never hijack an ActionID already calibrated to a different move!
  local cal_other = registry.identify_calibrated_action_id(_char_id, p1.action_id)
  if cal_other and cal_other.key ~= next_mv.key then
    return false
  end

  -- SF6 assigns button-combo variants of the same OD/any-strength special consecutively
  -- (e.g. C. Viper OD Seismo: 971 = LP+MP, 972 = LP+HP, 973 = MP+HP).
  -- Require proximity within +/- 4 of an existing calibrated ID for this move.
  local near_known = false
  for _, known_id in ipairs(next_mv.action_ids) do
    if math.abs(p1.action_id - known_id) <= 4 then
      near_known = true
      break
    end
  end
  if not near_known then return false end

  return true
end

local function matches_step_move(ch, mv, snap, prev_drive)
  if not mv then return false end
  -- 1. Direct ActionID match (calibrated or default)
  if registry.matches_move_id(mv, snap.p1.action_id) then
    return true
  end
  -- 2. Dedicated Drive Rush Cancel heuristic fallback (works out-of-the-box + with 1-button Parry macro!)
  if mv.is_drc and is_drc_transition(snap, prev_drive) then
    return true
  end
  -- 3. Dedicated High Jump Cancel heuristic fallback (catches both 2~8 Neutral & 2~9 Forward HJC!)
  if mv.is_hjc and is_hjc_transition(snap, prev_drive) then
    return true
  end
  return false
end

local function button_matches_move(mv, snap)
  local just_pressed = snap and snap.just_pressed or 0
  local input_mask   = snap and snap.input_mask or 0
  if just_pressed == 0 then return false end

  -- 1. Check user-calibrated macro button first (e.g., 1-button Parry/DRC macro or KK macro)
  if mv and mv.macro_key then
    local cfg = config.get()
    local macro_mask = cfg and tonumber(cfg[mv.macro_key]) or 0
    if macro_mask > 0 then
      if (input_mask & macro_mask) == macro_mask and (just_pressed & macro_mask) ~= 0 then
        return true
      end
    end
  end

  -- 2. Check standard Classic button hints
  if mv and mv.input_buttons and #mv.input_buttons > 0 then
    -- For multi-button mechanics like DRC (MP+MK), match if BOTH pressed or either macro-triggered
    for _, bit in ipairs(mv.input_buttons) do
      if (just_pressed & bit) ~= 0 then
        return true
      end
    end
    return false
  end
  return (just_pressed & C.ALL_ATTACK_BUTTONS) ~= 0
end

local function record_ghost(combo_id, step_index, marker_rel)
  if marker_rel == nil then return end
  local key = tostring(combo_id) .. ":" .. tostring(step_index)
  local list = _ghost_history[key]
  if not list then
    list = {}
    _ghost_history[key] = list
  end
  list[#list + 1] = marker_rel
  if #list > 5 then
    table.remove(list, 1)
  end
end

local function set_result(combo, step_index, res)
  _last_result = res
  _last_result_time = now_sec()
  if combo and step_index then
    record_ghost(combo.id, step_index, res.marker_rel)
  end
  _attempt_deltas[#_attempt_deltas + 1] = {
    step_index  = step_index,
    from_name   = res.from_name,
    to_name     = res.to_name,
    delta_label = res.delta_label,
    grade       = res.grade,
    connected   = res.connected,
  }
  if res and res.connected then
    local pitch_step = math.max(1, (step_index or 2) - 1)
    if res.grade == C.GRADE.PERFECT then
      sfx.play("step_perfect", pitch_step)
    else
      sfx.play("step_good", pitch_step)
    end
  end
end

local function begin_step(idx, snap, combo)
  _phase                  = PHASE.IN_STEP
  _step_idx               = idx
  _failed_step            = nil
  _step_start_battle_frame = snap.battle_frame
  _step_hit_battle_frame  = nil
  _step_hit_action_frame  = nil
  _step_hitstop_total     = 0
  _step_connected         = false
  _step_was_blocked       = false
  _step_actionable_frame  = snap.p1.actionable_frame
  _step_recovery_end_bf   = nil
  _step_link_slack        = 2
  _step_drive_at_start    = snap.p1.drive
  _step_combo_at_start    = snap.combo_count
  _step_last_hit_combo    = snap.combo_count
  _step_hits_seen         = 0
  _step_last_act_id       = snap.p1.action_id
  _early_press_bf         = nil
  _last_press_bf          = nil
  _last_press_mask        = 0

  if idx == 1 then
    _attempt_deltas = {}
    _stats.attempts = _stats.attempts + 1
    _trace_lines = {}
  end
  trace_event("BEGIN_STEP_" .. tostring(idx), snap, combo and combo.id or "")
end

local function finish_combo(combo)
  _phase = PHASE.COMPLETED
  _live_playhead = nil
  _stats.completed = _stats.completed + 1
  _stats.streak = _stats.streak + 1
  if _stats.streak > _stats.best_streak then
    _stats.best_streak = _stats.streak
  end
  _trace_lines[#_trace_lines + 1] = "[COMPLETE] " .. tostring(combo and combo.id or "")
  flush_trace()
  sfx.play("combo_complete", combo and combo.steps and #combo.steps or 1)
end

local function describe_pressed_move(identified, snap)
  -- 1. Catalogued move name (calibrated, default, or default variant)
  if identified then
    if identified.name and #identified.name > 0 then
      return identified.name
    end
    if identified.notation and #identified.notation > 0 then
      return identified.notation
    end
  end

  local p1 = snap and snap.p1
  local st = p1 and p1.act_st or C.ACT_ST.NONE
  local aid = p1 and p1.action_id or -1
  local bf = snap and snap.battle_frame or 0

  -- 2. Universal SF6 system states / ActionIDs
  if aid == 501 then return "Drive Rush Cancel" end
  if st == C.ACT_ST.PARRY then return "Drive Parry" end
  if st == C.ACT_ST.CATCH or st == C.ACT_ST.HOLD then return "Throw" end
  if st == C.ACT_ST.DASH or st == C.ACT_ST.KDASH then return "Drive Rush / Dash" end

  -- 3. Infer human-readable move name from live/buffered button press (within 6f)
  local btn_mask = 0
  local dir_mask = 0
  local cur_in = snap and snap.input_mask or 0
  local cur_jp = snap and snap.just_pressed or 0
  if (cur_jp & C.ALL_ATTACK_BUTTONS) ~= 0 then
    btn_mask = (cur_in & C.ALL_ATTACK_BUTTONS)
    if btn_mask == 0 then btn_mask = (cur_jp & C.ALL_ATTACK_BUTTONS) end
    dir_mask = cur_in & 0x0F
  elseif (bf - _last_attack_bf) <= 6 and _last_attack_btn_mask ~= 0 then
    btn_mask = _last_attack_btn_mask
    dir_mask = _last_attack_dir_mask
  elseif (cur_in & C.ALL_ATTACK_BUTTONS) ~= 0 then
    btn_mask = cur_in & C.ALL_ATTACK_BUTTONS
    dir_mask = cur_in & 0x0F
  end

  local K = C.KEY_FLAG
  if btn_mask ~= 0 then
    -- Common 2-button SF6 system combos
    if (btn_mask & (K.LP | K.LK)) == (K.LP | K.LK) and st ~= C.ACT_ST.SPECIAL and st ~= C.ACT_ST.SUPER then
      return "Throw"
    end
    if (btn_mask & (K.MP | K.MK)) == (K.MP | K.MK) and st ~= C.ACT_ST.SPECIAL and st ~= C.ACT_ST.SUPER then
      return "Drive Parry"
    end
    if (btn_mask & (K.HP | K.HK)) == (K.HP | K.HK) and st ~= C.ACT_ST.SPECIAL and st ~= C.ACT_ST.SUPER then
      return "Drive Impact"
    end

    local p_count = ((btn_mask & K.LP) ~= 0 and 1 or 0)
      + ((btn_mask & K.MP) ~= 0 and 1 or 0)
      + ((btn_mask & K.HP) ~= 0 and 1 or 0)
    local k_count = ((btn_mask & K.LK) ~= 0 and 1 or 0)
      + ((btn_mask & K.MK) ~= 0 and 1 or 0)
      + ((btn_mask & K.HK) ~= 0 and 1 or 0)

    if p_count >= 2 then
      if st == C.ACT_ST.SUPER then return "Super Art (PP)" end
      return "OD Special (PP)"
    end
    if k_count >= 2 then
      if st == C.ACT_ST.SUPER then return "Super Art (KK)" end
      return "OD Special (KK)"
    end

    local short_btn, full_btn
    if (btn_mask & K.HP) ~= 0 then short_btn, full_btn = "HP", "Heavy Punch"
    elseif (btn_mask & K.HK) ~= 0 then short_btn, full_btn = "HK", "Heavy Kick"
    elseif (btn_mask & K.MP) ~= 0 then short_btn, full_btn = "MP", "Medium Punch"
    elseif (btn_mask & K.MK) ~= 0 then short_btn, full_btn = "MK", "Medium Kick"
    elseif (btn_mask & K.LP) ~= 0 then short_btn, full_btn = "LP", "Light Punch"
    elseif (btn_mask & K.LK) ~= 0 then short_btn, full_btn = "LK", "Light Kick"
    end

    if short_btn then
      if st == C.ACT_ST.SUPER then
        return "Super Art (" .. short_btn .. ")"
      elseif st == C.ACT_ST.SPECIAL then
        return "Special Move (" .. short_btn .. ")"
      elseif st == C.ACT_ST.JUMP_NORM then
        return "Jumping " .. full_btn
      elseif st == C.ACT_ST.ATCK or st == C.ACT_ST.ATCK_LAND then
        local crouching = ((dir_mask & K.LEVER_DOWN) ~= 0)
          or _prev_p1_act_st == C.ACT_ST.SIT
          or _prev_p1_act_st == C.ACT_ST.SITD
        return (crouching and "Crouching " or "Standing ") .. full_btn
      end
    end
  end

  -- 4. Clean state-based fallback (never raw "Action #...")
  if st == C.ACT_ST.SUPER then return "Super Art" end
  if st == C.ACT_ST.SPECIAL then return "Special Move" end
  if st == C.ACT_ST.JUMP_NORM then return "Jumping Attack" end
  if st == C.ACT_ST.ATCK or st == C.ACT_ST.ATCK_LAND then return "Normal Attack" end
  return "another move"
end

local function drop_combo(combo, next_idx, res)
  _phase = PHASE.DROPPED
  _failed_step = next_idx
  _live_playhead = nil
  _stats.streak = 0
  set_result(combo, next_idx, res)
  local grade = res and res.grade
  local action_tag = (res and res.actual_action_id ~= nil)
    and string.format(" [Action #%s]", tostring(res.actual_action_id))
    or ""
  if res then
    _trace_lines[#_trace_lines + 1] = string.format("[DROP step=%s] %s | %s%s",
      tostring(next_idx), tostring(res.headline), tostring(res.detail), action_tag)
  end
  flush_trace()
  if _G.log and log.info and res then
    pcall(log.info, string.format("[SF6Toolkit] Drop step %s (%s -> %s): %s | %s%s",
      tostring(next_idx), tostring(res.from_name), tostring(res.to_name),
      tostring(res.headline), tostring(res.detail), action_tag))
  end
  if grade == C.GRADE.DROP_EARLY then
    sfx.play("drop_early", next_idx)
  elseif grade == C.GRADE.DROP_LATE then
    sfx.play("drop_late", next_idx)
  else
    sfx.play("drop_wrong", next_idx)
  end
end

-- ---------------------------------------------------------------------------
-- Public Configuration & Calibration API
-- ---------------------------------------------------------------------------

function M.sync_dummy_settings(force)
  local cfg = config.get()
  if not cfg or cfg.auto_dummy_counter == false then
    _pending_dummy_sync = false
    return false, "disabled"
  end

  local _, combo = get_active_char_and_combo()
  if not combo then return false, "no combo" end

  local target_mode = schema.resolve_counter_mode(combo)
  if not force and not _pending_dummy_sync and _applied_counter_mode == target_mode then
    return true, target_mode
  end

  local ok, res = game_bridge.set_dummy_counter_mode(target_mode)
  if ok then
    _applied_counter_mode = target_mode
    _pending_dummy_sync = false
  else
    _pending_dummy_sync = true
  end
  return ok, res
end

function M.needs_dummy_sync()
  return _pending_dummy_sync == true
end

function M.set_active_combo(char_id, combo_id)
  if char_id then _char_id = char_id end
  if combo_id then _combo_id = combo_id end
  M.reset_attempt()
  _stats = { attempts = 0, completed = 0, streak = 0, best_streak = 0 }
  _last_result = nil
  _pending_dummy_sync = true
  M.sync_dummy_settings(true)
end

function M.get_active_ids()
  return _char_id, _combo_id
end

function M.reset_attempt()
  _phase = PHASE.IDLE
  _step_idx = 0
  _failed_step = nil
  _live_playhead = nil
  _attempt_deltas = {}
end

function M.reset_stats()
  _stats = { attempts = 0, completed = 0, streak = 0, best_streak = 0 }
  _ghost_history = {}
  _last_result = nil
end

function M.start_learn_move(move_key, append)
  local ch = registry.get_character(_char_id)
  local mv = ch and ch.moves[move_key]
  _learn_macro_key = nil
  _learn_macro_label = nil
  _learn_move_key = move_key
  _learn_append = append == true
  _learn_awaiting_cancel = false
  _learn_prev_id = -1
  _learn_last_btn_mask = 0
  if _learn_append and mv then
    _learn_status = string.format("Add variant ID for '%s': perform its chain/cancel version (other calibrated moves are skipped)...",
      mv.notation)
  elseif mv and mv.requires_prev then
    _learn_status = string.format("Do %s -> %s (%s). Waiting for %s first...",
      mv.requires_prev, mv.notation, mv.name, mv.requires_prev)
  elseif mv and mv.is_hjc then
    _learn_status = "Hit dummy with a cancelable move (e.g. 2HP or 623LP), then High Jump Cancel (2~8 or 2~9)!"
  elseif mv and mv.requires_cancel then
    _learn_status = string.format("Hit dummy with any normal (e.g. CR.MK), then cancel into %s (use your Parry/DRC macro)!",
      mv.notation)
  elseif mv and mv.is_aerial then
    _learn_status = string.format("Jump (or High Jump) and perform '%s' (%s) in the air...",
      mv.notation, mv.name)
  else
    _learn_status = "Perform '" .. tostring(mv and mv.notation or move_key) .. "' in Training Mode..."
  end
end

function M.start_learn_macro(macro_key, label)
  _learn_move_key = nil
  _learn_awaiting_cancel = false
  _learn_prev_id = -1
  _learn_macro_key = macro_key
  _learn_macro_label = label or macro_key
  _learn_status = string.format("Press your '%s' button once in Training Mode...", _learn_macro_label)
end

function M.cancel_learn_move()
  _learn_move_key = nil
  _learn_append = false
  _learn_macro_key = nil
  _learn_macro_label = nil
  _learn_status = nil
  _learn_awaiting_cancel = false
  _learn_prev_id = -1
  _learn_last_btn_mask = 0
end

function M.get_learn_state()
  return _learn_move_key, _learn_status, _learn_macro_key
end

-- ---------------------------------------------------------------------------
-- Main 60Hz Update Entry Point
-- Call once per game tick (when snap.is_new_tick == true).
-- ---------------------------------------------------------------------------

function M.update(snap)
  if not snap or not snap.p1 or not snap.p2 then
    _live_playhead = nil
    return
  end

  local ch, combo = get_active_char_and_combo()
  if not ch or not combo then return end

  local p1 = snap.p1
  local p2 = snap.p2
  local bf = snap.battle_frame

  -- Remember most recent attack button + direction press for human-readable follow-up diagnostics
  if ((snap.just_pressed or 0) & C.ALL_ATTACK_BUTTONS) ~= 0 then
    local full_in = snap.input_mask or 0
    local btns = full_in & C.ALL_ATTACK_BUTTONS
    if btns == 0 then btns = (snap.just_pressed or 0) & C.ALL_ATTACK_BUTTONS end
    _last_attack_btn_mask = btns
    _last_attack_dir_mask = full_in & 0x0F
    _last_attack_bf = bf
  end

  local can_restart_st = is_attack_state(p1) or p1.act_st == C.ACT_ST.DASH or p1.act_st == C.ACT_ST.KDASH
  local action_restarted = can_restart_st
    and (p1.action_id == _prev_p1_action_id)
    and (p1.action_id >= 0)
    and (p1.action_frame < _prev_p1_action_frame)
    and (_prev_p1_action_frame >= 2)
  local action_changed = (p1.action_id ~= _prev_p1_action_id) or action_restarted
  local cur_is_attack  = is_attack_state(p1) or (p1.act_st == C.ACT_ST.DASH or p1.act_st == C.ACT_ST.KDASH or p1.act_st == C.ACT_ST.JUMP)

  -- Record every attack / cancel movement P1 executes into the Recent Attacks ring buffer
  if action_changed and p1.action_id >= 0 and (is_attack_state(p1) or p1.act_st == C.ACT_ST.DASH or p1.act_st == C.ACT_ST.KDASH or p1.act_st == C.ACT_ST.JUMP) then
    local cancelled_from = (_prev_p1_was_attack and _prev_p1_action_id >= 0) and _prev_p1_action_id or nil
    _recent_attacks[#_recent_attacks + 1] = {
      action_id      = p1.action_id,
      end_frame      = p1.end_frame,
      act_st         = p1.act_st,
      cancelled_from = cancelled_from,
    }
    if #_recent_attacks > 6 then
      table.remove(_recent_attacks, 1)
    end
  end

  -- -------------------------------------------------------------------------
  -- 0. Handle 1-Click Controller Macro Button Calibration (Parry/DRC, KK, etc.)
  -- -------------------------------------------------------------------------
  if _learn_macro_key then
    -- Strip directional bits (0x01..0x08) so holding crouch/forward doesn't pollute the button macro
    local non_dir_pressed = (snap.just_pressed or 0) & (~0x0F)
    local non_dir_held    = (snap.input_mask or 0) & (~0x0F)
    if non_dir_pressed ~= 0 then
      local captured = (non_dir_held ~= 0) and non_dir_held or non_dir_pressed
      local cfg = config.get()
      cfg[_learn_macro_key] = captured
      config.save()
      _learn_status = string.format("Bound %s -> bitmask 0x%X (saved!)", tostring(_learn_macro_label), captured)
      _learn_macro_key = nil
      _learn_macro_label = nil
      sfx.play("calibrate_ok", 1)
    elseif _learn_macro_key == "macro_parry_mask" and action_changed and p1.act_st == C.ACT_ST.PARRY then
      -- Helpful feedback if SF6 didn't expose raw bitmask but Parry state fired
      _learn_status = "Parry detected, but raw input bitmask was 0. Use 'Learn' on DRC below to bind Drive Rush Cancel by ActionID!"
      _learn_macro_key = nil
      _learn_macro_label = nil
    end
  end

  -- Track latest non-directional button mask pressed during Learn Mode (auto-binds macro on DRC learn!)
  if _learn_move_key then
    local nd = (snap.input_mask or 0) & (~0x0F)
    if nd ~= 0 and ((snap.just_pressed or 0) & (~0x0F)) ~= 0 then
      _learn_last_btn_mask = nd
    end
  end

  -- -------------------------------------------------------------------------
  -- 1. Handle Smart 1-Click "Learn Move ActionID" Calibration Mode
  --    - requires_prev="ST.MP" (Target Combo / Follow-up): waits for ST.MP then direct cancel.
  --    - requires_cancel=true  (DRC): waits for ANY attack hit then direct cancel into DRC.
  -- -------------------------------------------------------------------------
  if _learn_move_key and action_changed and p1.action_id >= 0 then
    local mv = ch.moves[_learn_move_key]
    local is_valid_capture = false
    if mv and mv.is_hjc then
      is_valid_capture = (p1.act_st == C.ACT_ST.JUMP or p1.act_st == C.ACT_ST.SPECIAL)
    elseif mv and mv.is_drc then
      is_valid_capture = (p1.act_st == C.ACT_ST.DASH or p1.act_st == C.ACT_ST.KDASH or p1.act_st == C.ACT_ST.PARRY)
        or (p1.end_frame > 0 and not is_idle_or_neutral(p1) and not is_landing_state(p1) and p1.act_st ~= C.ACT_ST.JUMP)
    elseif mv and mv.is_non_hitting then
      is_valid_capture = is_attack_state(p1)
        or (p1.act_st == C.ACT_ST.DASH or p1.act_st == C.ACT_ST.KDASH or p1.act_st == C.ACT_ST.SPECIAL or p1.act_st == C.ACT_ST.JUMP or p1.act_st == C.ACT_ST.PARRY)
    else
      -- Standard normals, aerials, specials, supers: NEVER capture Jump/Land/Dash or HJC prejump/airborne states!
      is_valid_capture = is_attack_state(p1) and not is_hjc_internal_id(ch, p1)
    end

    if mv and mv.requires_prev then
      local prev_mv = ch.moves[mv.requires_prev]
      local matches_prev = prev_mv and registry.matches_move_id(prev_mv, p1.action_id)

      if not _learn_awaiting_cancel then
        if matches_prev then
          _learn_awaiting_cancel = true
          _learn_prev_id = p1.action_id
          _learn_status = string.format("%s (#%d) seen! Now cancel directly into %s...",
            mv.requires_prev, p1.action_id, mv.name)
        elseif is_valid_capture then
          _learn_status = string.format("Start with %s first (got #%d), then cancel into %s.",
            mv.requires_prev, p1.action_id, mv.notation)
        end
      else
        if is_idle_or_neutral(p1) then
          -- Prerequisite recovered without cancelling! Reject standalone follow-ups.
          _learn_awaiting_cancel = false
          _learn_prev_id = -1
          _learn_status = string.format("%s recovered! Not a cancel — press %s earlier after %s.",
            mv.requires_prev, mv.notation, mv.requires_prev)
        elseif is_valid_capture and p1.action_id ~= _learn_prev_id then
          -- Direct cancel out of prerequisite move -> TRUE Target Combo / Follow-up ID!
          registry.set_move_action_id(_char_id, _learn_move_key, p1.action_id, false)
          _learn_status = string.format("Bound %s -> ActionID %d (cancelled from #%d, saved!)",
            mv.name, p1.action_id, _learn_prev_id)
          _learn_move_key = nil
          _learn_awaiting_cancel = false
          _learn_prev_id = -1
          sfx.play("calibrate_ok", 1)
        end
      end
    elseif mv and mv.requires_cancel then
      -- Generic cancel-only move (e.g. DRC or HJC: hit dummy with starter -> cancel!)
      if not _learn_awaiting_cancel then
        if is_attack_state(p1) then
          _learn_awaiting_cancel = true
          _learn_prev_id = p1.action_id
          if mv.is_hjc then
            _learn_status = string.format("Starter (#%d) seen! Now High Jump Cancel (2~8 or 2~9) on hit...", p1.action_id)
          else
            _learn_status = string.format("Starter (#%d) seen! Now press your Parry/DRC macro to cancel into %s...",
              p1.action_id, mv.notation)
          end
        end
      else
        if is_idle_or_neutral(p1) or is_landing_state(p1) then
          _learn_awaiting_cancel = false
          _learn_prev_id = -1
          if mv.is_hjc then
            _learn_status = "Starter recovered without cancelling! Hit the dummy and input High Jump (2~8 or 2~9) on hit."
          else
            _learn_status = "Starter recovered without cancelling! Hit the dummy and press Parry/DRC during hitstop."
          end
        elseif is_valid_capture and p1.action_id ~= _learn_prev_id then
          -- Don't accidentally bind a known normal/special attack if user chained normals or cancelled into a special
          local existing_mv = registry.identify_action_id(_char_id, p1.action_id)
          if (mv.is_drc or mv.is_hjc) and existing_mv and (existing_mv.category == "normal" or (mv.is_hjc and existing_mv.category == "special")) then
            _learn_prev_id = p1.action_id
            _learn_status = string.format("Starter (%s #%d) seen! Now cancel into %s...",
              existing_mv.notation, p1.action_id, mv.notation)
          else
            -- For HJC, append new IDs if already calibrated so both Neutral (2~8) & Forward (2~9) IDs can be stored!
            local should_append = mv.is_hjc and mv.calibrated and (#(mv.action_ids or {}) > 0)
            registry.set_move_action_id(_char_id, _learn_move_key, p1.action_id, should_append)
            -- Also auto-bind macro button if we saw a button mask and user hasn't bound it yet!
            local macro_note = ""
            if mv.macro_key and _learn_last_btn_mask ~= 0 then
              local cfg = config.get()
              if (cfg[mv.macro_key] or 0) == 0 then
                cfg[mv.macro_key] = _learn_last_btn_mask
                config.save()
                macro_note = string.format(" + Macro 0x%X", _learn_last_btn_mask)
              end
            end
            _learn_status = string.format("Bound %s -> ActionID %d%s (cancelled from #%d, saved!)",
              mv.notation, p1.action_id, macro_note, _learn_prev_id)
            _learn_move_key = nil
            _learn_awaiting_cancel = false
            _learn_prev_id = -1
            _learn_last_btn_mask = 0
            sfx.play("calibrate_ok", 1)
          end
        end
      end
    elseif is_valid_capture then
      -- In +Add (append) mode, skip IDs already calibrated to another move (e.g. starter CR.LK before chained CR.LP!)
      local existing_cal = _learn_append and registry.identify_calibrated_action_id(_char_id, p1.action_id) or nil
      if _learn_append and existing_cal and existing_cal.key ~= _learn_move_key then
        _learn_status = string.format("Skipped %s (#%d) — now cancel/chain into %s...",
          existing_cal.notation, p1.action_id, mv and mv.notation or _learn_move_key)
      elseif _learn_append and mv and registry.matches_move_id(mv, p1.action_id) then
        _learn_status = string.format("%s already has #%d — perform its chain/alternate version...",
          mv.notation, p1.action_id)
      else
        registry.set_move_action_id(_char_id, _learn_move_key, p1.action_id, _learn_append)
        _learn_status = string.format("%s %s -> ActionID %d (saved!)",
          _learn_append and "Added variant" or "Bound",
          mv and mv.notation or _learn_move_key, p1.action_id)
        _learn_move_key = nil
        _learn_append = false
        sfx.play("calibrate_ok", 1)
      end
    end
  end

  local function finish_tick()
    _prev_p1_action_id    = p1.action_id
    _prev_p1_action_frame = p1.action_frame
    _prev_p1_end_frame    = p1.end_frame
    _prev_p1_act_st       = p1.act_st
    _prev_p1_was_attack   = cur_is_attack
    _prev_p2_dmg_time     = p2.damage_time
    _prev_p2_guard_time   = p2.guard_time
    _prev_combo_count     = snap.combo_count
  end

  -- Helper: did P2 just get hit or block on this tick?
  local p2_newly_hit = (p2.damage_time > 0)
    and ((p2.damage_time > _prev_p2_dmg_time) or (snap.combo_count > _prev_combo_count) or (p1.hit_stop > 0 and _prev_p2_dmg_time == 0))
  local p2_newly_blocked = (p2.guard_time > 0) and (p2.guard_time > _prev_p2_guard_time)

  -- Helper: detect starter move initiation
  local step1 = combo.steps[1]
  local mv1   = ch.moves[step1.move]
  local started_combo = action_changed and matches_step_move(ch, mv1, snap, p1.drive) and (p1.action_frame <= 3)

  -- -------------------------------------------------------------------------
  -- 2. IDLE / COMPLETED / DROPPED -> Wait for Step 1 to begin a new attempt
  -- -------------------------------------------------------------------------
  if _phase == PHASE.IDLE or _phase == PHASE.COMPLETED or _phase == PHASE.DROPPED then
    if started_combo then
      begin_step(1, snap, combo)
    end
    finish_tick()
    return
  end

  -- -------------------------------------------------------------------------
  -- 3. Active Combo Tracking (IN_STEP or RECOVERY_GAP)
  -- -------------------------------------------------------------------------
  if action_changed or (snap.combo_count ~= _prev_combo_count) or p2_newly_hit or p2_newly_blocked then
    trace_event(action_changed and "ACT_CHG" or "HIT_EVT", snap,
      string.format("conn=%s prev_id=%d prev_fr=%d", tostring(_step_connected), _prev_p1_action_id, _prev_p1_action_frame))
  end

  local cur_step  = combo.steps[_step_idx]
  local next_step = combo.steps[_step_idx + 1]
  local cur_mv    = ch.moves[cur_step.move]
  local next_mv   = next_step and ch.moves[next_step.move] or nil

  local cur_name  = cur_step.label or (cur_mv and cur_mv.notation) or cur_step.move
  local next_name = next_step and (next_step.label or (next_mv and next_mv.notation) or next_step.move) or ""

  -- Capture raw button presses aimed at the next step (supports calibrated macros!)
  if next_mv and button_matches_move(next_mv, snap) then
    if not _early_press_bf then
      _early_press_bf = bf
    end
    _last_press_bf = bf
    _last_press_mask = snap.input_mask or 0
  end

  -- If current step is the FINAL step of the combo: wait for it to hit (or confirm combo complete)
  if not next_step then
    if p2_newly_hit or (p2.damage_time > 0 and p1.hit_stop > 0) or (snap.combo_count > _step_combo_at_start) then
      finish_combo(combo)
    elseif p2_newly_blocked then
      -- Final move was blocked (dropped!)
      local prev_step = combo.steps[_step_idx - 1]
      local prev_mv = prev_step and ch.moves[prev_step.move]
      local prev_name = (prev_step and (prev_step.label or (prev_mv and prev_mv.notation))) or "Prev"
      local res
      if cur_step.transition == C.TRANSITION.LINK then
        res = timing_math.evaluate_link_drop({
          reason = "blocked", link_slack = _step_link_slack,
          from_name = prev_name, to_name = cur_name, step = cur_step,
        })
      else
        res = timing_math.evaluate_cancel_drop({
          reason = "blocked", hitstop_total = _step_hitstop_total,
          from_name = prev_name, to_name = cur_name, step = cur_step,
        })
      end
      drop_combo(combo, _step_idx, res)
    elseif (action_changed and is_idle_or_neutral(p1)) or (bf - _step_start_battle_frame > ((cur_mv and cur_mv.category == "super") and 180 or 90)) then
      -- Final move finished without connecting
      if snap.combo_count > _step_combo_at_start or p2.damage_time > 0 then
        finish_combo(combo)
      else
        trace_event("FINAL_RESET", snap, "final step ended without hit")
        flush_trace()
        M.reset_attempt()
      end
    end

    finish_tick()
    return
  end

  -- Update current step hit / block / actionable frame info while in IN_STEP
  if _phase == PHASE.IN_STEP then
    if p1.actionable_frame > 0 and p1.action_id == _step_last_act_id then
      _step_actionable_frame = p1.actionable_frame
    end
    if p1.hit_stop_org > _step_hitstop_total then
      _step_hitstop_total = p1.hit_stop_org
    elseif p1.hit_stop > _step_hitstop_total then
      _step_hitstop_total = p1.hit_stop
    end

    -- Detect current step hitting P2 (or non-hitting movement/stance steps like DRC, RUN, STOP)
    if cur_mv and cur_mv.is_non_hitting then
      -- Non-hitting steps (DRC, RUN, STOP) carry over the combo while P2 stays in hitstun
      _step_connected = true
      if not _step_hit_battle_frame then
        _step_hit_battle_frame = _step_start_battle_frame
      end
    elseif not _step_connected and (p2_newly_hit or (p2.damage_time > 0 and p1.hit_stop > 0) or (snap.combo_count > _step_combo_at_start)) then
      _step_connected = true
      _step_hit_battle_frame = bf
      _step_hit_action_frame = p1.action_frame
      _step_last_hit_combo = snap.combo_count
      _step_hits_seen = 1
    elseif _step_connected and (cur_step.expected_hits or 1) > 1
       and (p1.action_id == _step_last_act_id or p1.act_st == (cur_mv and cur_mv.expected_act_st))
       and (snap.combo_count > _step_last_hit_combo) then
      -- Multi-hit special (e.g., OD Burning Kick 236KK): refresh hit frame on hit 2 so Super Cancel timing is accurate!
      _step_hit_battle_frame = bf
      _step_hit_action_frame = p1.action_frame
      _step_last_hit_combo = snap.combo_count
      _step_hits_seen = _step_hits_seen + 1
    elseif not _step_connected and p2_newly_blocked then
      _step_was_blocked = true
    end

    -- Track live link slack while P1 is recovering after a hit (or dashing in Drive Rush / landing from aerial)
    if next_step.transition == C.TRANSITION.LINK and _step_connected then
      local next_startup = (next_mv and next_mv.startup) or 5
      local is_juggle = next_step.is_juggle_link or (cur_mv and cur_mv.is_aerial)
      if cur_mv and cur_mv.is_drc then
        local dr_min = cur_step.window_start or 9
        local elapsed_dr = bf - _step_start_battle_frame
        local rem_dr = math.max(0, dr_min - elapsed_dr)
        local p2_stun_at_ready = math.max(0, p2.damage_time - rem_dr)
        _step_link_slack = math.max(0, p2_stun_at_ready - next_startup)
      elseif is_juggle and p2.damage_time == 0 and is_p2_juggled(snap) then
        _step_link_slack = next_step.juggle_slack or next_step.window_end or 6
      elseif p1.action_id == _step_last_act_id then
        local rem_recovery = math.max(0, _step_actionable_frame - p1.action_frame)
        local p2_stun_at_end = math.max(0, p2.damage_time - rem_recovery)
        if is_juggle and p2_stun_at_end < next_startup and is_p2_juggled(snap) then
          _step_link_slack = next_step.juggle_slack or next_step.window_end or 6
        else
          _step_link_slack = math.max(0, p2_stun_at_end - next_startup)
        end
      end
    end

    -- Update live rhythm playhead for HUD
    if _step_connected then
      if next_step.transition == C.TRANSITION.LINK then
        local rem
        if cur_mv and cur_mv.is_drc then
          local dr_min = cur_step.window_start or 9
          rem = dr_min - (bf - _step_start_battle_frame)
        else
          rem = math.max(0, _step_actionable_frame - p1.action_frame)
        end
        _live_playhead = timing_math.compute_live_playhead({
          transition           = C.TRANSITION.LINK,
          frames_to_actionable = rem,
          link_slack           = _step_link_slack,
          step                 = next_step,
        })
      else
        _live_playhead = timing_math.compute_live_playhead({
          transition        = next_step.transition,
          elapsed_since_hit = bf - (_step_hit_battle_frame or bf),
          hitstop_total     = math.max(8, _step_hitstop_total),
          step              = next_step,
        })
      end
    end

    -- -----------------------------------------------------------------------
    -- Case A: Player transitioned directly into NEXT MOVE!
    -- (Also handles:
    --   1. SF6 rapid-cancel / chain-cancel light ActionID variants on T.CHAIN.
    --   2. Same-ActionID chain fallback (e.g. CR.LP #642 ~ CR.LP #642) where
    --      a 1-hit light chains into itself and lands a second hit even if
    --      action_frame reset wasn't observed on frame 1!)
    -- -----------------------------------------------------------------------
    local after_hjc_step = (next_mv and next_mv.is_hjc) and combo.steps[_step_idx + 2] or nil
    local after_hjc_mv   = after_hjc_step and ch.moves[after_hjc_step.move] or nil
    local matched_next   = action_changed and matches_step_move(ch, next_mv, snap, _step_drive_at_start)
    local same_id_chain_hit = false

    if not matched_next
       and _step_connected
       and next_step.transition == C.TRANSITION.CHAIN
       and (cur_step.expected_hits or 1) == 1
       and (snap.combo_count > _step_last_hit_combo)
       and matches_step_move(ch, next_mv, snap, _step_drive_at_start) then
      matched_next = true
      same_id_chain_hit = true
    end

    if action_changed and not matched_next and is_chain_variant_match(ch, next_step, next_mv, snap) then
      registry.set_move_action_id(_char_id, next_mv.key, p1.action_id, true)
      if _G.log and log.info then
        pcall(log.info, string.format("[SF6Toolkit] Auto-learned chain variant %s += ActionID #%d", next_mv.key, p1.action_id))
      end
      matched_next = true
    elseif action_changed and not matched_next and is_super_variant_match(ch, next_step, next_mv, snap) then
      registry.set_move_action_id(_char_id, next_mv.key, p1.action_id, true)
      if _G.log and log.info then
        pcall(log.info, string.format("[SF6Toolkit] Auto-learned super variant %s += ActionID #%d", next_mv.key, p1.action_id))
      end
      matched_next = true
    elseif action_changed and not matched_next and is_special_variant_match(ch, next_step, next_mv, snap) then
      registry.set_move_action_id(_char_id, next_mv.key, p1.action_id, true)
      if _G.log and log.info then
        pcall(log.info, string.format("[SF6Toolkit] Auto-learned special variant %s += ActionID #%d", next_mv.key, p1.action_id))
      end
      matched_next = true
    elseif action_changed and not matched_next and is_aerial_hjc_variant_match(ch, cur_mv, next_step, next_mv, snap) then
      registry.set_move_action_id(_char_id, next_mv.key, p1.action_id, true)
      if _G.log and log.info then
        pcall(log.info, string.format("[SF6Toolkit] Auto-learned HJC aerial variant %s += ActionID #%d", next_mv.key, p1.action_id))
      end
      matched_next = true
    end

    if matched_next then
      -- Auto-append newly discovered HJC prejump variant IDs (e.g., Neutral 2~8 vs Forward 2~9 #1037)
      if next_mv and next_mv.is_hjc and is_hjc_prejump_variant(snap)
         and not registry.matches_move_id(next_mv, p1.action_id) then
        registry.set_move_action_id(_char_id, next_mv.key, p1.action_id, true)
        if _G.log and log.info then
          pcall(log.info, string.format("[SF6Toolkit] Auto-learned HJC variant %s += ActionID #%d", next_mv.key, p1.action_id))
        end
      end

      if next_step.transition == C.TRANSITION.LINK then
        local gap_frames = 0
        local next_startup = (next_mv and next_mv.startup) or 5
        local is_juggle = next_step.is_juggle_link or (cur_mv and cur_mv.is_aerial)
        local dr_late_drop = false

        if cur_mv and cur_mv.is_drc then
          -- Out of Drive Rush: measure frames past minimum DR cancel frame (typically 9f)
          local dr_min = cur_step.window_start or 9
          local elapsed_dr = bf - _step_start_battle_frame
          gap_frames = math.max(0, elapsed_dr - dr_min)
          if p2.damage_time < next_startup and not (is_juggle and is_p2_juggled(snap)) then
            dr_late_drop = true
          end
        elseif p2.damage_time < next_startup and not (is_juggle and is_p2_juggled(snap)) then
          -- E.g. ran too long before Emergency STOP, so P2 recovered before link could hit
          dr_late_drop = true
          gap_frames = math.max(1, _step_link_slack + 1)
        end

        if dr_late_drop then
          local res = timing_math.evaluate_link_drop({
            reason     = "late_action",
            press_rel  = gap_frames,
            link_slack = _step_link_slack,
            from_name  = cur_name,
            to_name    = next_name,
            step       = next_step,
          })
          drop_combo(combo, _step_idx + 1, res)
          finish_tick()
          return
        end

        local raw_rel = nil
        if _last_press_bf then
          raw_rel = _last_press_bf - bf
        end
        local res = timing_math.evaluate_link_hit({
          gap_frames    = gap_frames,
          raw_press_rel = raw_rel,
          link_slack    = _step_link_slack,
          from_name     = cur_name,
          to_name       = next_name,
        })
        set_result(combo, _step_idx + 1, res)
      else
        -- Cancel / Light Chain / Target Combo / Jump Cancel / Air Cancel / DRC / Super Cancel!
        local elapsed = _step_hit_battle_frame and (bf - _step_hit_battle_frame) or (bf - _step_start_battle_frame)
        if same_id_chain_hit then
          elapsed = math.max(0, elapsed - ((next_mv and next_mv.startup) or 4))
        end
        local res = timing_math.evaluate_cancel_hit({
          transition        = next_step.transition,
          elapsed_since_hit = elapsed,
          hitstop_total     = math.max(8, _step_hitstop_total),
          step              = next_step,
          from_name         = cur_name,
          to_name           = next_name,
        })
        set_result(combo, _step_idx + 1, res)
      end

      -- Advance to next step (if detected on same-ID chain hit, mark new step already connected!)
      begin_step(_step_idx + 1, snap, combo)
      if same_id_chain_hit then
        _step_connected = true
        _step_hit_battle_frame = bf
        _step_hit_action_frame = p1.action_frame
        _step_last_hit_combo = snap.combo_count
      end

    -- -----------------------------------------------------------------------
    -- Case A2: Ultra-fast HJC Lookahead Skip (e.g. 1-tick prejump HJC~236KK
    -- or frame hitch skipped intermediate ACT_ST.JUMP snapshot)
    -- -----------------------------------------------------------------------
    elseif action_changed and _step_connected and after_hjc_mv
       and matches_step_move(ch, after_hjc_mv, snap, _step_drive_at_start) then
      local elapsed_hjc = _step_hit_battle_frame and (bf - _step_hit_battle_frame) or (bf - _step_start_battle_frame)
      local res_hjc = timing_math.evaluate_cancel_hit({
        transition        = next_step.transition,
        elapsed_since_hit = elapsed_hjc,
        hitstop_total     = math.max(8, _step_hitstop_total),
        step              = next_step,
        from_name         = cur_name,
        to_name           = next_name,
      })
      set_result(combo, _step_idx + 1, res_hjc)

      local after_name = after_hjc_step.label or after_hjc_mv.notation or after_hjc_step.move
      local after_geom = timing_math.compute_cancel_window(after_hjc_step.transition, 0, after_hjc_step)
      local res_after = timing_math.evaluate_cancel_hit({
        transition        = after_hjc_step.transition,
        elapsed_since_hit = after_geom.sweet_spot,
        hitstop_total     = 0,
        step              = after_hjc_step,
        from_name         = next_name,
        to_name           = after_name,
      })
      set_result(combo, _step_idx + 2, res_after)
      begin_step(_step_idx + 2, snap, combo)

    -- -----------------------------------------------------------------------
    -- Case B0: Internal Jump / Landing / Multi-Phase Special Continuation (NOT a drop!)
    --   1. Inside HJC: prejump (#1037 SPECIAL 0/7) -> airborne jump transition
    --      (ACT_ST.JUMP, high_jump_flag, or adjacent unmapped SPECIAL jump-rise ID).
    --   2. After hitting an aerial (j.236HK/MK, j.HP) before a grounded LINK,
    --      OR after an airborne-descending special (e.g. OD.BURN 236KK) before
    --      a grounded SUPER_CANCEL: ATCK_LAND / JUMP_LAND is normal landing recovery.
    --   3. Multi-hit special (expected_hits > 1, e.g. OD.BURN 236KK) switching
    --      between internal hit-1 / hit-2 ActionIDs while still in ACT_ST.SPECIAL.
    -- -----------------------------------------------------------------------
    elseif action_changed and cur_mv and cur_mv.is_hjc and is_hjc_air_continuation(ch, cur_mv, snap) then
      _step_last_act_id = p1.action_id
      if p1.actionable_frame > 0 then
        _step_actionable_frame = p1.actionable_frame
      end
      trace_event("HJC_LIFTOFF", snap, "prejump -> airborne HJC continuation")

    elseif action_changed and _step_connected
       and ((is_landing_state(p1)
             and ((cur_mv and cur_mv.is_aerial and next_step.transition == C.TRANSITION.LINK)
               or (next_step.transition == C.TRANSITION.SUPER_CANCEL and (p2.damage_time > 0 or is_p2_juggled(snap)))))
         or (cur_mv and cur_mv.is_aerial and next_step.transition == C.TRANSITION.LINK
             and p1.act_st == C.ACT_ST.SPECIAL
             and ((p1.actionable_frame > 0 and p1.actionable_frame <= 28) or ((snap.input_mask or 0) & C.ALL_ATTACK_BUTTONS) == 0)
             and not registry.identify_calibrated_action_id(_char_id, p1.action_id))) then
      _step_last_act_id = p1.action_id
      if p1.actionable_frame > 0 then
        _step_actionable_frame = p1.actionable_frame
      end
      trace_event("LAND_CONT", snap, "aerial/super landing recovery continuation")

    elseif action_changed and _step_connected
       and (cur_step.expected_hits or 1) > 1
       and _step_hits_seen < (cur_step.expected_hits or 1)
       and p1.act_st == C.ACT_ST.SPECIAL
       and not registry.identify_calibrated_action_id(_char_id, p1.action_id) then
      -- Multi-hit special transitioned to its 2nd-hit ActionID (e.g. OD.BURN hit 1 -> hit 2)
      _step_last_act_id = p1.action_id
      if p1.actionable_frame > 0 then
        _step_actionable_frame = p1.actionable_frame
      end
      if _G.log and log.info then
        pcall(log.info, string.format("[SF6Toolkit] Multi-hit continuation on %s -> ActionID #%d", cur_name, p1.action_id))
      end

    -- -----------------------------------------------------------------------
    -- Case B: Move A ended and returned to neutral/idle (or landed without air cancel)
    -- -----------------------------------------------------------------------
    elseif action_changed and (is_idle_or_neutral(p1) or is_landing_state(p1)) then
      if not _step_connected then
        -- Starter or intermediate move whiffed or was blocked before transition
        if _step_idx == 1 then
          -- Quietly reset if player was just whiffing starter normals in training
          M.reset_attempt()
        else
          local res = timing_math.evaluate_cancel_drop({
            transition    = next_step.transition,
            reason        = _step_was_blocked and "blocked" or "whiffed",
            hitstop_total = math.max(8, _step_hitstop_total),
            step          = next_step,
            from_name     = cur_name,
            to_name       = next_name,
          })
          drop_combo(combo, _step_idx + 1, res)
        end
      else
        _phase = PHASE.RECOVERY_GAP
        _step_recovery_end_bf = bf
      end

    -- -----------------------------------------------------------------------
    -- Case C: Player restarted Step 1 or did a different attack
    -- -----------------------------------------------------------------------
    elseif action_changed and is_attack_state(p1) then
      if started_combo then
        begin_step(1, snap, combo)
      elseif _step_connected then
        local identified = registry.identify_action_id(_char_id, p1.action_id)
        local actual_label = describe_pressed_move(identified, snap)
        local actual_key = identified and identified.key or nil
        local res

        -- Special HJC coaching diagnostics:
        -- 1. Expected aerial (e.g. j.236MK) out of HJC, got grounded special during prejump -> EARLY!
        -- 2. Expected grounded prejump cancel (e.g. HJC~214LP / HJC~236KK), got aerial after liftoff -> LATE!
        if cur_mv and cur_mv.is_hjc and next_step.transition == C.TRANSITION.AIR_CANCEL then
          local elapsed = bf - (_step_hit_battle_frame or _step_start_battle_frame)
          local geom = timing_math.compute_cancel_window(next_step.transition, 0, next_step)
          local is_early_grounded = next_mv and next_mv.is_aerial and (
            list_contains(next_mv.early_grounded_moves, actual_key)
            or (elapsed < geom.win_start and p1.act_st ~= C.ACT_ST.JUMP_NORM and not (identified and identified.is_aerial))
          )
          local is_late_airborne = next_mv and (not next_mv.is_aerial) and (
            list_contains(next_mv.late_aerial_moves, actual_key)
            or p1.act_st == C.ACT_ST.JUMP_NORM
            or (identified and identified.is_aerial)
          )
          if is_early_grounded then
            res = timing_math.evaluate_cancel_drop({
              transition        = next_step.transition,
              reason            = "early_grounded",
              elapsed_since_hit = elapsed,
              hitstop_total     = 0,
              from_name         = cur_name,
              to_name           = next_name,
              actual_move_label = actual_label,
              actual_action_id  = p1.action_id,
              step              = next_step,
            })
          elseif is_late_airborne then
            res = timing_math.evaluate_cancel_drop({
              transition        = next_step.transition,
              reason            = "late_airborne",
              elapsed_since_hit = elapsed,
              hitstop_total     = 0,
              from_name         = cur_name,
              to_name           = next_name,
              actual_move_label = actual_label,
              actual_action_id  = p1.action_id,
              step              = next_step,
            })
          end
        end

        if not res then
          if next_step.transition == C.TRANSITION.LINK then
            res = timing_math.evaluate_link_drop({
              reason            = "wrong_move",
              link_slack        = _step_link_slack,
              from_name         = cur_name,
              to_name           = next_name,
              actual_move_label = actual_label,
              actual_action_id  = p1.action_id,
              step              = next_step,
            })
          else
            res = timing_math.evaluate_cancel_drop({
              transition        = next_step.transition,
              reason            = "wrong_move",
              hitstop_total     = math.max(8, _step_hitstop_total),
              from_name         = cur_name,
              to_name           = next_name,
              actual_move_label = actual_label,
              actual_action_id  = p1.action_id,
              step              = next_step,
            })
          end
        end
        drop_combo(combo, _step_idx + 1, res)
      else
        M.reset_attempt()
      end
    end

  -- -------------------------------------------------------------------------
  -- 4. RECOVERY_GAP: Move A finished recovery; judge links & late cancels!
  -- -------------------------------------------------------------------------
  elseif _phase == PHASE.RECOVERY_GAP then
    local gap = bf - (_step_recovery_end_bf or bf)

    -- Keep live playhead sweeping past 0f during recovery gap
    if next_step.transition == C.TRANSITION.LINK then
      _live_playhead = timing_math.compute_live_playhead({
        transition           = C.TRANSITION.LINK,
        frames_to_actionable = -gap,
        link_slack           = _step_link_slack,
        step                 = next_step,
      })
    else
      _live_playhead = timing_math.compute_live_playhead({
        transition        = next_step.transition,
        elapsed_since_hit = bf - (_step_hit_battle_frame or bf),
        hitstop_total     = math.max(8, _step_hitstop_total),
        step              = next_step,
      })
    end

    -- Did Move B start during the recovery gap?
    if action_changed and matches_step_move(ch, next_mv, snap, _step_drive_at_start) then
      if next_step.transition == C.TRANSITION.LINK then
        local next_startup = (next_mv and next_mv.startup) or 5
        local is_juggle = next_step.is_juggle_link or (cur_mv and cur_mv.is_aerial)
        local can_still_combo = (p2.damage_time >= next_startup)
          or (gap <= _step_link_slack and (p2.damage_time > 0 or (is_juggle and is_p2_juggled(snap))))
        if can_still_combo then
          local res = timing_math.evaluate_link_hit({
            gap_frames    = gap,
            raw_press_rel = _last_press_bf and (_last_press_bf - (_step_recovery_end_bf or bf)) or nil,
            link_slack    = _step_link_slack,
            from_name     = cur_name,
            to_name       = next_name,
          })
          set_result(combo, _step_idx + 1, res)
          begin_step(_step_idx + 1, snap, combo)
        else
          local res = timing_math.evaluate_link_drop({
            reason     = "late_action",
            press_rel  = gap,
            link_slack = _step_link_slack,
            from_name  = cur_name,
            to_name    = next_name,
            step       = next_step,
          })
          drop_combo(combo, _step_idx + 1, res)
        end
      else
        -- Cancel move came out AFTER Move A recovered -> classic LATE CANCEL DROP!
        local elapsed = bf - (_step_hit_battle_frame or bf)
        local res = timing_math.evaluate_cancel_drop({
          transition        = next_step.transition,
          reason            = "late_action",
          elapsed_since_hit = elapsed,
          hitstop_total     = math.max(8, _step_hitstop_total),
          step              = next_step,
          from_name         = cur_name,
          to_name           = next_name,
        })
        drop_combo(combo, _step_idx + 1, res)
      end

    -- Did the window fully expire (timeout after recovery end)?
    elseif gap >= math.max(14, _step_link_slack + 6)
       or (p2.damage_time == 0 and not ((next_step.is_juggle_link or (cur_mv and cur_mv.is_aerial)) and is_p2_juggled(snap)) and gap >= 6) then
      if next_step.transition == C.TRANSITION.LINK then
        -- Check if player pressed EARLY (eaten before SF6's 4f buffer!)
        local press_rel = _early_press_bf and (_early_press_bf - (_step_recovery_end_bf or bf)) or nil
        if press_rel and press_rel < -C.INPUT_BUFFER_FRAMES then
          local res = timing_math.evaluate_link_drop({
            reason     = "early_press",
            press_rel  = press_rel,
            link_slack = _step_link_slack,
            from_name  = cur_name,
            to_name    = next_name,
            step       = next_step,
          })
          drop_combo(combo, _step_idx + 1, res)
        else
          local res = timing_math.evaluate_link_drop({
            reason     = "timeout",
            press_rel  = _last_press_bf and (_last_press_bf - (_step_recovery_end_bf or bf)) or nil,
            link_slack = _step_link_slack,
            from_name  = cur_name,
            to_name    = next_name,
            step       = next_step,
          })
          drop_combo(combo, _step_idx + 1, res)
        end
      else
        -- Cancel expired without firing: check if raw press was early or late
        local hit_bf = _step_hit_battle_frame or _step_start_battle_frame
        local reason = "timeout"
        local elapsed = nil
        if _early_press_bf and _early_press_bf < hit_bf then
          reason = "early_press"
          elapsed = _early_press_bf - hit_bf
        elseif _last_press_bf then
          reason = "late_press"
          elapsed = _last_press_bf - hit_bf
        end
        local res = timing_math.evaluate_cancel_drop({
          transition        = next_step.transition,
          reason            = reason,
          elapsed_since_hit = elapsed,
          hitstop_total     = math.max(8, _step_hitstop_total),
          step              = next_step,
          from_name         = cur_name,
          to_name           = next_name,
        })
        drop_combo(combo, _step_idx + 1, res)
      end

    elseif action_changed and started_combo then
      begin_step(1, snap, combo)
    end
  end

  finish_tick()
end

-- ---------------------------------------------------------------------------
-- Read-Only View Model for HUD & Control Panel
-- ---------------------------------------------------------------------------

function M.get_state()
  local ch, combo = get_active_char_and_combo()
  local ghost_step_idx = (_phase == PHASE.DROPPED and _failed_step)
    or (_step_idx > 0 and math.min(_step_idx + 1, combo and #combo.steps or 2))
    or (_last_result and _attempt_deltas[#_attempt_deltas] and _attempt_deltas[#_attempt_deltas].step_index)
    or 2

  local ghost_key = combo and (tostring(combo.id) .. ":" .. tostring(ghost_step_idx)) or ""

  return {
    character       = ch,
    combo           = combo,
    phase           = _phase,
    step_idx        = _step_idx,
    failed_step     = _failed_step,
    last_result     = _last_result,
    last_result_age = _last_result and (now_sec() - _last_result_time) or 999,
    live_playhead   = _live_playhead,
    attempt_deltas  = _attempt_deltas,
    ghost_markers   = _ghost_history[ghost_key] or {},
    stats           = _stats,
    learn_move_key  = _learn_move_key,
    learn_macro_key = _learn_macro_key,
    learn_macro_lbl      = _learn_macro_label,
    learn_status         = _learn_status,
    recent_attacks       = _recent_attacks,
    applied_counter_mode = _applied_counter_mode,
  }
end

return M
