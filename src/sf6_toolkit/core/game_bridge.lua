-- =============================================================================
-- sf6_toolkit/core/game_bridge.lua
-- Safe, defensive REFramework bridge to Street Fighter 6's live battle state.
-- Reads P1/P2 ActionID, ActionFrame, EndFrame, MarginFrame, HitStop, Hitstun,
-- Blockstun, Combo count, Drive gauge, Super gauge, and live button inputs.
--
-- Designed so every field read is pcall-guarded and survives SF6 patch shifts,
-- menu transitions, and script resets without crashing.
-- =============================================================================

local C = require("sf6_toolkit.core.constants")

local M = {}

-- Cached RE Engine type definitions / field handles (cleared on script reset)
local _gbattle_td = nil
local _field_cache = {}
local _last_battle_frame = -1
local _synthetic_frame = 0
local _last_p1_act_frame = -1
local _last_p1_act_id = -1
local _last_p1_hitstop = -1
local _last_p2_dmg_time = -1
local _prev_input_mask = 0

-- ---------------------------------------------------------------------------
-- Safe Reflection Helpers
-- ---------------------------------------------------------------------------

local function safe_get(obj, field)
  if obj == nil or field == nil then return nil end
  local ok, val = pcall(function() return obj[field] end)
  if ok and val ~= nil then return val end
  ok, val = pcall(function() return obj:get_field(field) end)
  if ok and val ~= nil then return val end
  return nil
end

local function safe_set(obj, field, value)
  if obj == nil or field == nil then return false end
  local ok_td, td = pcall(function() return obj:get_type_definition() end)
  if ok_td and td then
    local f = td:get_field(field)
    if not f then return false end
    local ok = pcall(function() obj:set_field(field, value) end)
    if ok then return true end
    ok = pcall(function() f:set_data(obj, value) end)
    return ok
  end
  local ok = pcall(function() obj[field] = value end)
  return ok
end

local function safe_call(obj, method, ...)
  if obj == nil or method == nil then return nil end
  local ok, val = pcall(function(...) return obj[method](obj, ...) end, ...)
  if ok and val ~= nil then return val end
  ok, val = pcall(function(...) return obj:call(method, ...) end, ...)
  if ok and val ~= nil then return val end
  return nil
end

local function to_int(v, default)
  if v == nil then return default or 0 end
  local t = type(v)
  if t == "number" then return math.floor(v) end
  if t == "boolean" then return v and 1 or 0 end
  local n = tonumber(v)
  if n then return math.floor(n) end
  local ok, inner = pcall(function()
    if v.get_field then
      local val = v:get_field("mValue") or v:get_field("value") or v:get_field("Value")
      if val ~= nil then return val end
      local fv = v:get_field("v")
      if fv ~= nil and type(fv) == "number" then
        local td = v.get_type_definition and v:get_type_definition()
        local tname = td and td:get_full_name() or ""
        if tname:find("Fix") or tname:find("fix") then
          return math.floor(fv / 65536)
        end
        return fv
      end
    end
    return nil
  end)
  if ok and type(inner) == "number" then
    return math.floor(inner)
  end
  return default or 0
end

local function to_bool(v, default)
  if type(v) == "boolean" then return v end
  if v == nil then return default == true end
  return to_int(v, default and 1 or 0) ~= 0
end

local function get_array_item(arr, idx)
  if arr == nil then return nil end
  local ok, item = pcall(function() return arr[idx] end)
  if ok and item ~= nil then return item end
  ok, item = pcall(function() return arr:get_element(idx) end)
  if ok and item ~= nil then return item end
  ok, item = pcall(function() return arr:get_Item(idx) end)
  if ok and item ~= nil then return item end
  return nil
end

function M.clear_cache()
  _gbattle_td = nil
  _field_cache = {}
  _last_battle_frame = -1
  _prev_input_mask = 0
end

-- ---------------------------------------------------------------------------
-- gBattle Subsystem Accessors
-- ---------------------------------------------------------------------------

local function get_gbattle_field(field_name)
  if not _G.sdk then return nil end
  if not _gbattle_td then
    local ok, td = pcall(function() return sdk.find_type_definition("gBattle") end)
    if not ok or not td then return nil end
    _gbattle_td = td
  end
  local f = _field_cache[field_name]
  if f == nil then
    local ok, field = pcall(function() return _gbattle_td:get_field(field_name) end)
    if ok and field then
      f = field
      _field_cache[field_name] = field
    else
      _field_cache[field_name] = false
      return nil
    end
  elseif f == false then
    return nil
  end
  local ok, data = pcall(function() return f:get_data(nil) end)
  if ok then return data end
  return nil
