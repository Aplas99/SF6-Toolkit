-- =============================================================================
-- tests/run_tests.lua
-- Pure-Lua unit & 60Hz combo simulation test suite for SF6Toolkit.
-- Tests:
--   1. JSON encode/decode round-trip
--   2. timing_math cancel & link evaluations (on-beat, buffered, early, late)
--   3. Ken registry & combo loading
--   4. Simulated 60Hz execution of BnB #1 (5MP > 5HP xx 623HP):
--      - Full on-beat completion
--      - Late cancel drop (DP comes out after 5HP recovery)
--      - Early press drop
--   5. Simulated 60Hz execution of BnB #2 (2MK xx DRC , 5MP > 5HP xx 623HP):
--      - Full completion with auto-DRC + DR link timing
--      - Too-late DR link drop
--   6. 1-Click Move ActionID Calibration ("Learn Mode")
-- =============================================================================

package.path = "src/?.lua;./SF6Toolkit/src/?.lua;" .. package.path

local C           = require("sf6_toolkit.core.constants")
local json        = require("sf6_toolkit.core.json")
local config      = require("sf6_toolkit.core.config")
local sfx         = require("sf6_toolkit.core.sfx")
local registry    = require("sf6_toolkit.combo.registry")
local timing_math = require("sf6_toolkit.combo.timing_math")
local tracker     = require("sf6_toolkit.combo.tracker")
local ken         = require("sf6_toolkit.characters.ken.init")
local c_viper     = require("sf6_toolkit.characters.c_viper.init")

local passed = 0
local failed = 0

local function assert_eq(actual, expected, msg)
  if actual ~= expected then
    failed = failed + 1
    error(string.format("FAIL: %s (expected=%s, actual=%s)", msg, tostring(expected), tostring(actual)), 2)
  end
end

local function assert_true(cond, msg)
  if not cond then
    failed = failed + 1
    error("FAIL: " .. msg, 2)
  end
end

local function run_test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("[PASS] " .. name)
  else
    failed = failed + 1
    print("[FAIL] " .. name .. " -> " .. tostring(err))
  end
end

-- Helper to construct a synthetic 60Hz SF6 snapshot
local function make_snap(opts)
  return {
    battle_frame    = opts.bf or 1,
    is_native_clock = true,
    is_new_tick     = true,
    combo_count     = opts.combo or 0,
    input_mask      = opts.input or 0,
    just_pressed    = opts.pressed or 0,
    p1 = {
      action_id        = opts.p1_id or 0,
      action_frame     = opts.p1_frame or 0,
      end_frame        = opts.p1_end or 20,
      margin_frame     = opts.p1_margin or 0,
      actionable_frame = opts.p1_act or (opts.p1_end or 20),
      hit_stop         = opts.p1_hs or 0,
      hit_stop_org     = opts.p1_hs_org or 0,
      damage_time      = 0,
      guard_time       = 0,
      act_st           = opts.p1_st or C.ACT_ST.STAND,
      facing_right     = true,
      drive            = opts.p1_drive or C.DRIVE_GAUGE_MAX,
      vital            = 10000,
      combo_cnt        = opts.combo or 0,
      super_gauge      = 0,
    },
    p2 = {
      action_id        = opts.p2_id or 0,
      action_frame     = 0,
      end_frame        = 0,
      margin_frame     = 0,
      actionable_frame = 0,
      hit_stop         = opts.p1_hs or 0,
      hit_stop_org     = opts.p1_hs_org or 0,
      damage_time      = opts.p2_dmg or 0,
      guard_time       = opts.p2_guard or 0,
      act_st           = opts.p2_st or ((opts.p2_dmg and opts.p2_dmg > 0) and C.ACT_ST.DAMAGE or C.ACT_ST.STAND),
      facing_right     = false,
      drive            = C.DRIVE_GAUGE_MAX,
      vital            = 10000,
      combo_cnt        = opts.combo or 0,
      super_gauge      = 0,
    },
  }
end

-- Initialize isolated test data dir and register characters
config.init("tests/.tmp_data")
ken.register()
c_viper.register()

-- ---------------------------------------------------------------------------
-- Test 1: JSON round-trip
-- ---------------------------------------------------------------------------
run_test("JSON encode/decode round-trip", function()
  local sample = {
    hud_visible = true,
    hud_x = 0.25,
    moves = { ["5MP"] = { 601 }, ["623HP"] = { 907, 908 } },
    label = 'Ken "Classic"\nBnB',
  }
  local encoded = json.encode(sample, true)
  local decoded, err = json.decode(encoded)
  assert_eq(err, nil, "JSON decode error should be nil")
  assert_eq(decoded.hud_visible, true, "boolean preserved")
  assert_eq(decoded.hud_x, 0.25, "float preserved")
  assert_eq(decoded.moves["5MP"][1], 601, "nested array preserved")
  assert_eq(decoded.moves["623HP"][2], 908, "nested array elem 2 preserved")
  assert_eq(decoded.label, sample.label, "escaped string preserved")
end)

-- ---------------------------------------------------------------------------
-- Test 2: timing_math Cancel & Link Evaluation
-- ---------------------------------------------------------------------------
run_test("timing_math cancel on-beat, early, late & drop", function()
  -- Hitstop = 10 -> sweet_spot = 9, win_end = 14
  local perf = timing_math.evaluate_cancel_hit({
    transition = C.TRANSITION.CANCEL,
    elapsed_since_hit = 9,
    hitstop_total = 10,
    from_name = "5HP",
    to_name = "623HP",
  })
  assert_eq(perf.grade, C.GRADE.PERFECT, "delta 0 should be PERFECT")
  assert_eq(perf.delta, 0, "delta should be 0")

  local early_hit = timing_math.evaluate_cancel_hit({
    transition = C.TRANSITION.CANCEL,
    elapsed_since_hit = 5,
    hitstop_total = 10,
    from_name = "5HP",
    to_name = "623HP",
  })
  assert_eq(early_hit.grade, C.GRADE.GOOD_EARLY, "early hit should be GOOD_EARLY")
  assert_eq(early_hit.delta, -4, "delta should be -4")

  local late_drop = timing_math.evaluate_cancel_drop({
    transition = C.TRANSITION.CANCEL,
    reason = "late_action",
    elapsed_since_hit = 18,
    hitstop_total = 10,
    from_name = "5HP",
    to_name = "623HP",
  })
  assert_eq(late_drop.grade, C.GRADE.DROP_LATE, "late action drop should be DROP_LATE")
  assert_true(late_drop.delta > 0, "late drop delta must be positive")
end)

run_test("timing_math link 4f buffer, slack & early/late drops", function()
  local buf_perf = timing_math.evaluate_link_hit({
    gap_frames = 0,
    raw_press_rel = -2,
    link_slack = 3,
    from_name = "2LP",
    to_name = "5LK",
  })
  assert_eq(buf_perf.grade, C.GRADE.PERFECT, "buffered frame-1 link should be PERFECT")
  assert_eq(buf_perf.delta, -2, "buffered delta should reflect -2f")

  local late_hit = timing_math.evaluate_link_hit({
    gap_frames = 2,
    link_slack = 3,
    from_name = "2LP",
    to_name = "5LK",
  })
  assert_eq(late_hit.grade, C.GRADE.GOOD_LATE, "2f gap within 3f slack should be GOOD_LATE")
  assert_eq(late_hit.delta, 2, "delta should be +2")

  local early_drop = timing_math.evaluate_link_drop({
    reason = "early_press",
    press_rel = -7,
    link_slack = 3,
    from_name = "2LP",
    to_name = "5LK",
  })
  assert_eq(early_drop.grade, C.GRADE.DROP_EARLY, "-7f before actionable should be DROP_EARLY")
  assert_eq(early_drop.delta, -7, "early drop delta should be -7")
end)

-- ---------------------------------------------------------------------------
-- Test 3: Ken Registry & Starter Combos
-- ---------------------------------------------------------------------------
run_test("Ken character registration & 4 combos (2 BnB + 2 Run Stop)", function()
  local ch = registry.get_character("ken")
  assert_true(ch ~= nil, "Ken must be registered")
  assert_eq(ch.fighter_id, C.FIGHTER_ID.KEN, "Ken fighter ID should be 10")
  assert_eq(#ch.combos, 4, "Ken should have 4 active combos (2 BnBs + 2 Run Stops)")
  assert_eq(ch.combos[1].id, "ken_bnb_tc_dp", "Combo 1 ID")
  assert_eq(ch.combos[2].id, "ken_drc_2mk_bnb", "Combo 2 ID")
  assert_eq(ch.combos[3].id, "ken_run_stop_pc_bnb", "Combo 3 ID (Run Stop PC)")
  assert_eq(ch.combos[4].id, "ken_drc_run_stop_bnb", "Combo 4 ID (DRC Run Stop)")
end)

-- ---------------------------------------------------------------------------
-- Test 4: Simulate BnB #1 (ST.MP > ST.HP XX H.DP) Full Completion & Late Drop
-- ---------------------------------------------------------------------------
run_test("BnB #1 (ST.MP > ST.HP XX H.DP) full on-beat completion", function()
  tracker.set_active_combo("ken", "ken_bnb_tc_dp")

  -- Frame 10: Idle
  tracker.update(make_snap({ bf = 10, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  -- Frame 11: Start ST.MP (ID 604)
  tracker.update(make_snap({ bf = 11, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.IN_STEP, "Should enter step 1")
  assert_eq(tracker.get_state().step_idx, 1, "Should be on step 1")

  -- Frame 16: ST.MP hits P2 (hitstop 10, P2 damage_time 18)
  tracker.update(make_snap({ bf = 16, p1_id = 604, p1_frame = 5, p1_end = 20, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 18, combo = 1 }))

  -- Frame 25: Cancel into ST.HP Chin Buster (ID 677), elapsed = 9 (sweet spot = 9 -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 25, p1_id = 677, p1_frame = 1, p1_end = 28, p1_st = C.ACT_ST.ATCK, p2_dmg = 15, combo = 1 }))
  local st = tracker.get_state()
  assert_eq(st.step_idx, 2, "Should advance to step 2 (ST.HP)")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "ST.MP > ST.HP on frame 9 should be PERFECT")
  assert_eq(st.last_result.delta, 0, "ST.MP > ST.HP delta should be 0f")

  -- Frame 34: ST.HP hits P2 (hitstop 12, combo = 2)
  tracker.update(make_snap({ bf = 34, p1_id = 677, p1_frame = 9, p1_end = 28, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 2 }))

  -- Frame 45: Special cancel into H.DP (ID 957), elapsed = 11 (sweet spot = 11 -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 45, p1_id = 957, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 18, combo = 2 }))
  st = tracker.get_state()
  assert_eq(st.step_idx, 3, "Should advance to step 3 (H.DP)")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "ST.HP XX H.DP on frame 11 should be PERFECT")

  -- Frame 52: H.DP hits P2 (combo = 3) -> COMBO COMPLETE!
  tracker.update(make_snap({ bf = 52, p1_id = 957, p1_frame = 7, p1_end = 45, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 3 }))
  st = tracker.get_state()
  assert_eq(st.phase, tracker.PHASE.COMPLETED, "Combo should be COMPLETED")
  assert_eq(st.stats.completed, 1, "Completed count should be 1")
  assert_eq(st.stats.streak, 1, "Streak should be 1")
end)