end

-- ---------------------------------------------------------------------------
-- Live Button Input Detection (Hardware-Agnostic Battle Engine Reader)
-- Reads SF6's post-mapping battle input bitmask (works with Haute42 leverless,
-- XInput, DirectInput, PS4/PS5, arcade sticks, and keyboard identically).
-- ---------------------------------------------------------------------------

local function read_p1_input_mask(p1, sCommand)
  -- Path 1: Primary SF6 cPlayer battle input fields (pl_input_now / pl_input_new / pl_sw_now)
  local direct_fields = {
    "pl_input_now",
    "pl_input_new",
    "pl_sw_now",
    "m_input_now",
    "m_input_key",
    "mKey",
    "m_key",
    "KeyData",
  }
  for _, fname in ipairs(direct_fields) do
    local raw = safe_get(p1, fname)
    if raw ~= nil then
      local n = to_int(raw, -1)
      if n >= 0 then return n, "cPlayer." .. fname end
      local bits = safe_get(raw, "mKey") or safe_get(raw, "Bit") or safe_get(raw, "Key") or safe_get(raw, "mValue")
      if bits ~= nil then
        local bn = to_int(bits, -1)
        if bn >= 0 then return bn, "cPlayer." .. fname end
      end
    end
  end

  -- Path 2: gBattle.Command -> StorageData -> UserEngines[0]
  if sCommand then
    local storage = safe_get(sCommand, "StorageData")
    local engines = storage and safe_get(storage, "UserEngines")
    local u0 = engines and get_array_item(engines, 0)
    if u0 then
      local key_buf = safe_get(u0, "m_key_data")
        or safe_get(u0, "mKeyData")
        or safe_get(u0, "KeyData")
        or safe_get(u0, "m_input")
      if key_buf then
        local n = to_int(key_buf, -1)
        if n >= 0 then return n, "Command.UserEngines[0]" end
        local latest = get_array_item(key_buf, 0)
        if latest then
          local bits = safe_get(latest, "mKey") or safe_get(latest, "Key") or safe_get(latest, "Bit") or latest
          local bn = to_int(bits, -1)
          if bn >= 0 then return bn, "Command.UserEngines[0][0]" end
        end
      end
    end
  end

  -- Path 3: TrainingManager -> GetPLDatas()[0].cPlayer.pl_input_now
  if _G.sdk then
    local ok_tm, tm = pcall(function() return sdk.get_managed_singleton("app.training.TrainingManager") end)
    if ok_tm and tm then
      local pl_datas = safe_call(tm, "GetPLDatas")
      local d0 = pl_datas and get_array_item(pl_datas, 0)
      local tcp = d0 and safe_get(d0, "cPlayer")
      if tcp then
        local raw = safe_get(tcp, "pl_input_now") or safe_get(tcp, "pl_input_new")
        if raw ~= nil then
          local n = to_int(raw, -1)
          if n >= 0 then return n, "TrainingManager.pl_input_now" end
        end
      end
    end
  end

  -- Path 4: gBattle.Input if exposed
  local sInput = get_gbattle_field("Input")
  if sInput then
    local arr = safe_get(sInput, "mcInput") or safe_get(sInput, "mInput") or safe_get(sInput, "InputData")
    local i0 = arr and get_array_item(arr, 0)
    if i0 then
      local bits = safe_get(i0, "mKey") or safe_get(i0, "m_key") or safe_get(i0, "Key") or safe_get(i0, "Trigger")
      if bits ~= nil then
        local bn = to_int(bits, -1)
        if bn >= 0 then return bn, "gBattle.Input[0]" end
      end
    end
  end

  return 0, "none"
end

-- ---------------------------------------------------------------------------
-- Read Fighter Snapshot (P1 or P2)
-- ---------------------------------------------------------------------------