run_test("BnB #1 late special cancel drop gives exact +Nf LATE feedback", function()
  tracker.set_active_combo("ken", "ken_bnb_tc_dp")
  tracker.update(make_snap({ bf = 100, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  -- ST.MP start + hit
  tracker.update(make_snap({ bf = 101, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 106, p1_id = 604, p1_frame = 5, p1_end = 20, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 18, combo = 1 }))
  -- ST.HP TC start + hit
  tracker.update(make_snap({ bf = 115, p1_id = 677, p1_frame = 1, p1_end = 28, p1_st = C.ACT_ST.ATCK, p2_dmg = 15, combo = 1 }))
  tracker.update(make_snap({ bf = 124, p1_id = 677, p1_frame = 9, p1_end = 28, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 20, combo = 2 }))
  -- ST.HP recovers back to neutral WITHOUT cancelling (frame 143)
  tracker.update(make_snap({ bf = 143, p1_id = 0, p1_frame = 1, p1_st = C.ACT_ST.STAND, p2_dmg = 2, combo = 2 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.RECOVERY_GAP, "Should enter RECOVERY_GAP")
  -- H.DP comes out 2 frames AFTER ST.HP recovered (frame 145) -> LATE CANCEL DROP!
  tracker.update(make_snap({ bf = 145, p1_id = 957, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, combo = 0 }))
  local st = tracker.get_state()
  assert_eq(st.phase, tracker.PHASE.DROPPED, "Should mark combo DROPPED")
  assert_eq(st.failed_step, 3, "Drop should be attributed to step 3 (H.DP)")
  assert_eq(st.last_result.grade, C.GRADE.DROP_LATE, "Grade should be DROP_LATE")
  assert_true(st.last_result.delta > 0, "Delta should be positive (LATE)")
end)

-- ---------------------------------------------------------------------------
-- Test 5: Simulate BnB #2 (CR.MK XX DRC , ST.MP > ST.HP XX H.DP)
-- ---------------------------------------------------------------------------
run_test("BnB #2 (CR.MK XX DRC , ST.MP > ST.HP XX H.DP) with auto-DRC detection", function()
  tracker.set_active_combo("ken", "ken_drc_2mk_bnb")
  tracker.update(make_snap({ bf = 200, p1_id = 0, p1_st = C.ACT_ST.STAND, p1_drive = 60000 }))

  -- Start CR.MK (ID 634)
  tracker.update(make_snap({ bf = 201, p1_id = 634, p1_frame = 1, p1_end = 26, p1_st = C.ACT_ST.ATCK, p1_drive = 60000 }))
  -- CR.MK hits P2 on frame 208
  tracker.update(make_snap({ bf = 208, p1_id = 634, p1_frame = 7, p1_end = 26, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p1_drive = 60000, p2_dmg = 24, combo = 1 }))
  -- Drive Rush Cancel on frame 217 (drive drops from 60000 to 30000, ACT_ST.DASH, arbitrary ID 412)
  tracker.update(make_snap({ bf = 217, p1_id = 412, p1_frame = 1, p1_end = 25, p1_st = C.ACT_ST.DASH, p1_drive = 30000, p2_dmg = 22, combo = 1 }))
  local st = tracker.get_state()
  assert_eq(st.step_idx, 2, "Auto-DRC should advance to step 2 (DRC)")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "DRC on sweet spot should be PERFECT")

  -- 9 frames inside Drive Rush -> press ST.MP (604) on frame 226 (frame 1 out of DR = 0f PERFECT link!)
  tracker.update(make_snap({ bf = 225, p1_id = 412, p1_frame = 9, p1_end = 25, p1_st = C.ACT_ST.DASH, p1_drive = 30000, p2_dmg = 14, combo = 1 }))
  tracker.update(make_snap({ bf = 226, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK, p1_drive = 30000, p2_dmg = 13, combo = 1 }))
  st = tracker.get_state()
  assert_eq(st.step_idx, 3, "DR -> ST.MP should advance to step 3")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "Frame-1 DR link should be PERFECT")

  -- ST.MP hits -> ST.HP TC (677) -> hits -> H.DP (957) -> hits -> COMPLETE
  tracker.update(make_snap({ bf = 231, p1_id = 604, p1_frame = 5, p1_end = 20, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p1_drive = 30000, p2_dmg = 20, combo = 2 }))
  tracker.update(make_snap({ bf = 240, p1_id = 677, p1_frame = 1, p1_end = 28, p1_st = C.ACT_ST.ATCK, p1_drive = 30000, p2_dmg = 18, combo = 2 }))
  tracker.update(make_snap({ bf = 249, p1_id = 677, p1_frame = 9, p1_end = 28, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p1_drive = 30000, p2_dmg = 20, combo = 3 }))
  tracker.update(make_snap({ bf = 258, p1_id = 957, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p1_drive = 30000, p2_dmg = 18, combo = 3 }))
  tracker.update(make_snap({ bf = 265, p1_id = 957, p1_frame = 7, p1_end = 45, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.SPECIAL, p1_drive = 30000, p2_dmg = 28, combo = 4 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "BnB #2 should complete cleanly")
end)

-- ---------------------------------------------------------------------------
-- Test 6: Smart Target-Combo Calibration (Chin Buster requires ST.MP -> direct cancel!)
-- ---------------------------------------------------------------------------
run_test("Smart Learn differentiates Chin Buster from standalone ST.MP + ST.HP", function()
  tracker.set_active_combo("ken", "ken_bnb_tc_dp")
  tracker.start_learn_move("ST.HP_TC")
  tracker.update(make_snap({ bf = 300, p1_id = 0, p1_st = C.ACT_ST.STAND }))

  -- Attempt 1 (WRONG): ST.MP (604) -> recovers to neutral (0) -> standalone ST.HP (605)
  tracker.update(make_snap({ bf = 301, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK }))
  assert_eq(tracker.get_state().learn_move_key, "ST.HP_TC", "Must NOT capture ST.MP itself")
  tracker.update(make_snap({ bf = 321, p1_id = 0, p1_frame = 1, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 322, p1_id = 605, p1_frame = 1, p1_end = 28, p1_st = C.ACT_ST.ATCK }))
  assert_eq(tracker.get_state().learn_move_key, "ST.HP_TC", "Must reject standalone ST.HP after recovery")

  -- Attempt 2 (RIGHT): ST.MP (604) -> cancels DIRECTLY into Chin Buster 2nd hit (742)
  tracker.update(make_snap({ bf = 350, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 351, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 360, p1_id = 742, p1_frame = 1, p1_end = 28, p1_st = C.ACT_ST.ATCK }))

  local ch = registry.get_character("ken")
  assert_eq(ch.moves["ST.HP_TC"].action_ids[1], 742, "ST.HP_TC should capture Chin Buster ID 742")
  assert_eq(ch.moves["ST.HP_TC"].calibrated, true, "ST.HP_TC should be marked calibrated")
  assert_eq(tracker.get_state().learn_move_key, nil, "Learn mode should auto-exit after capture")

  -- Cleanup back to defaults
  registry.reset_character_calibrations("ken")
  assert_eq(ch.moves["ST.HP_TC"].action_ids[1], 677, "Reset should restore verified default ID 677")
end)

-- ---------------------------------------------------------------------------
-- Test 7: Run Stop #1 Full 60Hz Execution (CR.HP (PC) XX RUN > STOP , ST.MP > ST.HP XX H.DP)
-- ---------------------------------------------------------------------------
run_test("Run Stop #1 (CR.HP XX RUN > STOP , ST.MP > ST.HP XX H.DP) full completion", function()
  tracker.set_active_combo("ken", "ken_run_stop_pc_bnb")
  tracker.update(make_snap({ bf = 400, p1_id = 0, p1_st = C.ACT_ST.STAND }))

  -- Step 1: CR.HP (608) starts & lands Punish Counter (huge hitstun = 34f, hitstop = 12f)
  tracker.update(make_snap({ bf = 401, p1_id = 608, p1_frame = 1, p1_end = 30, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 409, p1_id = 608, p1_frame = 8, p1_end = 30, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p2_dmg = 34, combo = 1 }))

  -- Step 2: Special cancel into RUN (940) on frame 420 (elapsed 11 = sweet spot -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 420, p1_id = 940, p1_frame = 1, p1_end = 35, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 34, combo = 1 }))
  local st = tracker.get_state()
  assert_eq(st.step_idx, 2, "Should advance to step 2 (RUN)")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "CR.HP XX RUN should be PERFECT")

  -- Step 3: Stance cancel RUN -> Emergency STOP (941) at frame 431 (elapsed 11 = sweet spot -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 430, p1_id = 940, p1_frame = 11, p1_end = 35, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 24, combo = 1 }))
  tracker.update(make_snap({ bf = 431, p1_id = 941, p1_frame = 1, p1_end = 16, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 23, combo = 1 }))
  st = tracker.get_state()
  assert_eq(st.step_idx, 3, "Should advance to step 3 (STOP)")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "RUN > STOP on frame 11 should be PERFECT")

  -- STOP recovers 16 frames -> at frame 446 P1 is at frame 16, P2 still has 8f hitstun (+7 -> ST.MP 5f links!)
  tracker.update(make_snap({ bf = 446, p1_id = 941, p1_frame = 16, p1_end = 16, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 8, combo = 1, pressed = C.KEY_FLAG.MP }))
  -- Step 4: Frame-1 buffered link into ST.MP (604) on frame 447!
  tracker.update(make_snap({ bf = 447, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK, p2_dmg = 7, combo = 1 }))
  st = tracker.get_state()
  assert_eq(st.step_idx, 4, "Should advance to step 4 (ST.MP link after STOP)")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "Frame-1 link out of STOP should be PERFECT")

  -- Step 5 & 6: ST.MP hits -> ST.HP (677) -> hits -> H.DP (957) -> hits -> COMPLETE!
  tracker.update(make_snap({ bf = 452, p1_id = 604, p1_frame = 5, p1_end = 20, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 18, combo = 2 }))
  tracker.update(make_snap({ bf = 461, p1_id = 677, p1_frame = 1, p1_end = 28, p1_st = C.ACT_ST.ATCK, p2_dmg = 15, combo = 2 }))
  tracker.update(make_snap({ bf = 470, p1_id = 677, p1_frame = 9, p1_end = 28, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 3 }))
  tracker.update(make_snap({ bf = 481, p1_id = 957, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 18, combo = 3 }))
  tracker.update(make_snap({ bf = 488, p1_id = 957, p1_frame = 7, p1_end = 45, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 28, combo = 4 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Run Stop #1 should complete cleanly")
end)

-- ---------------------------------------------------------------------------
-- Test 8: Run Stop Early-Link Drop & Smart Learn for STOP (requires RUN)
-- ---------------------------------------------------------------------------
run_test("Run Stop early ST.MP press before 4f buffer gives exact EARLY drop", function()
  tracker.set_active_combo("ken", "ken_run_stop_pc_bnb")
  tracker.update(make_snap({ bf = 500, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 501, p1_id = 608, p1_frame = 1, p1_end = 30, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 509, p1_id = 608, p1_frame = 8, p1_end = 30, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p2_dmg = 34, combo = 1 }))
  tracker.update(make_snap({ bf = 520, p1_id = 940, p1_frame = 1, p1_end = 35, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 34, combo = 1 }))
  tracker.update(make_snap({ bf = 531, p1_id = 941, p1_frame = 1, p1_end = 16, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 23, combo = 1 }))

  -- Player mashes MP way too early on frame 539 (8 frames before STOP recovery end at 547 -> 4f before buffer!)
  tracker.update(make_snap({ bf = 539, p1_id = 941, p1_frame = 9, p1_end = 16, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 15, combo = 1, pressed = C.KEY_FLAG.MP }))
  -- STOP finishes recovery at 547 -> idle, ST.MP never comes out!
  tracker.update(make_snap({ bf = 547, p1_id = 0, p1_frame = 1, p1_st = C.ACT_ST.STAND, p2_dmg = 7, combo = 1 }))
  -- Timeout after P2 recovers
  tracker.update(make_snap({ bf = 555, p1_id = 0, p1_frame = 9, p1_st = C.ACT_ST.STAND, p2_dmg = 0, combo = 0 }))

  local st = tracker.get_state()
  assert_eq(st.phase, tracker.PHASE.DROPPED, "Should mark combo DROPPED")
  assert_eq(st.failed_step, 4, "Drop should be attributed to step 4 (ST.MP)")
  assert_eq(st.last_result.grade, C.GRADE.DROP_EARLY, "Early press before 4f buffer should be DROP_EARLY")
  assert_eq(st.last_result.delta, -8, "Exact early delta should be -8f")
end)

run_test("Smart Learn for STOP requires RUN -> direct cancel (ignores standalone LK)", function()
  tracker.set_active_combo("ken", "ken_run_stop_pc_bnb")
  tracker.start_learn_move("STOP")
  tracker.update(make_snap({ bf = 600, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  -- Standalone ST.LK (603) must be ignored
  tracker.update(make_snap({ bf = 601, p1_id = 603, p1_frame = 1, p1_end = 18, p1_st = C.ACT_ST.ATCK }))
  assert_eq(tracker.get_state().learn_move_key, "STOP", "Must ignore standalone ST.LK")
  -- RUN (940) -> direct cancel into Emergency STOP (945)
  tracker.update(make_snap({ bf = 620, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 621, p1_id = 940, p1_frame = 1, p1_end = 35, p1_st = C.ACT_ST.SPECIAL }))
  assert_eq(tracker.get_state().learn_move_key, "STOP", "Must not bind RUN itself")
  tracker.update(make_snap({ bf = 632, p1_id = 945, p1_frame = 1, p1_end = 16, p1_st = C.ACT_ST.SPECIAL }))
  local ch = registry.get_character("ken")
  assert_eq(ch.moves["STOP"].action_ids[1], 945, "STOP should capture ID 945")
  registry.reset_character_calibrations("ken")
end)

-- ---------------------------------------------------------------------------
-- Test 9: 1-Button Parry Macro Binding & Smart DRC Calibration
-- ---------------------------------------------------------------------------
run_test("1-Button Parry Macro calibration strips directions and saves bitmask", function()
  local cfg = config.get()
  cfg.macro_parry_mask = 0
  tracker.start_learn_macro("macro_parry_mask", "Parry / DRC Macro")
  -- Player holds DOWN (0x2) + presses 1-button Parry macro (MP+MK = 0x120)
  tracker.update(make_snap({ bf = 700, p1_id = 0, p1_st = C.ACT_ST.SIT, input = 0x2 | 0x120, pressed = 0x120 }))
  assert_eq(cfg.macro_parry_mask, 0x120, "Should bind MP+MK (0x120) without DOWN bit")
  assert_eq(tracker.get_state().learn_macro_key, nil, "Should exit macro learn mode after capture")
end)

run_test("Smart DRC Learn skips starter normal, binds DRC ID + auto-binds Parry macro", function()
  local cfg = config.get()
  cfg.macro_parry_mask = 0
  tracker.set_active_combo("ken", "ken_drc_2mk_bnb")
  tracker.start_learn_move("DRC")
  tracker.update(make_snap({ bf = 750, p1_id = 0, p1_st = C.ACT_ST.STAND, p1_drive = 60000 }))

  -- Starter CR.MK (#634) must NOT be bound as DRC
  tracker.update(make_snap({ bf = 751, p1_id = 634, p1_frame = 1, p1_end = 26, p1_st = C.ACT_ST.ATCK, p1_drive = 60000 }))
  assert_eq(tracker.get_state().learn_move_key, "DRC", "Must skip starter normal CR.MK")

  -- Cancel directly into DRC (#415) with 1-button custom macro (0x400), even with Infinite Drive (60000)!
  tracker.update(make_snap({ bf = 760, p1_id = 415, p1_frame = 1, p1_end = 25, p1_st = C.ACT_ST.DASH, p1_drive = 60000, input = 0x400, pressed = 0x400 }))
  local ch = registry.get_character("ken")
  assert_eq(ch.moves["DRC"].action_ids[1], 415, "DRC should capture ActionID 415")
  assert_eq(ch.moves["DRC"].calibrated, true, "DRC should be marked calibrated")
  assert_eq(cfg.macro_parry_mask, 0x400, "DRC Smart Learn should auto-bind custom Parry macro 0x400")

  -- Verify DRC works in BnB #2 even when Training Mode keeps Drive full (60000)
  tracker.set_active_combo("ken", "ken_drc_2mk_bnb")
  tracker.update(make_snap({ bf = 800, p1_id = 0, p1_st = C.ACT_ST.STAND, p1_drive = 60000 }))
  tracker.update(make_snap({ bf = 801, p1_id = 634, p1_frame = 1, p1_end = 26, p1_st = C.ACT_ST.ATCK, p1_drive = 60000 }))
  tracker.update(make_snap({ bf = 808, p1_id = 634, p1_frame = 7, p1_end = 26, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p1_drive = 60000, p2_dmg = 24, combo = 1 }))
  tracker.update(make_snap({ bf = 817, p1_id = 415, p1_frame = 1, p1_end = 25, p1_st = C.ACT_ST.DASH, p1_drive = 60000, p2_dmg = 22, combo = 1 }))
  assert_eq(tracker.get_state().step_idx, 2, "Calibrated DRC should advance to step 2 even with full Drive")

  registry.reset_character_calibrations("ken")
  cfg.macro_parry_mask = 0
end)

-- ---------------------------------------------------------------------------
-- Test 10: Auto Punish Counter Dummy Mode for Non-DRC Run Stop Combos
-- ---------------------------------------------------------------------------
run_test("Auto Punish Counter sets dummy for non-DRC Run Stop and resets for DRC Run Stop", function()
  local schema = require("sf6_toolkit.combo.schema")
  local game_bridge = require("sf6_toolkit.core.game_bridge")
  local ch = registry.get_character("ken")

  assert_eq(schema.resolve_counter_mode(ch.combos_by_id["ken_bnb_tc_dp"]), "normal", "BnB #1 should be normal")
  assert_eq(schema.resolve_counter_mode(ch.combos_by_id["ken_drc_2mk_bnb"]), "normal", "BnB #2 (DRC) should be normal")
  assert_eq(schema.resolve_counter_mode(ch.combos_by_id["ken_run_stop_pc_bnb"]), "punish", "Run Stop #1 (no DRC) must require punish")
  assert_eq(schema.resolve_counter_mode(ch.combos_by_id["ken_drc_run_stop_bnb"]), "normal", "Run Stop #2 (has DRC) should be normal")

  -- Mock game_bridge.set_dummy_counter_mode to verify tracker invokes it on combo switch
  local orig_set = game_bridge.set_dummy_counter_mode
  local calls = {}
  game_bridge.set_dummy_counter_mode = function(mode)
    calls[#calls + 1] = mode
    return true, mode
  end

  tracker.set_active_combo("ken", "ken_run_stop_pc_bnb")
  assert_eq(calls[#calls], "punish", "Selecting non-DRC Run Stop must set dummy to punish")

  tracker.set_active_combo("ken", "ken_drc_run_stop_bnb")
  assert_eq(calls[#calls], "normal", "Selecting DRC Run Stop must restore dummy to normal")

  game_bridge.set_dummy_counter_mode = orig_set
end)

-- ---------------------------------------------------------------------------
-- Test 11: Pleasant SFX Triggers for Correct & Incorrect Actions
-- ---------------------------------------------------------------------------
run_test("SFX fires step_perfect/combo_complete on hit and drop_wrong on drop", function()
  local cfg = config.get()
  cfg.sfx_enabled = true
  cfg.sfx_step_cues = true
  cfg.sfx_error_cues = true
  cfg.sfx_volume = 0.40

  tracker.set_active_combo("ken", "ken_bnb_tc_dp")
  sfx.clear_last_event()

  -- Step 1: ST.MP hits -> Step 2: ST.HP on beat -> step_perfect (pitch step 1)
  tracker.update(make_snap({ bf = 900, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 901, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 906, p1_id = 604, p1_frame = 5, p1_end = 20, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 18, combo = 1 }))
  tracker.update(make_snap({ bf = 915, p1_id = 677, p1_frame = 1, p1_end = 28, p1_st = C.ACT_ST.ATCK, p2_dmg = 15, combo = 1 }))
  local ev1 = sfx.get_last_event()
  assert_true(ev1 ~= nil, "SFX should fire on successful Target Combo transition")
  assert_eq(ev1.event, "step_perfect", "On-beat transition should play step_perfect")
  assert_eq(ev1.step, 1, "First transition should play pentatonic pitch step 1")

  -- Step 2 hits -> Step 3 H.DP hits -> combo_complete
  tracker.update(make_snap({ bf = 924, p1_id = 677, p1_frame = 9, p1_end = 28, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 2 }))
  tracker.update(make_snap({ bf = 935, p1_id = 957, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 18, combo = 2 }))
  assert_eq(sfx.get_last_event().event, "step_perfect", "Cancel into H.DP should play step_perfect")
  tracker.update(make_snap({ bf = 942, p1_id = 957, p1_frame = 7, p1_end = 45, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 28, combo = 3 }))
  assert_eq(sfx.get_last_event().event, "combo_complete", "Landing final hit should play combo_complete")

  -- Incorrect action: wrong follow-up after ST.MP -> drop_wrong
  tracker.update(make_snap({ bf = 960, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 961, p1_id = 604, p1_frame = 1, p1_end = 20, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 966, p1_id = 604, p1_frame = 5, p1_end = 20, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 18, combo = 1 }))
  tracker.update(make_snap({ bf = 974, p1_id = 603, p1_frame = 1, p1_end = 18, p1_st = C.ACT_ST.ATCK, p2_dmg = 15, combo = 1 }))
  assert_eq(sfx.get_last_event().event, "drop_wrong", "Wrong follow-up should play drop_wrong")

  -- Mute toggle suppresses non-forced sounds
  cfg.sfx_enabled = false
  sfx.clear_last_event()
  assert_eq(sfx.play("step_perfect", 1), false, "Muted SFX should not play")
  assert_eq(sfx.get_last_event(), nil, "Muted SFX should leave last_event nil")
  cfg.sfx_enabled = true
end)

-- ---------------------------------------------------------------------------
-- Test 12: C. Viper Registration, Unique Default IDs & Combo Integrity
-- ---------------------------------------------------------------------------
run_test("C. Viper registration, 17 combos, valid move refs & unique default IDs", function()
  local schema = require("sf6_toolkit.combo.schema")
  local ch = registry.get_character("c_viper")
  assert_true(ch ~= nil, "C. Viper must be registered")
  assert_eq(ch.fighter_id, C.FIGHTER_ID.C_VIPER, "C. Viper fighter ID should be 30")
  assert_eq(#ch.combos, 17, "C. Viper should have 17 curated SuperCombo routes")

  -- Verify every move's default action_id is unique (no accidental collisions)
  local seen_ids = {}
  for _, key in ipairs(ch.move_order) do
    local mv = ch.moves[key]
    for _, aid in ipairs(mv.action_ids or {}) do
      assert_true(seen_ids[aid] == nil, "Duplicate default ActionID " .. tostring(aid) .. " on " .. key .. " and " .. tostring(seen_ids[aid]))
      seen_ids[aid] = key
    end
  end

  -- Verify every step in every combo points to a defined move
  for _, cb in ipairs(ch.combos) do
    for idx, step in ipairs(cb.steps) do
      assert_true(ch.moves[step.move] ~= nil, "Missing move '" .. tostring(step.move) .. "' in combo " .. cb.id .. " step " .. tostring(idx))
    end
  end

  -- Verify Punish Counter resolution
  assert_eq(schema.resolve_counter_mode(ch.combos_by_id["viper_heavy_seismo_hjc_bnb"]), "normal", "Normal Seismo BnB should be normal")
  assert_eq(schema.resolve_counter_mode(ch.combos_by_id["viper_pc_5lp_5mk_grounded_hjc"]), "punish", "PC ST.LP combo must require punish")
  assert_eq(schema.resolve_counter_mode(ch.combos_by_id["viper_pc_corner_triple_hjc_sa3"]), "punish", "PC Corner Triple HJC must require punish")
end)

-- ---------------------------------------------------------------------------
-- Test 13: C. Viper Light Chain with Same-ActionID Restart (CR.LP ~ CR.LP)
-- ---------------------------------------------------------------------------
run_test("C. Viper Light #2 (CR.LK ~ CR.LP ~ CR.LP , ST.LK XX H.THUNDER > 6PP)", function()
  tracker.set_active_combo("c_viper", "viper_light_link_5lk_thunder")
  tracker.update(make_snap({ bf = 1000, p1_id = 0, p1_st = C.ACT_ST.STAND }))

  -- Step 1: CR.LK (614) starts & hits
  tracker.update(make_snap({ bf = 1001, p1_id = 614, p1_frame = 1, p1_end = 15, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 1006, p1_id = 614, p1_frame = 5, p1_end = 15, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 1 }))

  -- Step 2: Chain into CR.LP (610)
  tracker.update(make_snap({ bf = 1013, p1_id = 610, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 1 }))
  assert_eq(tracker.get_state().step_idx, 2, "Should advance to step 2 (CR.LP)")
  tracker.update(make_snap({ bf = 1017, p1_id = 610, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 2 }))

  -- Step 3: Chain into SECOND CR.LP (SAME ActionID 610, action_frame resets 4 -> 1!)
  tracker.update(make_snap({ bf = 1024, p1_id = 610, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 2 }))
  assert_eq(tracker.get_state().step_idx, 3, "Same-ActionID CR.LP ~ CR.LP restart must advance to step 3")
  tracker.update(make_snap({ bf = 1028, p1_id = 610, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 3 }))

  -- Step 4: Frame-1 buffered link into ST.LK (605) on recovery end (p2_dmg = 5, ST.LK startup = 5)
  tracker.update(make_snap({ bf = 1036, p1_id = 610, p1_frame = 12, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 6, combo = 3, pressed = C.KEY_FLAG.LK }))
  tracker.update(make_snap({ bf = 1037, p1_id = 605, p1_frame = 1, p1_end = 17, p1_st = C.ACT_ST.ATCK, p2_dmg = 5, combo = 3 }))
  assert_eq(tracker.get_state().step_idx, 4, "Buffered link into ST.LK must advance to step 4")
  assert_eq(tracker.get_state().last_result.grade, C.GRADE.PERFECT, "Frame-1 link into ST.LK should be PERFECT")

  -- Step 5 & 6: ST.LK hits -> H.THUNDER (903) hits -> H.TRACER 6PP (916) hits -> COMPLETE!
  tracker.update(make_snap({ bf = 1042, p1_id = 605, p1_frame = 5, p1_end = 17, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 15, combo = 4 }))
  tracker.update(make_snap({ bf = 1049, p1_id = 903, p1_frame = 1, p1_end = 40, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 12, combo = 4 }))
  assert_eq(tracker.get_state().step_idx, 5, "Cancel into H.THUNDER must advance to step 5")
  tracker.update(make_snap({ bf = 1056, p1_id = 903, p1_frame = 7, p1_end = 40, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 24, combo = 5 }))
  tracker.update(make_snap({ bf = 1068, p1_id = 916, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 20, combo = 5 }))
  assert_eq(tracker.get_state().step_idx, 6, "Cancel into 6PP Tracer must advance to step 6")
  tracker.update(make_snap({ bf = 1085, p1_id = 916, p1_frame = 17, p1_end = 45, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 6 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Light #2 combo should complete cleanly")
end)

-- ---------------------------------------------------------------------------
-- Test 14: C. Viper Heavy #1 Seismo HJC BnB (Auto-HJC, Mid-Jump ID Switch,
--          Aerial Landing Recovery ATCK_LAND, & Juggle Link with p2_dmg == 0!)
-- ---------------------------------------------------------------------------
run_test("C. Viper Heavy #1 (CR.HP XX L.SEISMO > HJC ~ j.H.BURN , H.THUNDER > 6PP)", function()
  tracker.set_active_combo("c_viper", "viper_heavy_seismo_hjc_bnb")
  tracker.update(make_snap({ bf = 1200, p1_id = 0, p1_st = C.ACT_ST.STAND, p1_drive = 60000 }))

  -- Step 1: CR.HP (609) starts & hits
  tracker.update(make_snap({ bf = 1201, p1_id = 609, p1_frame = 1, p1_end = 30, p1_st = C.ACT_ST.ATCK, p1_drive = 60000 }))
  tracker.update(make_snap({ bf = 1210, p1_id = 609, p1_frame = 9, p1_end = 30, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p1_drive = 60000, p2_dmg = 22, combo = 1 }))

  -- Step 2: Cancel into L.SEISMO (960)
  tracker.update(make_snap({ bf = 1221, p1_id = 960, p1_frame = 1, p1_end = 57, p1_st = C.ACT_ST.SPECIAL, p1_drive = 60000, p2_dmg = 18, combo = 1 }))
  assert_eq(tracker.get_state().step_idx, 2, "Should advance to step 2 (L.SEISMO)")
  -- L.SEISMO projectile hits P2 (note: p1 hit_stop == 0, combo_count increments to 2!)
  tracker.update(make_snap({ bf = 1245, p1_id = 960, p1_frame = 24, p1_end = 57, p1_hs = 0, p1_hs_org = 0, p1_st = C.ACT_ST.SPECIAL, p1_drive = 60000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))

  -- Step 3: Auto-detected HJC (ACT_ST.JUMP, uncalibrated ID 451, Drive drops 1 bar to 50000)
  tracker.update(make_snap({ bf = 1251, p1_id = 451, p1_frame = 1, p1_end = 49, p1_st = C.ACT_ST.JUMP, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  local st = tracker.get_state()
  assert_eq(st.step_idx, 3, "Auto-HJC via ACT_ST.JUMP must advance to step 3 (HJC)")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "Seismo > HJC on sweet spot (6f) should be PERFECT")

  -- Frame 1257 (6f later): SF6 transitions prejump ID 451 -> airborne jump ID 452 (still ACT_ST.JUMP!)
  tracker.update(make_snap({ bf = 1257, p1_id = 452, p1_frame = 1, p1_end = 40, p1_st = C.ACT_ST.JUMP, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.IN_STEP, "Prejump -> airborne ActionID switch must NOT drop combo")
  assert_eq(tracker.get_state().step_idx, 3, "Should remain on step 3 (HJC)")

  -- Step 4: j.H.BURN (929) starts on frame 1260 (elapsed = 9f from HJC start -> sweet_spot 9f -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 1260, p1_id = 929, p1_frame = 1, p1_end = 35, p1_st = C.ACT_ST.SPECIAL, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  st = tracker.get_state()
  assert_eq(st.step_idx, 4, "HJC ~ j.H.BURN must advance to step 4")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "j.H.BURN on frame 9 should be PERFECT")
  assert_eq(st.last_result.delta, 0, "j.H.BURN delta should be 0f")

  -- j.H.BURN hits juggled P2 on frame 1278 (combo = 3)
  tracker.update(make_snap({ bf = 1278, p1_id = 929, p1_frame = 18, p1_end = 35, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.SPECIAL, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))

  -- Frame 1290: Viper touches ground -> ACT_ST.ATCK_LAND (ID 499, 13f landing recovery)! Must NOT trigger wrong_move!
  tracker.update(make_snap({ bf = 1290, p1_id = 499, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK_LAND, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.IN_STEP, "Landing recovery (ATCK_LAND) after aerial must stay IN_STEP")
  assert_eq(tracker.get_state().step_idx, 4, "Should remain on step 4 during landing recovery")

  -- Frame 1301: Player buffers HP during landing recovery (-2f), frame 1303 links directly into H.THUNDER (903) while p2_dmg == 0 (juggled!)
  tracker.update(make_snap({ bf = 1301, p1_id = 499, p1_frame = 12, p1_end = 13, p1_st = C.ACT_ST.ATCK_LAND, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3, pressed = C.KEY_FLAG.HP }))
  tracker.update(make_snap({ bf = 1303, p1_id = 903, p1_frame = 1, p1_end = 40, p1_st = C.ACT_ST.SPECIAL, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  st = tracker.get_state()
  assert_eq(st.step_idx, 5, "Juggle link out of ATCK_LAND into H.THUNDER must advance to step 5")
  assert_eq(st.last_result.grade, C.GRADE.PERFECT, "Frame-1 buffered juggle link should be PERFECT")

  -- H.THUNDER hits juggled P2 -> H.TRACER 6PP (916) -> hits -> COMPLETE!
  tracker.update(make_snap({ bf = 1310, p1_id = 903, p1_frame = 7, p1_end = 40, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p1_drive = 50000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 4 }))
  tracker.update(make_snap({ bf = 1322, p1_id = 916, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p1_drive = 40000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 4 }))
  tracker.update(make_snap({ bf = 1339, p1_id = 916, p1_frame = 17, p1_end = 45, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p1_drive = 40000, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 5 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Heavy #1 Seismo HJC BnB should complete cleanly")
end)

-- ---------------------------------------------------------------------------
-- Test 15: Strict Low Air MK Burn Kick Early-Grounded Prejump Drop Diagnostic
-- ---------------------------------------------------------------------------
run_test("HJC ~ j.M.BURN pressed too early (prejump -> grounded 236MK) gives DROP_EARLY", function()
  tracker.set_active_combo("c_viper", "viper_heavy_seismo_low_mk_sa3")
  tracker.update(make_snap({ bf = 1400, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 1401, p1_id = 609, p1_frame = 1, p1_end = 30, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 1410, p1_id = 609, p1_frame = 9, p1_end = 30, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  tracker.update(make_snap({ bf = 1421, p1_id = 960, p1_frame = 1, p1_end = 57, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 18, combo = 1 }))
  tracker.update(make_snap({ bf = 1445, p1_id = 960, p1_frame = 24, p1_end = 57, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  -- Enter HJC at frame 1451
  tracker.update(make_snap({ bf = 1451, p1_id = 451, p1_frame = 1, p1_end = 49, p1_st = C.ACT_ST.JUMP, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  -- Player inputs 236MK at frame 1455 (4f into HJC prejump, 3f before airborne f7!) -> Grounded M.BURN (911)!
  tracker.update(make_snap({ bf = 1455, p1_id = 911, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))

  local st = tracker.get_state()
  assert_eq(st.phase, tracker.PHASE.DROPPED, "Should mark combo DROPPED")
  assert_eq(st.failed_step, 4, "Drop should be attributed to step 4 (j.M.BURN)")
  assert_eq(st.last_result.grade, C.GRADE.DROP_EARLY, "Grounded 236MK during HJC prejump must grade DROP_EARLY")
  assert_true(st.last_result.delta < 0, "Early grounded drop delta must be negative")
  assert_true(st.last_result.headline:find("GROUNDED", 1, true) ~= nil, "Headline should mention GROUNDED!")
end)

-- ---------------------------------------------------------------------------
-- Test 16: Grounded Prejump HJC Cancel (5MK > HJC ~ 214LP) & Lookahead Skip
-- ---------------------------------------------------------------------------
run_test("Grounded Prejump HJC (ST.MK > HJC ~ L.THUNDER) works normally AND via 0-tick lookahead", function()
  -- Subtest A: Normal 3-frame HJC prejump cancel
  tracker.set_active_combo("c_viper", "viper_pc_5lp_5mk_grounded_hjc")
  tracker.update(make_snap({ bf = 1500, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 1501, p1_id = 600, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 1505, p1_id = 600, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 17, combo = 1 }))
  -- Link ST.MK (606, 8f startup) at recovery end
  tracker.update(make_snap({ bf = 1514, p1_id = 606, p1_frame = 1, p1_end = 24, p1_st = C.ACT_ST.ATCK, p2_dmg = 8, combo = 1 }))
  tracker.update(make_snap({ bf = 1522, p1_id = 606, p1_frame = 8, p1_end = 24, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 21, combo = 2 }))
  -- HJC at frame 1530 (elapsed 8 -> sweet_spot 8 -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 1530, p1_id = 451, p1_frame = 1, p1_end = 49, p1_st = C.ACT_ST.JUMP, p2_dmg = 18, combo = 2 }))
  assert_eq(tracker.get_state().step_idx, 3, "ST.MK > HJC must advance to step 3")
  -- Grounded L.THUNDER (900) at frame 1533 (3f into prejump -> sweet_spot 3 -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 1533, p1_id = 900, p1_frame = 1, p1_end = 43, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 15, combo = 2 }))
  assert_eq(tracker.get_state().step_idx, 4, "HJC ~ L.THUNDER prejump cancel must advance to step 4")
  assert_eq(tracker.get_state().last_result.grade, C.GRADE.PERFECT, "Frame-3 grounded prejump HJC should be PERFECT")
  tracker.update(make_snap({ bf = 1550, p1_id = 900, p1_frame = 17, p1_end = 43, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 25, combo = 3 }))
  tracker.update(make_snap({ bf = 1562, p1_id = 904, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 20, combo = 3 }))
  tracker.update(make_snap({ bf = 1577, p1_id = 904, p1_frame = 15, p1_end = 45, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 4 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Grounded prejump HJC combo should complete cleanly")

  -- Subtest B: Ultra-fast 0-tick HJC lookahead (engine skipped intermediate ACT_ST.JUMP tick)
  tracker.set_active_combo("c_viper", "viper_pc_5lp_5mk_grounded_hjc")
  tracker.update(make_snap({ bf = 1600, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 1601, p1_id = 600, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 1605, p1_id = 600, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 17, combo = 1 }))
  tracker.update(make_snap({ bf = 1614, p1_id = 606, p1_frame = 1, p1_end = 24, p1_st = C.ACT_ST.ATCK, p2_dmg = 8, combo = 1 }))
  tracker.update(make_snap({ bf = 1622, p1_id = 606, p1_frame = 8, p1_end = 24, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.ATCK, p2_dmg = 21, combo = 2 }))
  -- Directly transitions ST.MK -> L.THUNDER (900) without visible ACT_ST.JUMP snapshot
  tracker.update(make_snap({ bf = 1630, p1_id = 900, p1_frame = 1, p1_end = 43, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 18, combo = 2 }))
  assert_eq(tracker.get_state().step_idx, 4, "HJC lookahead skip must auto-credit HJC and advance to step 4 (L.THUNDER)")
end)

-- ---------------------------------------------------------------------------
-- Test 17: Air Normal -> Air Special (j.MP XX j.M.BURN) & Multi-Hit OD.BURN XX SA2
-- ---------------------------------------------------------------------------
run_test("Air Cancel (HJC ~ j.MP XX j.M.BURN) & Multi-Hit 236KK XX SA2 timing", function()
  -- Part A: Safe Jump HJC ~ j.MP XX j.M.BURN
  tracker.set_active_combo("c_viper", "viper_heavy_seismo_hjc_safejump")
  tracker.update(make_snap({ bf = 1700, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 1701, p1_id = 609, p1_frame = 1, p1_end = 30, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 1710, p1_id = 609, p1_frame = 9, p1_end = 30, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  tracker.update(make_snap({ bf = 1721, p1_id = 960, p1_frame = 1, p1_end = 57, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 18, combo = 1 }))
  tracker.update(make_snap({ bf = 1745, p1_id = 960, p1_frame = 24, p1_end = 57, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  tracker.update(make_snap({ bf = 1751, p1_id = 451, p1_frame = 1, p1_end = 49, p1_st = C.ACT_ST.JUMP, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  -- j.MP (650) at frame 1762 (elapsed 11 -> sweet_spot 11 -> 0f PERFECT!)
  tracker.update(make_snap({ bf = 1762, p1_id = 650, p1_frame = 1, p1_end = 22, p1_st = C.ACT_ST.JUMP_NORM, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 2 }))
  assert_eq(tracker.get_state().step_idx, 4, "HJC ~ j.MP must advance to step 4")
  tracker.update(make_snap({ bf = 1770, p1_id = 650, p1_frame = 8, p1_end = 22, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.JUMP_NORM, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  -- Air cancel j.MP -> j.M.BURN (921) -> hits -> COMPLETE!
  tracker.update(make_snap({ bf = 1779, p1_id = 921, p1_frame = 1, p1_end = 35, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  assert_eq(tracker.get_state().step_idx, 5, "j.MP XX j.M.BURN must advance to step 5")
  tracker.update(make_snap({ bf = 1799, p1_id = 921, p1_frame = 20, p1_end = 35, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 4 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Safe Jump HJC route should complete cleanly")

  -- Part B: Multi-hit OD.BURN (2 hits: hit 1 at f1820, hit 2 at f1844) XX SA2 after hit 2!
  tracker.set_active_combo("c_viper", "viper_light_od_burn_sa2")
  tracker.update(make_snap({ bf = 1800, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 1801, p1_id = 614, p1_frame = 1, p1_end = 15, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 1806, p1_id = 614, p1_frame = 5, p1_end = 15, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 1 }))
  tracker.update(make_snap({ bf = 1813, p1_id = 610, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 1 }))
  tracker.update(make_snap({ bf = 1817, p1_id = 610, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 2 }))
  -- OD.BURN (930) starts at 1824, hit 1 at 1832 (combo=3), hit 2 at 1856 (combo=4, hs=10)
  tracker.update(make_snap({ bf = 1824, p1_id = 930, p1_frame = 1, p1_end = 56, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 12, combo = 2 }))
  tracker.update(make_snap({ bf = 1832, p1_id = 930, p1_frame = 8, p1_end = 56, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 3 }))
  tracker.update(make_snap({ bf = 1856, p1_id = 930, p1_frame = 32, p1_end = 56, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 24, combo = 4 }))
  -- Cancel into SA2 (1214) at 1865 (elapsed = 9f from HIT 2 -> PERFECT!)
  tracker.update(make_snap({ bf = 1865, p1_id = 1214, p1_frame = 1, p1_end = 55, p1_st = C.ACT_ST.SUPER, p2_dmg = 20, combo = 4 }))
  assert_eq(tracker.get_state().step_idx, 4, "OD.BURN XX SA2 must advance to step 4")
  assert_eq(tracker.get_state().last_result.grade, C.GRADE.PERFECT, "SA2 cancelled after 2nd hit of OD.BURN should be PERFECT (not +24f late!)")
  tracker.update(make_snap({ bf = 1872, p1_id = 1214, p1_frame = 7, p1_end = 55, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SUPER, p2_dmg = 35, combo = 5 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Light #3 OD.BURN XX SA2 should complete cleanly")
end)

-- ---------------------------------------------------------------------------
-- Test 18: Smart Learn for Aerial Moves (Ignores Jump) & HJC (Appends 2~8/2~9)
-- ---------------------------------------------------------------------------
run_test("Smart Learn ignores Jump state for aerials and appends multiple HJC IDs", function()
  local ch = registry.get_character("c_viper")
  tracker.set_active_combo("c_viper", "viper_heavy_seismo_hjc_bnb")

  -- 1. Learn j.H.BURN: jumping (ACT_ST.JUMP) AND HJC prejump (#1037) + airborne (#1023) must NOT be captured!
  tracker.start_learn_move("j.H.BURN")
  tracker.update(make_snap({ bf = 1900, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 1901, p1_id = 450, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.JUMP }))
  assert_eq(tracker.get_state().learn_move_key, "j.H.BURN", "Must NOT capture ACT_ST.JUMP when learning an aerial move")
  tracker.update(make_snap({ bf = 1902, p1_id = 1037, p1_frame = 0, p1_end = 7, p1_st = C.ACT_ST.SPECIAL }))
  assert_eq(tracker.get_state().learn_move_key, "j.H.BURN", "Must NOT capture HJC prejump (#1037) when learning an aerial move")
  tracker.update(make_snap({ bf = 1908, p1_id = 1023, p1_frame = 0, p1_end = 39, p1_st = C.ACT_ST.SPECIAL }))
  assert_eq(tracker.get_state().learn_move_key, "j.H.BURN", "Must NOT capture HJC airborne (#1023) when learning an aerial move")
  tracker.update(make_snap({ bf = 1909, p1_id = 988, p1_frame = 1, p1_end = 35, p1_st = C.ACT_ST.SPECIAL }))
  assert_eq(ch.moves["j.H.BURN"].action_ids[1], 988, "j.H.BURN should capture aerial special ID 988")
  assert_eq(tracker.get_state().learn_move_key, nil, "Should exit learn mode after capture")

  -- 2. Learn HJC twice (Forward 2~9 = 455, then Neutral 2~8 = 456) -> BOTH stored!
  registry.set_move_action_id("c_viper", "HJC", 455, false)
  tracker.start_learn_move("HJC")
  tracker.update(make_snap({ bf = 1950, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 1951, p1_id = 609, p1_frame = 1, p1_end = 30, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 1960, p1_id = 456, p1_frame = 1, p1_end = 49, p1_st = C.ACT_ST.JUMP }))
  assert_eq(#ch.moves["HJC"].action_ids, 2, "Second HJC Learn should append Neutral HJC ID")
  assert_eq(ch.moves["HJC"].action_ids[2], 456, "Second HJC ID should be 456")

  registry.reset_character_calibrations("c_viper")
end)

-- ---------------------------------------------------------------------------
-- Test 19: In-Game P1 Character Switch via TrainingManager.MenuFunc.ChangeFighter
-- ---------------------------------------------------------------------------
run_test("game_bridge.switch_p1_fighter invokes MenuFunc.ChangeFighter preserving P1 control settings", function()
  local game_bridge = require("sf6_toolkit.core.game_bridge")
  local orig_sdk = _G.sdk

  local p1_data = {
    FighterID = 10, CosutumeID = 2, ColorID = 9,
    InputType = 0, KeyConfigPreset = 2, NegativeEdge = false, LowStickSensitivity = false,
  }
  local t_data = { SaveCount = 5, SelectMenu = { PlayerDatas = { [0] = p1_data } } }
  local cf_args = nil
  local tm_calls = {}
  local is_refreshing = false
  local is_req_refresh = false

  local mfunc = {
    call = function(self, name, ...)
      if name == "ChangeFighter" then
        cf_args = { ... }
        p1_data.FighterID = cf_args[2]
        is_req_refresh = true
      end
      return true
    end,
  }

  local tm = {
    _tData = t_data,
    call = function(self, name, ...)
      tm_calls[#tm_calls + 1] = { name = name, args = { ... } }
      if name == "get_IsRefreshNow" then return is_refreshing end
      if name == "get_IsReqRefresh" then return is_req_refresh end
      if name == "get_MenuFunc" then return mfunc end
      return true
    end,
  }

  _G.sdk = {
    get_managed_singleton = function(name)
      if name == "app.training.TrainingManager" then return tm end
      return nil
    end,
  }

  -- 1. Switch from Ken (10) -> C. Viper (30) via MenuFunc.ChangeFighter
  local ok, msg = game_bridge.switch_p1_fighter(C.FIGHTER_ID.C_VIPER)
  assert_eq(ok, true, "Switch to C. Viper should succeed: " .. tostring(msg))
  assert_true(cf_args ~= nil, "Must call MenuFunc:ChangeFighter(...)")
  assert_eq(cf_args[1], 0, "Arg 1 playerIdx should be 0 (P1)")
  assert_eq(cf_args[2], 30, "Arg 2 fighterId should be 30 (C. Viper)")
  assert_eq(cf_args[3], 0, "Arg 3 should be 0")
  assert_eq(cf_args[4], 0, "Arg 4 should be 0")
  assert_eq(cf_args[5], 0, "Arg 5 InputType should preserve Classic (0)")
  assert_eq(cf_args[6], 2, "Arg 6 KeyConfigPreset should preserve 2")
  assert_eq(cf_args[7], false, "Arg 7 NegativeEdge should preserve false")
  assert_eq(cf_args[8], false, "Arg 8 LowStickSensitivity should preserve false")

  -- 2. Switching to already-active C. Viper (30) should short-circuit without calling ChangeFighter
  cf_args = nil
  local ok_same = game_bridge.switch_p1_fighter(C.FIGHTER_ID.C_VIPER)
  assert_eq(ok_same, true, "Already-active fighter should return true")
  assert_eq(cf_args, nil, "Already-active fighter must not trigger another ChangeFighter")

  -- 3. Switching while already mid-refresh should safely refuse
  is_refreshing = true
  local ok_busy = game_bridge.switch_p1_fighter(C.FIGHTER_ID.KEN)
  assert_eq(ok_busy, false, "Must not trigger a second refresh while already refreshing")

  _G.sdk = orig_sdk
end)

-- ---------------------------------------------------------------------------
-- Test 20: SF6 Rapid-Cancel / Chain Light Variant Auto-Bind & +Add Learn Mode
-- ---------------------------------------------------------------------------
run_test("Chained light ActionID variants (CR.LK ~ chained CR.LP ~ chained ST.LP) auto-learn & +Add works", function()
  local ch = registry.get_character("c_viper")
  tracker.set_active_combo("c_viper", "viper_light_chain_hp_thunder")
  tracker.update(make_snap({ bf = 2000, p1_id = 0, p1_st = C.ACT_ST.STAND }))

  -- Step 1: CR.LK (614) starts & hits
  tracker.update(make_snap({ bf = 2001, p1_id = 614, p1_frame = 1, p1_end = 15, p1_st = C.ACT_ST.ATCK, input = C.KEY_FLAG.LEVER_DOWN | C.KEY_FLAG.LK }))
  tracker.update(make_snap({ bf = 2006, p1_id = 614, p1_frame = 5, p1_end = 15, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 1, input = C.KEY_FLAG.LEVER_DOWN }))

  -- Step 2: Player holds DOWN + presses LP -> SF6 executes rapid-cancel CR.LP variant ID #643 (unmapped!)
  tracker.update(make_snap({ bf = 2012, p1_id = 614, p1_frame = 5, p1_end = 15, p1_hs = 2, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 1, input = C.KEY_FLAG.LEVER_DOWN | C.KEY_FLAG.LP, pressed = C.KEY_FLAG.LP }))
  tracker.update(make_snap({ bf = 2013, p1_id = 643, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 1, input = C.KEY_FLAG.LEVER_DOWN | C.KEY_FLAG.LP }))
  assert_eq(tracker.get_state().step_idx, 2, "Chained CR.LP variant (#643) must auto-match & advance to step 2")
  assert_true(registry.matches_move_id(ch.moves["CR.LP"], 643), "CR.LP should auto-append variant ID 643")
  tracker.update(make_snap({ bf = 2017, p1_id = 643, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 2 }))

  -- Step 3: Player releases DOWN + presses LP -> SF6 executes rapid-cancel ST.LP variant ID #640 (unmapped!)
  tracker.update(make_snap({ bf = 2023, p1_id = 643, p1_frame = 4, p1_end = 13, p1_hs = 2, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 2, input = C.KEY_FLAG.LP, pressed = C.KEY_FLAG.LP }))
  tracker.update(make_snap({ bf = 2024, p1_id = 640, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 2, input = C.KEY_FLAG.LP }))
  assert_eq(tracker.get_state().step_idx, 3, "Chained ST.LP variant (#640) must auto-match & advance to step 3")
  assert_true(registry.matches_move_id(ch.moves["ST.LP"], 640), "ST.LP should auto-append variant ID 640")

  -- Step 4 & 5: ST.LP hits -> H.THUNDER (903) hits -> H.TRACER (916) hits -> COMPLETE!
  tracker.update(make_snap({ bf = 2028, p1_id = 640, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 3 }))
  tracker.update(make_snap({ bf = 2035, p1_id = 903, p1_frame = 1, p1_end = 40, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 12, combo = 3 }))
  tracker.update(make_snap({ bf = 2042, p1_id = 903, p1_frame = 7, p1_end = 40, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 24, combo = 4 }))
  tracker.update(make_snap({ bf = 2054, p1_id = 916, p1_frame = 1, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 20, combo = 4 }))
  tracker.update(make_snap({ bf = 2071, p1_id = 916, p1_frame = 17, p1_end = 45, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 5 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Full chained light combo with variant IDs should complete!")

  -- Also test manual +Add Learn Mode skips starter CR.LK (#614) and appends alternate ID #612
  registry.reset_character_calibrations("c_viper")
  tracker.start_learn_move("CR.LP", true)
  tracker.update(make_snap({ bf = 2100, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 2101, p1_id = 614, p1_frame = 1, p1_end = 15, p1_st = C.ACT_ST.ATCK }))
  assert_eq(tracker.get_state().learn_move_key, "CR.LP", "+Add must skip already-calibrated starter CR.LK (#614)")
  tracker.update(make_snap({ bf = 2108, p1_id = 612, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK }))
  assert_eq(tracker.get_state().learn_move_key, nil, "+Add should exit after appending #612")
  assert_true(registry.matches_move_id(ch.moves["CR.LP"], 610) and registry.matches_move_id(ch.moves["CR.LP"], 612), "CR.LP should keep both 610 and 612")

  registry.reset_character_calibrations("c_viper")
end)

-- ---------------------------------------------------------------------------
-- Test 21: Same-ActionID Light Chain Hit Fallback (CR.LP #642 ~ CR.LP #642)
-- Even if action_frame never visibly resets (e.g. stays 0), combo_count
-- incrementing on the 2nd hit advances step 2 -> step 3 and arms step 4!
-- ---------------------------------------------------------------------------
run_test("Light #2 same-ActionID CR.LP #642 ~ CR.LP #642 advances even if action_frame stays 0", function()
  tracker.set_active_combo("c_viper", "viper_light_link_5lk_thunder")
  tracker.update(make_snap({ bf = 2200, p1_id = 0, p1_st = C.ACT_ST.STAND }))

  -- Step 1: CR.LK (#614) starts & hits (combo = 1)
  tracker.update(make_snap({ bf = 2201, p1_id = 614, p1_frame = 0, p1_end = 15, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2206, p1_id = 614, p1_frame = 0, p1_end = 15, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 1 }))

  -- Step 2: 1st CR.LP (#642) starts & hits (combo = 2)
  tracker.update(make_snap({ bf = 2213, p1_id = 642, p1_frame = 0, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 1 }))
  assert_eq(tracker.get_state().step_idx, 2, "1st CR.LP (#642) should advance to step 2")
  tracker.update(make_snap({ bf = 2217, p1_id = 642, p1_frame = 0, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 2 }))

  -- Step 3: 2nd CR.LP (SAME ID #642, action_frame stays 0!) hits -> combo increments 2 -> 3!
  tracker.update(make_snap({ bf = 2228, p1_id = 642, p1_frame = 0, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 3 }))
  assert_eq(tracker.get_state().step_idx, 3, "2nd CR.LP (#642) hit must advance to step 3 via same-ID chain fallback")

  -- Step 4, 5, 6: Link ST.LK (#605) -> H.THUNDER (#903) -> H.TRACER (#916) -> COMPLETE!
  tracker.update(make_snap({ bf = 2236, p1_id = 605, p1_frame = 0, p1_end = 17, p1_st = C.ACT_ST.ATCK, p2_dmg = 5, combo = 3 }))
  assert_eq(tracker.get_state().step_idx, 4, "ST.LK link must advance to step 4")
  tracker.update(make_snap({ bf = 2241, p1_id = 605, p1_frame = 0, p1_end = 17, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 15, combo = 4 }))
  tracker.update(make_snap({ bf = 2248, p1_id = 903, p1_frame = 0, p1_end = 40, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 12, combo = 4 }))
  tracker.update(make_snap({ bf = 2255, p1_id = 903, p1_frame = 0, p1_end = 40, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 24, combo = 5 }))
  tracker.update(make_snap({ bf = 2267, p1_id = 916, p1_frame = 0, p1_end = 45, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 20, combo = 5 }))
  tracker.update(make_snap({ bf = 2284, p1_id = 916, p1_frame = 0, p1_end = 45, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 6 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Full Light #2 combo must complete cleanly!")
end)

-- ---------------------------------------------------------------------------
-- Test 22: Light #3 OD.BURN Multi-Phase + Landing Cancel + SA2 Variant ID
-- ---------------------------------------------------------------------------
run_test("Light #3 handles OD.BURN 2nd-phase ID + ATCK_LAND + SA2 variant ID (rejects SA1)", function()
  local ch = registry.get_character("c_viper")
  tracker.set_active_combo("c_viper", "viper_light_od_burn_sa2")
  tracker.update(make_snap({ bf = 2300, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 2301, p1_id = 614, p1_frame = 1, p1_end = 15, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2306, p1_id = 614, p1_frame = 5, p1_end = 15, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 1 }))
  tracker.update(make_snap({ bf = 2313, p1_id = 642, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 1 }))
  tracker.update(make_snap({ bf = 2317, p1_id = 642, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 2 }))

  -- OD.BURN starts (#930) -> hit 1 (combo=3) -> transitions to 2nd phase ID #931 -> hit 2 (combo=4) -> lands (ATCK_LAND #498)!
  tracker.update(make_snap({ bf = 2324, p1_id = 930, p1_frame = 1, p1_end = 56, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 12, combo = 2 }))
  tracker.update(make_snap({ bf = 2332, p1_id = 930, p1_frame = 8, p1_end = 56, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 3 }))
  tracker.update(make_snap({ bf = 2345, p1_id = 931, p1_frame = 1, p1_end = 25, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 22, combo = 3 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.IN_STEP, "OD.BURN 2nd phase (#931) must stay IN_STEP")
  tracker.update(make_snap({ bf = 2356, p1_id = 931, p1_frame = 12, p1_end = 25, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 24, combo = 4 }))
  tracker.update(make_snap({ bf = 2362, p1_id = 498, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK_LAND, p2_dmg = 20, combo = 4 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.IN_STEP, "ATCK_LAND before SUPER_CANCEL must stay IN_STEP")

  -- Cancel into SA2 with variant SUPER ID #1215 (different from raw #1214!) -> auto-learns & completes!
  tracker.update(make_snap({ bf = 2366, p1_id = 1215, p1_frame = 1, p1_end = 55, p1_st = C.ACT_ST.SUPER, p2_dmg = 16, combo = 4 }))
  assert_eq(tracker.get_state().step_idx, 4, "SA2 variant ID (#1215) must advance to step 4")
  assert_true(registry.matches_move_id(ch.moves["SA2"], 1215), "SA2 should auto-append variant ID 1215")
  tracker.update(make_snap({ bf = 2373, p1_id = 1215, p1_frame = 7, p1_end = 55, p1_hs = 13, p1_hs_org = 13, p1_st = C.ACT_ST.SUPER, p2_dmg = 35, combo = 5 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Light #3 should complete cleanly!")

  -- Verify doing SA1 (#1200) instead of SA2 is STILL rejected as WRONG FOLLOW-UP!
  tracker.set_active_combo("c_viper", "viper_light_od_burn_sa2")
  tracker.update(make_snap({ bf = 2400, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 2401, p1_id = 614, p1_frame = 1, p1_end = 15, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2406, p1_id = 614, p1_frame = 5, p1_end = 15, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 1 }))
  tracker.update(make_snap({ bf = 2413, p1_id = 642, p1_frame = 1, p1_end = 13, p1_st = C.ACT_ST.ATCK, p2_dmg = 12, combo = 1 }))
  tracker.update(make_snap({ bf = 2417, p1_id = 642, p1_frame = 4, p1_end = 13, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.ATCK, p2_dmg = 14, combo = 2 }))
  tracker.update(make_snap({ bf = 2424, p1_id = 930, p1_frame = 1, p1_end = 56, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 12, combo = 2 }))
  tracker.update(make_snap({ bf = 2432, p1_id = 930, p1_frame = 8, p1_end = 56, p1_hs = 8, p1_hs_org = 8, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 30, combo = 3 }))
  tracker.update(make_snap({ bf = 2440, p1_id = 1200, p1_frame = 1, p1_end = 50, p1_st = C.ACT_ST.SUPER, p2_dmg = 22, combo = 3 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.DROPPED, "Doing SA1 instead of SA2 must still drop as WRONG FOLLOW-UP")
  assert_eq(tracker.get_state().last_result.grade, C.GRADE.DROP_OTHER, "Wrong super should grade DROP_OTHER")

  registry.reset_character_calibrations("c_viper")
end)

-- ---------------------------------------------------------------------------
-- Test 23: Multi-Button Special Variant Auto-Learning (OD.SEISMO LP+MP #971 vs MP+HP #973)
-- Mirrors live SF6 trace: calibrated only #971, combo uses MP+HP (#973)!
-- ---------------------------------------------------------------------------
run_test("Multi-button OD special auto-learns button-pair ActionID variants (OD.SEISMO #971 -> #973)", function()
  local ch = registry.get_character("c_viper")
  -- Simulate user having only calibrated LP+MP (#971) in moves_c_viper.json
  registry.set_move_action_id("c_viper", "OD.SEISMO", 971, false)
  assert_eq(#ch.moves["OD.SEISMO"].action_ids, 1, "OD.SEISMO starts with only #971")

  tracker.set_active_combo("c_viper", "viper_med_od_seismo_hjc_sa1")
  tracker.update(make_snap({ bf = 2500, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  -- Step 1: ST.MP (#603) starts & hits
  tracker.update(make_snap({ bf = 2501, p1_id = 603, p1_frame = 0, p1_end = 65, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2508, p1_id = 603, p1_frame = 7, p1_end = 65, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  -- Step 2: Link CR.MP (#611) -> hits
  tracker.update(make_snap({ bf = 2535, p1_id = 611, p1_frame = 0, p1_end = 44, p1_st = C.ACT_ST.ATCK, p2_dmg = 6, combo = 1 }))
  assert_eq(tracker.get_state().step_idx, 2, "Should advance to step 2 (CR.MP)")
  tracker.update(make_snap({ bf = 2540, p1_id = 611, p1_frame = 5, p1_end = 44, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 25, combo = 2 }))
  -- Step 3: Cancel into OD.SEISMO using MP+HP -> SF6 emits ActionID #973 (not #971!)
  tracker.update(make_snap({ bf = 2553, p1_id = 973, p1_frame = 0, p1_end = 81, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 23, combo = 2, input = 0x60, pressed = 0x60 }))
  assert_eq(tracker.get_state().step_idx, 3, "OD.SEISMO MP+HP (#973) must auto-match & advance to step 3")
  assert_true(registry.matches_move_id(ch.moves["OD.SEISMO"], 973), "OD.SEISMO should auto-append #973")

  -- Verify an unrelated special far away (#903 H.THUNDER) is STILL rejected as WRONG FOLLOW-UP
  tracker.set_active_combo("c_viper", "viper_med_od_seismo_hjc_sa1")
  tracker.update(make_snap({ bf = 2600, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 2601, p1_id = 603, p1_frame = 0, p1_end = 65, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2608, p1_id = 603, p1_frame = 7, p1_end = 65, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  tracker.update(make_snap({ bf = 2635, p1_id = 611, p1_frame = 0, p1_end = 44, p1_st = C.ACT_ST.ATCK, p2_dmg = 6, combo = 1 }))
  tracker.update(make_snap({ bf = 2640, p1_id = 611, p1_frame = 5, p1_end = 44, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 25, combo = 2 }))
  tracker.update(make_snap({ bf = 2653, p1_id = 903, p1_frame = 0, p1_end = 40, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 23, combo = 2 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.DROPPED, "Wrong special H.THUNDER (#903) must still drop")

  registry.reset_character_calibrations("c_viper")
end)

-- ---------------------------------------------------------------------------
-- Test 24: Exact Live SF6 Medium #6 Trace (ST.MP , CR.MP XX OD.SEISMO #973 >
--          HJC Prejump #1037 [ACT_ST.SPECIAL 0/7] -> Liftoff -> j.H.BURN #929 -> SA1 #1200)
-- ---------------------------------------------------------------------------
run_test("Live SF6 HJC Prejump (#1037 SPECIAL 0/7) + Neutral HJC auto-learn completes Medium #6", function()
  local ch = registry.get_character("c_viper")
  tracker.set_active_combo("c_viper", "viper_med_od_seismo_hjc_sa1")
  tracker.update(make_snap({ bf = 2700, p1_id = 0, p1_st = C.ACT_ST.STAND }))

  -- Step 1: ST.MP (#603) -> hits
  tracker.update(make_snap({ bf = 2701, p1_id = 603, p1_frame = 0, p1_end = 65, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2708, p1_id = 603, p1_frame = 7, p1_end = 65, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  -- Step 2: CR.MP (#611) -> hits
  tracker.update(make_snap({ bf = 2735, p1_id = 611, p1_frame = 0, p1_end = 44, p1_st = C.ACT_ST.ATCK, p2_dmg = 6, combo = 1 }))
  tracker.update(make_snap({ bf = 2740, p1_id = 611, p1_frame = 5, p1_end = 44, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 25, combo = 2 }))
  -- Step 3: OD.SEISMO (#973) -> projectile hits (hs=0, p2_dmg=0, p2_st=DAMAGE, combo=3)
  tracker.update(make_snap({ bf = 2754, p1_id = 973, p1_frame = 0, p1_end = 81, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 22, combo = 2 }))
  tracker.update(make_snap({ bf = 2772, p1_id = 973, p1_frame = 18, p1_end = 81, p1_hs = 0, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  -- Step 4: HJC Prejump (#1037, ACT_ST.SPECIAL, 0/7!) at bf=2778 (elapsed=6 -> PERFECT!)
  tracker.update(make_snap({ bf = 2778, p1_id = 1037, p1_frame = 0, p1_end = 7, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  assert_eq(tracker.get_state().step_idx, 4, "HJC Prejump (#1037 SPECIAL 0/7) must advance to step 4")
  assert_eq(tracker.get_state().last_result.grade, C.GRADE.PERFECT, "OD.SEISMO > HJC at 6f should be PERFECT")
  -- Exact live SF6 liftoff: prejump reaches fr=5 of 7, then frame 6 enters airborne High Jump (#1023, SPECIAL 0/39)!
  tracker.update(make_snap({ bf = 2783, p1_id = 1037, p1_frame = 5, p1_end = 7, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  tracker.update(make_snap({ bf = 2784, p1_id = 1023, p1_frame = 0, p1_end = 39, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.IN_STEP, "HJC prejump (#1037) -> airborne (#1023) liftoff must stay IN_STEP!")
  -- Step 5: j.H.BURN (#961 HJ variant!) at bf=2787 (elapsed=9 -> PERFECT!) -> hits -> SPECIAL landing recovery (#935, end=78, act=13)!
  tracker.update(make_snap({ bf = 2787, p1_id = 961, p1_frame = 0, p1_end = 37, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3, input = C.KEY_FLAG.HK, pressed = C.KEY_FLAG.HK }))
  assert_eq(tracker.get_state().step_idx, 5, "HJC ~ j.H.BURN (#961 HJ variant) must advance to step 5")
  tracker.update(make_snap({ bf = 2805, p1_id = 961, p1_frame = 17, p1_end = 37, p1_hs = 10, p1_hs_org = 10, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 4 }))
  tracker.update(make_snap({ bf = 2824, p1_id = 935, p1_frame = 0, p1_end = 78, p1_act = 13, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 4 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.IN_STEP, "j.H.BURN SPECIAL landing recovery (#935, end=78, act=13) must stay IN_STEP!")
  -- Step 6: SA1 (#1200) on landing -> hits -> COMPLETE!
  tracker.update(make_snap({ bf = 2829, p1_id = 1200, p1_frame = 0, p1_end = 50, p1_st = C.ACT_ST.SUPER, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 4 }))
  assert_eq(tracker.get_state().step_idx, 6, "Landing juggle link into SA1 (#1200) must advance to step 6")
  tracker.update(make_snap({ bf = 2837, p1_id = 1200, p1_frame = 8, p1_end = 50, p1_hs = 12, p1_hs_org = 12, p1_st = C.ACT_ST.SUPER, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 5 }))
  assert_eq(tracker.get_state().phase, tracker.PHASE.COMPLETED, "Full Medium #6 HJC combo must complete cleanly!")

  -- Also verify Neutral HJC (unmapped 7f prejump #1036) auto-learns and appends to HJC!
  tracker.set_active_combo("c_viper", "viper_med_od_seismo_hjc_sa1")
  tracker.update(make_snap({ bf = 2900, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 2901, p1_id = 603, p1_frame = 0, p1_end = 65, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2908, p1_id = 603, p1_frame = 7, p1_end = 65, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  tracker.update(make_snap({ bf = 2935, p1_id = 611, p1_frame = 0, p1_end = 44, p1_st = C.ACT_ST.ATCK, p2_dmg = 6, combo = 1 }))
  tracker.update(make_snap({ bf = 2940, p1_id = 611, p1_frame = 5, p1_end = 44, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 25, combo = 2 }))
  tracker.update(make_snap({ bf = 2954, p1_id = 973, p1_frame = 0, p1_end = 81, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 22, combo = 2 }))
  tracker.update(make_snap({ bf = 2972, p1_id = 973, p1_frame = 18, p1_end = 81, p1_hs = 0, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  tracker.update(make_snap({ bf = 2978, p1_id = 1036, p1_frame = 0, p1_end = 7, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 0, p2_st = C.ACT_ST.DAMAGE, combo = 3 }))
  assert_eq(tracker.get_state().step_idx, 4, "Unmapped 7f Neutral HJC prejump (#1036) must auto-match")
  assert_true(registry.matches_move_id(ch.moves["HJC"], 1036), "HJC should auto-append Neutral HJC #1036")

  registry.reset_character_calibrations("c_viper")
end)

-- ---------------------------------------------------------------------------
-- Test 24: Human-Readable Move Name in Follow-Up Report (ActionID kept in logs)
-- ---------------------------------------------------------------------------
run_test("Wrong follow-up report displays pressed move name instead of Action #ID", function()
  local ch = registry.get_character("c_viper")
  -- 1. Catalogued move (H.THUNDER #903) -> shows full move name, never "Action #903"
  tracker.set_active_combo("c_viper", "viper_med_od_seismo_hjc_sa1")
  tracker.update(make_snap({ bf = 2700, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 2701, p1_id = 603, p1_frame = 0, p1_end = 65, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2708, p1_id = 603, p1_frame = 7, p1_end = 65, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  tracker.update(make_snap({ bf = 2735, p1_id = 611, p1_frame = 0, p1_end = 44, p1_st = C.ACT_ST.ATCK, p2_dmg = 6, combo = 1 }))
  tracker.update(make_snap({ bf = 2740, p1_id = 611, p1_frame = 5, p1_end = 44, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 25, combo = 2 }))
  tracker.update(make_snap({ bf = 2753, p1_id = 903, p1_frame = 0, p1_end = 40, p1_st = C.ACT_ST.SPECIAL, p2_dmg = 23, combo = 2 }))
  local res1 = tracker.get_state().last_result
  assert_true(res1 ~= nil and res1.detail ~= nil, "Should produce drop result")
  assert_true(res1.detail:find("HP Thunder Dash", 1, true) ~= nil, "Detail must include move name: " .. tostring(res1.detail))
  assert_true(res1.detail:find("Action #", 1, true) == nil, "Detail must NOT expose raw Action #ID: " .. tostring(res1.detail))
  assert_eq(res1.actual_action_id, 903, "Diagnostic actual_action_id must remain 903 for logs")

  -- 2. Unmapped ActionID (#7777) with crouching HP input -> infers "Crouching Heavy Punch"
  tracker.set_active_combo("c_viper", "viper_med_od_seismo_hjc_sa1")
  tracker.update(make_snap({ bf = 2800, p1_id = 0, p1_st = C.ACT_ST.STAND }))
  tracker.update(make_snap({ bf = 2801, p1_id = 603, p1_frame = 0, p1_end = 65, p1_st = C.ACT_ST.ATCK }))
  tracker.update(make_snap({ bf = 2808, p1_id = 603, p1_frame = 7, p1_end = 65, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 22, combo = 1 }))
  tracker.update(make_snap({ bf = 2835, p1_id = 611, p1_frame = 0, p1_end = 44, p1_st = C.ACT_ST.ATCK, p2_dmg = 6, combo = 1 }))
  tracker.update(make_snap({ bf = 2840, p1_id = 611, p1_frame = 5, p1_end = 44, p1_hs = 11, p1_hs_org = 11, p1_st = C.ACT_ST.ATCK, p2_dmg = 25, combo = 2 }))
  tracker.update(make_snap({
    bf = 2853, p1_id = 7777, p1_frame = 0, p1_end = 30, p1_st = C.ACT_ST.ATCK, p2_dmg = 23, combo = 2,
    input = C.KEY_FLAG.LEVER_DOWN | C.KEY_FLAG.HP,
    pressed = C.KEY_FLAG.HP,
  }))
  local res2 = tracker.get_state().last_result
  assert_true(res2.detail:find("Crouching Heavy Punch", 1, true) ~= nil, "Unmapped normal should infer Crouching Heavy Punch: " .. tostring(res2.detail))
  assert_true(res2.detail:find("Action #", 1, true) == nil, "Unmapped detail must NOT expose raw Action #ID")
  assert_eq(res2.actual_action_id, 7777, "Diagnostic actual_action_id must remain 7777 for logs")

  -- 3. Saved subset calibration ([971]) still resolves default variant #973 as OD Seismic Hammer
  local saved = config.get_character_ids("c_viper")
  saved["OD.SEISMO"] = { 971 }
  config.save_character_ids("c_viper", saved)
  registry.apply_saved_calibrations("c_viper")
  local id973 = registry.identify_action_id("c_viper", 973)
  assert_true(id973 ~= nil and id973.key == "OD.SEISMO", "Saved subset [971] must preserve OD.SEISMO variant #973")
  assert_true(registry.matches_move_id(ch.moves["OD.SEISMO"], 973), "OD.SEISMO action_ids must keep #973")

  registry.reset_character_calibrations("c_viper")
end)

print(string.format("\n=== SF6Toolkit Tests Finished: %d passed, %d failed ===", passed, failed))
if failed > 0 then
  os.exit(1)
end