local function read_fighter(cPlayer, cTeam)
  if not cPlayer then return nil end

  local act_param = safe_get(cPlayer, "mpActParam")
  local act_part  = act_param and safe_get(act_param, "ActionPart")
  local engine    = act_part and safe_get(act_part, "_Engine")
  if not engine then return nil end

  local action_id    = to_int(safe_call(engine, "get_ActionID"), -1)
  local action_frame = to_int(safe_call(engine, "get_ActionFrame"), 0)
  local end_frame    = to_int(safe_call(engine, "get_ActionFrameNum"), 0)
  local margin_frame = to_int(safe_call(engine, "get_MarginFrame"), 0)

  local hit_stop     = to_int(safe_get(cPlayer, "hit_stop"), 0)
  local hit_stop_org = to_int(safe_get(cPlayer, "hit_stop_org"), 0)
  local dmg_time     = to_int(safe_get(cPlayer, "damage_time"), 0)
  local guard_time   = to_int(safe_get(cPlayer, "guard_time"), 0)
  local act_st       = to_int(safe_get(cPlayer, "act_st"), C.ACT_ST.NONE)
  local high_jump    = to_bool(safe_get(cPlayer, "high_jump_flag"), false)
  local bit_val      = to_int(safe_get(cPlayer, "BitValue"), 0)
  local drive        = to_int(safe_get(cPlayer, "focus_new"), C.DRIVE_GAUGE_MAX)
  local vital        = to_int(safe_get(cPlayer, "vital_new"), 0)

  -- Combo counter: SF6 tracks hit combo count on victim or team depending on patch
  local combo_cnt = to_int(
    safe_get(cPlayer, "combo_cnt")
      or safe_get(cPlayer, "mComboCount")
      or (cTeam and safe_get(cTeam, "mComboCount")),
    0
  )

  -- Actionable frame = end_frame - margin_frame (when margin_frame > 0)
  local actionable_frame = end_frame
  if margin_frame > 0 and margin_frame < end_frame then
    actionable_frame = end_frame - margin_frame
  end

  return {
    action_id        = action_id,
    action_frame     = action_frame,
    end_frame        = end_frame,
    margin_frame     = margin_frame,
    actionable_frame = actionable_frame,
    hit_stop         = hit_stop,
    hit_stop_org     = hit_stop_org,
    damage_time      = dmg_time,
    guard_time       = guard_time,
    act_st           = act_st,
    high_jump_flag   = high_jump,
    facing_right     = (bit_val & 128) == 128,
    drive            = drive,
    vital            = vital,
    combo_cnt        = combo_cnt,
    super_gauge      = cTeam and to_int(safe_get(cTeam, "mSuperGauge"), 0) or 0,
  }
end

-- ---------------------------------------------------------------------------
-- Read Global Battle Frame Counter
-- ---------------------------------------------------------------------------

local function read_battle_frame(p1, p2)
  local sWork = get_gbattle_field("Work")
  if sWork then
    local global_op = safe_get(sWork, "Global_Operation")
    local f = global_op and safe_get(global_op, "mFrame")
    if f ~= nil then
      return to_int(f, 0), true
    end
    local wf = safe_get(sWork, "mFrame") or safe_get(sWork, "Frame")
    if wf ~= nil then
      return to_int(wf, 0), true
    end
  end

  local sGame = get_gbattle_field("Game")
  if sGame then
    local gf = safe_get(sGame, "mFrame") or safe_get(sGame, "Frame") or safe_get(sGame, "mGameFrame")
    if gf ~= nil then
      return to_int(gf, 0), true
    end
  end

  -- Fallback: advance synthetic battle clock whenever simulation visibly ticks
  local ticked = (p1.action_frame ~= _last_p1_act_frame)
    or (p1.action_id ~= _last_p1_act_id)
    or (p1.hit_stop ~= _last_p1_hitstop)
    or (p2.damage_time ~= _last_p2_dmg_time)
  if ticked then
    _synthetic_frame = _synthetic_frame + 1
  end
  _last_p1_act_frame = p1.action_frame
  _last_p1_act_id    = p1.action_id
  _last_p1_hitstop   = p1.hit_stop
  _last_p2_dmg_time  = p2.damage_time

  return _synthetic_frame, false
end

-- ---------------------------------------------------------------------------
-- Training Mode Dummy Counter State Control (Normal / Counter / Punish Counter)
-- Writes TM_CounterSetting.DummyData.NC_TYPE / PC_TYPE (TM_COMMON_TYPE:
-- 0 = OFF, 1 = ON, 2 = RANDOM) and bumps SaveCount so SF6 applies immediately.
-- ---------------------------------------------------------------------------

local function get_training_data()
  if not _G.sdk then return nil end
  local ok, tm = pcall(function() return sdk.get_managed_singleton("app.training.TrainingManager") end)
  if not ok or not tm then return nil end
  return safe_get(tm, "_tData")
end

function M.get_dummy_counter_mode()
  local td = get_training_data()
  if not td then return nil end
  local cs = safe_get(td, "CounterSetting")
  local cd = cs and safe_get(cs, "DummyData")
  if not cd then return nil end

  local nc = to_int(safe_get(cd, "NC_TYPE"), 0)
  local pc = to_int(safe_get(cd, "PC_TYPE"), 0)
  if pc == 1 then return "punish" end
  if nc == 1 then return "counter" end
  if pc == 2 or nc == 2 then return "random" end
  return "normal"
end

function M.set_dummy_counter_mode(mode)
  local td = get_training_data()
  if not td then return false, "TrainingData unavailable" end

  local cs = safe_get(td, "CounterSetting")
  local cd = cs and safe_get(cs, "DummyData")
  if not cd then return false, "CounterSetting.DummyData unavailable" end

  local nc_val, pc_val = 0, 0
  if mode == "punish" then
    nc_val, pc_val = 0, 1
  elseif mode == "counter" then
    nc_val, pc_val = 1, 0
  else
    nc_val, pc_val = 0, 0
  end

  local ok_nc = safe_set(cd, "NC_TYPE", nc_val)
  local ok_pc = safe_set(cd, "PC_TYPE", pc_val)
  if not (ok_nc or ok_pc) then
    return false, "Could not write NC_TYPE / PC_TYPE"
  end

  -- Notify SF6 Training Mode engine of the settings change
  local sc = safe_get(td, "SaveCount")
  if sc ~= nil then
    safe_set(td, "SaveCount", to_int(sc, 0) + 1)
  end

  return true, mode
end

-- ---------------------------------------------------------------------------
-- Read P1 FighterID (Character ID) from TrainingManager if available
-- ---------------------------------------------------------------------------

function M.get_p1_fighter_id()
  local td = get_training_data()
  local menu = td and safe_get(td, "SelectMenu")
  local pdatas = menu and safe_get(menu, "PlayerDatas")
  local p1d = pdatas and get_array_item(pdatas, 0)
  local fid = p1d and safe_get(p1d, "FighterID")
  if fid ~= nil then return to_int(fid, nil) end
  return nil
end

-- ---------------------------------------------------------------------------
-- Switch P1 Character in SF6 Training Mode & Trigger Training Refresh
-- Verified against live SF6 app.training.TrainingManager.MenuFunc
-- (app.training.tf_SelectMenu.FuncData):
--   Void ChangeFighter(Int32 playerIdx, Int32 fighterId, Int32 colorOrCostumeA,
--     Int32 colorOrCostumeB, EConfigInputType inputType, Int32 keyConfigPreset,
--     Boolean negativeEdge, Boolean lowStickSensitivity)
-- ---------------------------------------------------------------------------

local function log_bridge(msg)
  if _G.log and log.info then
    pcall(log.info, "[SF6Toolkit] " .. tostring(msg))
  end
end

function M.switch_p1_fighter(target_fighter_id)
  if not _G.sdk then
    return false, "Not running inside REFramework"
  end

  local fid = math.floor(tonumber(target_fighter_id) or -1)
  if fid <= 0 then
    return false, "Invalid FighterID"
  end

  local ok_tm, tm = pcall(function() return sdk.get_managed_singleton("app.training.TrainingManager") end)
  if not ok_tm or not tm then
    return false, "TrainingManager unavailable (enter Training Mode first)"
  end

  -- Already using this character in Training Mode?
  local cur_id = M.get_p1_fighter_id()
  if cur_id == fid then
    return true, "Already active in Training Mode"
  end

  -- Avoid double-triggering while SF6 is already mid-refresh
  if safe_call(tm, "get_IsRefreshNow") == true then
    return false, "Training Mode is already reloading..."
  end

  -- Read current P1 control/preset settings so we preserve them across fighter swap
  local td = safe_get(tm, "_tData")
  local menu = td and safe_get(td, "SelectMenu")
  local pdatas = menu and safe_get(menu, "PlayerDatas")
  local p1d = pdatas and get_array_item(pdatas, 0)

  local input_type = p1d and to_int(safe_get(p1d, "InputType"), 0) or 0
  local key_preset = p1d and to_int(safe_get(p1d, "KeyConfigPreset"), 0) or 0
  local neg_edge   = p1d and to_bool(safe_get(p1d, "NegativeEdge"), false) or false
  local low_stick  = p1d and to_bool(safe_get(p1d, "LowStickSensitivity"), false) or false

  -- Primary path: Official SF6 Training Menu ChangeFighter method on MenuFunc (tf_SelectMenu.FuncData)
  local mfunc = safe_call(tm, "get_MenuFunc")
  if mfunc then
    local ok_cf, err_cf = pcall(function()
      mfunc:call("ChangeFighter", 0, fid, 0, 0, input_type, key_preset, neg_edge, low_stick)
    end)
    local req_after_cf = safe_call(tm, "get_IsReqRefresh")
    local fid_after_cf = M.get_p1_fighter_id()
    log_bridge(string.format(
      "MenuFunc.ChangeFighter(0, %d, 0, 0, %d, %d, %s, %s) -> ok=%s err=%s | fid=%s | IsReqRefresh=%s",
      fid, input_type, key_preset, tostring(neg_edge), tostring(low_stick),
      tostring(ok_cf), tostring(err_cf), tostring(fid_after_cf), tostring(req_after_cf)
    ))

    if ok_cf then
      -- Only invoke Apply / set_IsReqRefresh if ChangeFighter didn't already queue the refresh
      if req_after_cf ~= true then
        pcall(function() tm:call("Apply", true) end)
        local req_after_apply = safe_call(tm, "get_IsReqRefresh")
        log_bridge("Post-Apply(true) IsReqRefresh=" .. tostring(req_after_apply) .. " | fid=" .. tostring(M.get_p1_fighter_id()))
        if req_after_apply ~= true then
          pcall(function() tm:call("set_IsReqRefresh", true) end)
        end
      end
      return true, "Switching P1 via MenuFunc.ChangeFighter..."
    end
  end

  -- Fallback: direct SelectMenu.PlayerDatas[0] write + refresh request
  if not p1d then
    return false, "MenuFunc & SelectMenu.PlayerDatas[0] unavailable"
  end
  if not safe_set(p1d, "FighterID", fid) then
    return false, "Could not write PlayerDatas[0].FighterID"
  end
  safe_set(p1d, "CosutumeID", 0)
  safe_set(p1d, "ColorID", 0)
  local sc = safe_get(td, "SaveCount")
  if sc ~= nil then
    safe_set(td, "SaveCount", to_int(sc, 0) + 1)
  end
  pcall(function() tm:call("set_IsReqRefresh", true) end)

  return true, "Reloading Training Mode with new fighter..."
end

-- ---------------------------------------------------------------------------
-- Main Per-Frame Snapshot Poll
-- Returns nil when not in an active battle/training match.
-- ---------------------------------------------------------------------------

function M.poll_snapshot()
  if not _G.sdk then return nil end

  local sPlayer = get_gbattle_field("Player")
  if not sPlayer then return nil end

  local mcPlayer = safe_get(sPlayer, "mcPlayer")
  if not mcPlayer then return nil end

  local cP1 = get_array_item(mcPlayer, 0)
  local cP2 = get_array_item(mcPlayer, 1)
  if not cP1 or not cP2 then return nil end

  local sTeam  = get_gbattle_field("Team")
  local mcTeam = sTeam and safe_get(sTeam, "mcTeam")
  local cT1    = mcTeam and get_array_item(mcTeam, 0)
  local cT2    = mcTeam and get_array_item(mcTeam, 1)

  local p1 = read_fighter(cP1, cT1)
  local p2 = read_fighter(cP2, cT2)
  if not p1 or not p2 then return nil end

  local battle_frame, is_native_clock = read_battle_frame(p1, p2)
  local is_new_tick = (battle_frame ~= _last_battle_frame)
  _last_battle_frame = battle_frame

  local sCommand = get_gbattle_field("Command")
  local input_mask, input_source = read_p1_input_mask(cP1, sCommand)
  local just_pressed = input_mask & (~_prev_input_mask)
  if is_new_tick then
    _prev_input_mask = input_mask
  end

  -- Determine effective combo count (use whichever side tracks it non-zero)
  local combo_count = math.max(p1.combo_cnt, p2.combo_cnt)

  return {
    battle_frame    = battle_frame,
    is_native_clock = is_native_clock,
    is_new_tick     = is_new_tick,
    p1              = p1,
    p2              = p2,
    combo_count     = combo_count,
    input_mask      = input_mask,
    input_source    = input_source,
    just_pressed    = just_pressed,
  }
end

-- ---------------------------------------------------------------------------
-- Diagnostic Dumper (for quick field verification across SF6 updates)
-- ---------------------------------------------------------------------------

function M.build_diagnostic_dump()
  local lines = {
    "=== SF6Toolkit gBattle Diagnostic Dump ===",
    "Version: " .. C.VERSION,
  }
  if not _G.sdk then
    lines[#lines + 1] = "sdk global is nil (not running inside REFramework)"
    return table.concat(lines, "\n")
  end

  local function dump_fields(label, obj)
    lines[#lines + 1] = ""
    lines[#lines + 1] = "--- " .. label .. " ---"
    if not obj then
      lines[#lines + 1] = "  <nil>"
      return
    end
    local ok_td, td = pcall(function() return obj:get_type_definition() end)
    if not ok_td or not td then
      lines[#lines + 1] = "  <no type definition>: " .. tostring(obj)
      return
    end
    lines[#lines + 1] = "  Type: " .. tostring(td:get_full_name())
    local ok_f, fields = pcall(function() return td:get_fields() end)
    if ok_f and fields then
      for _, f in ipairs(fields) do
        local name = f:get_name()
        local ok_v, val = pcall(function() return f:get_data(obj) end)
        lines[#lines + 1] = string.format("  %-28s = %s", tostring(name), ok_v and tostring(val) or "<err>")
      end
    end
  end

  local sPlayer = get_gbattle_field("Player")
  local mcPlayer = sPlayer and safe_get(sPlayer, "mcPlayer")
  local cP1 = mcPlayer and get_array_item(mcPlayer, 0)
  dump_fields("cPlayer[0]", cP1)
  local act_param = cP1 and safe_get(cP1, "mpActParam")
  local act_part  = act_param and safe_get(act_param, "ActionPart")
  dump_fields("cPlayer[0].mpActParam", act_param)
  dump_fields("cPlayer[0].mpActParam.ActionPart", act_part)
  dump_fields("gBattle.Work", get_gbattle_field("Work"))
  dump_fields("gBattle.Command", get_gbattle_field("Command"))

  local td = get_training_data()
  local cs = td and safe_get(td, "CounterSetting")
  dump_fields("TrainingManager._tData.CounterSetting.DummyData", cs and safe_get(cs, "DummyData"))

  -- Dump TrainingManager fields & methods + SelectMenu / PlayerDatas[0] for character switching
  local function dump_methods(label, td_obj)
    lines[#lines + 1] = ""
    lines[#lines + 1] = "--- Methods: " .. label .. " ---"
    if not td_obj then
      lines[#lines + 1] = "  <type not found>"
      return
    end
    local ok_m, methods = pcall(function() return td_obj:get_methods() end)
    if ok_m and methods then
      for _, m in ipairs(methods) do
        local mname = tostring(m:get_name())
        local ok_rt, rt = pcall(function() return m:get_return_type() end)
        local rname = (ok_rt and rt and rt:get_name()) or "void"
        local params = {}
        local ok_pt, ptypes = pcall(function() return m:get_param_types() end)
        if ok_pt and ptypes then
          for _, pt in ipairs(ptypes) do
            params[#params + 1] = tostring(pt:get_name())
          end
        end
        lines[#lines + 1] = string.format("  %s %s(%s)", rname, mname, table.concat(params, ", "))
      end
    end
  end

  local ok_tm, tm = pcall(function() return sdk.get_managed_singleton("app.training.TrainingManager") end)
  if ok_tm and tm then
    dump_fields("app.training.TrainingManager", tm)
    local ok_tm_td, tm_td = pcall(function() return tm:get_type_definition() end)
    if ok_tm_td and tm_td then
      dump_methods("app.training.TrainingManager", tm_td)
    end

    -- Inspect FighterDesc, BattleDesc, StartTrainingDesc, MenuFunc, and UIFunc
    local fdescs = safe_call(tm, "get_StartFighterDescs")
    local fd0 = fdescs and get_array_item(fdescs, 0)
    local fd1 = fdescs and get_array_item(fdescs, 1)
    dump_fields("TrainingManager.StartFighterDescs[0]", fd0)
    dump_fields("TrainingManager.StartFighterDescs[1]", fd1)
    if fd0 then
      local ok_fdt, fdt = pcall(function() return fd0:get_type_definition() end)
      if ok_fdt and fdt then dump_methods("FighterDesc", fdt) end
    end

    local bdesc = safe_get(tm, "_BattleDesc")
    dump_fields("TrainingManager._BattleDesc", bdesc)
    if bdesc then
      local ok_bdt, bdt = pcall(function() return bdesc:get_type_definition() end)
      if ok_bdt and bdt then dump_methods("BattleDesc", bdt) end
    end

    local tdesc = safe_call(tm, "get_StartTrainingDesc")
    dump_fields("TrainingManager.StartTrainingDesc", tdesc)

    local mfunc = safe_call(tm, "get_MenuFunc")
    dump_fields("TrainingManager.MenuFunc", mfunc)
    if mfunc then
      local ok_mft, mft = pcall(function() return mfunc:get_type_definition() end)
      if ok_mft and mft then dump_methods("MenuFunc", mft) end
    end

    local uifunc = safe_call(tm, "get_UIFunc")
    dump_fields("TrainingManager.UIFunc", uifunc)
    if uifunc then
      local ok_uft, uft = pcall(function() return uifunc:get_type_definition() end)
      if ok_uft and uft then dump_methods("TrainingMenuFunc", uft) end
    end

    -- Inspect Capcom's ComboTrialManager, SkillData, ActionEngine, mpPlData, & BCM resource
    local ct = safe_get(tm, "ComboTrial")
    dump_fields("TrainingManager.ComboTrial", ct)
    if ct then
      local ok_ctt, ctt = pcall(function() return ct:get_type_definition() end)
      if ok_ctt and ctt then dump_methods("ComboTrialManager", ctt) end
    end

    local uiskills = safe_get(tm, "_UISkillData")
    local sk0 = uiskills and get_array_item(uiskills, 0)
    dump_fields("TrainingManager._UISkillData[0]", sk0)
    if sk0 then
      local ok_skt, skt = pcall(function() return sk0:get_type_definition() end)
      if ok_skt and skt then dump_methods("TrainingReversalData", skt) end
    end
  end

  -- Inspect P1 ActionEngine, mpPlData, & BCM (Battle Command / Move) Resource
  local p1_engine = act_part and safe_get(act_part, "_Engine")
  if p1_engine then
    local ok_et, et = pcall(function() return p1_engine:get_type_definition() end)
    if ok_et and et then dump_methods("ActionEngine", et) end
  end
  local p1_pldata = cP1 and safe_get(cP1, "mpPlData")
  dump_fields("cPlayer[0].mpPlData", p1_pldata)
  local sCmd2 = get_gbattle_field("Command")
  local bcm_arr = sCmd2 and safe_get(sCmd2, "mpBCMResource")
  local bcm0 = bcm_arr and get_array_item(bcm_arr, 0)
  dump_fields("gBattle.Command.mpBCMResource[0]", bcm0)
  if bcm0 then
    local ok_bt, bt = pcall(function() return bcm0:get_type_definition() end)
    if ok_bt and bt then dump_methods("BCMResource", bt) end
  end

  local sel_menu = td and safe_get(td, "SelectMenu")
  dump_fields("TrainingManager._tData.SelectMenu", sel_menu)
  local sel_pdatas = sel_menu and safe_get(sel_menu, "PlayerDatas")
  local sel_p1 = sel_pdatas and get_array_item(sel_pdatas, 0)
  dump_fields("TrainingManager._tData.SelectMenu.PlayerDatas[0]", sel_p1)
  if sel_menu then
    local ok_sm_td, sm_td = pcall(function() return sel_menu:get_type_definition() end)
    if ok_sm_td and sm_td then dump_methods("SelectMenu", sm_td) end
  end

  local extra_types = {
    "app.training.UITrainingMenu",
    "app.battle.bBattleFlow",
    "app.BattleFlow",
    "app.FBattleMediator",
  }
  for _, tname in ipairs(extra_types) do
    local ok_et, etd = pcall(function() return sdk.find_type_definition(tname) end)
    if ok_et and etd then
      dump_methods(tname, etd)
    end
  end

  local sCmd = get_gbattle_field("Command")
  local storage = sCmd and safe_get(sCmd, "StorageData")
  local engines = storage and safe_get(storage, "UserEngines")
  local u0 = engines and get_array_item(engines, 0)
  dump_fields("Command.StorageData.UserEngines[0]", u0)

  return table.concat(lines, "\n")
end

return M
