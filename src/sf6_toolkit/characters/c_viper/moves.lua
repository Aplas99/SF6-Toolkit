-- =============================================================================
-- sf6_toolkit/characters/c_viper/moves.lua
-- C. Viper (Classic Controls) complete move catalog & frame-data scaffolding.
-- Uses ALL-CAPS Street Fighter shorthand (ST. / CR. / j. / HJC / L.SEISMO).
--
-- Note on SF6 ActionIDs:
--   Every move except universal DRC (#501) and auto-detected High Jump Cancel
--   (HJC via ACT_ST.JUMP) starts with calibrated = false so STEP 1B guides you
--   through 1-click Learn in Training Mode for your exact SF6 build.
--   All default placeholder IDs are strictly unique so offline simulations and
--   telemetry never collide.
-- =============================================================================

local C      = require("sf6_toolkit.core.constants")
local schema = require("sf6_toolkit.combo.schema")

local KEY = C.KEY_FLAG
local ST  = C.ACT_ST

return {
  -- -------------------------------------------------------------------------
  -- Standing & Crouching Normals (Classic — SuperCombo SF6 Data)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "ST.LP",
    name            = "Standing Light Punch",
    notation        = "ST.LP",
    category        = "normal",
    startup         = 4,
    action_ids      = { 600, 639 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LP },
    notes           = "4f startup (+4 on hit, +8 on PC). Chain, Special, SA, & HJ cancelable.",
  }),

  schema.move({
    key             = "CR.LP",
    name            = "Crouching Light Punch",
    notation        = "CR.LP",
    category        = "normal",
    startup         = 4,
    action_ids      = { 610, 642 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LP },
    notes           = "4f startup (+5 on hit -> links ST.LK; +9 on PC -> links CR.HP). Chain/Sp/HJ cancelable.",
  }),

  schema.move({
    key             = "ST.LK",
    name            = "Standing Light Kick",
    notation        = "ST.LK",
    category        = "normal",
    startup         = 5,
    action_ids      = { 605 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LK },
    notes           = "5f startup (+3 on hit). Links after CR.LP or CR.MK into Thunder Dash.",
  }),

  schema.move({
    key             = "CR.LK",
    name            = "Crouching Light Kick",
    notation        = "CR.LK",
    category        = "normal",
    startup         = 5,
    action_ids      = { 614 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LK },
    notes           = "5f low starter (+4 on hit). Chain & HJ cancelable.",
  }),

  schema.move({
    key             = "ST.MP",
    name            = "Standing Medium Punch",
    notation        = "ST.MP",
    category        = "normal",
    startup         = 8,
    action_ids      = { 603 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MP },
    notes           = "8f startup (+6 on hit -> links CR.MP). Special, SA, & HJ cancelable.",
  }),

  schema.move({
    key             = "CR.MP",
    name            = "Crouching Medium Punch",
    notation        = "CR.MP",
    category        = "normal",
    startup         = 6,
    action_ids      = { 611 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MP },
    notes           = "6f startup (+5 on hit). Primary medium link into Focus Force, Burning Kick, Thunder Dash, or OD Seismo.",
  }),

  schema.move({
    key             = "ST.MK",
    name            = "Standing Medium Kick",
    notation        = "ST.MK",
    category        = "normal",
    startup         = 8,
    action_ids      = { 606 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MK },
    notes           = "8f startup (+5 on hit). High Jump cancelable ONLY (use HJC prejump cancel into 214P).",
  }),

  schema.move({
    key             = "CR.MK",
    name            = "Crouching Medium Kick",
    notation        = "CR.MK",
    category        = "normal",
    startup         = 8,
    action_ids      = { 607 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MK },
    notes           = "8f low poke (+5 on hit -> links ST.LK). High Jump cancelable.",
  }),

  schema.move({
    key             = "ST.HP",
    name            = "Standing Heavy Punch",
    notation        = "ST.HP",
    category        = "normal",
    startup         = 12,
    action_ids      = { 608 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HP },
    notes           = "12f startup (+3 on hit). High Jump cancelable only.",
  }),

  schema.move({
    key             = "CR.HP",
    name            = "Crouching Heavy Punch",
    notation        = "CR.HP",
    category        = "normal",
    startup         = 9,
    action_ids      = { 609 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HP },
    notes           = "9f heavy starter. Special, SA, & HJ cancelable — primary starter for Seismo HJC BnBs.",
  }),

  schema.move({
    key             = "ST.HK",
    name            = "Standing Heavy Kick",
    notation        = "ST.HK",
    category        = "normal",
    startup         = 10,
    action_ids      = { 618 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HK },
    notes           = "10f startup (+4 on hit). High Jump cancelable ONLY (juggle pickup & HJC prejump cancel).",
  }),

  schema.move({
    key             = "CR.HK",
    name            = "Viper Kick (CR.HK)",
    notation        = "CR.HK",
    category        = "normal",
    startup         = 10,
    action_ids      = { 619 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HK },
  }),

  -- -------------------------------------------------------------------------
  -- Command Normals
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "F.MP",
    name            = "Viper Elbow (6MP)",
    notation        = "F.MP",
    category        = "normal",
    startup         = 22,
    action_ids      = { 620 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MP },
  }),

  schema.move({
    key             = "F.HK",
    name            = "Double Kick (6HK)",
    notation        = "F.HK",
    category        = "normal",
    startup         = 11,
    action_ids      = { 621 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HK },
  }),

  -- -------------------------------------------------------------------------
  -- Jumping Normals (Aerials — used in HJC juggle & corner punish routes)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "j.MP",
    name            = "Jumping Medium Punch",
    notation        = "j.MP",
    category        = "normal",
    startup         = 8,
    action_ids      = { 650 },
    expected_act_st = ST.JUMP_NORM,
    input_buttons   = { KEY.MP },
    is_aerial       = true,
    notes           = "8f aerial normal, cancelable into Aerial Burning Kick (j.236K) for safe jump setups.",
  }),

  schema.move({
    key             = "j.HP",
    name            = "Jumping Heavy Punch",
    notation        = "j.HP",
    category        = "normal",
    startup         = 11,
    action_ids      = { 651 },
    expected_act_st = ST.JUMP_NORM,
    input_buttons   = { KEY.HP },
    is_aerial       = true,
    notes           = "11f aerial normal. Used after PC ST.HK > HJC ~ j.HP into grounded CR.HP.",
  }),

  schema.move({
    key             = "j.MK",
    name            = "Jumping Medium Kick",
    notation        = "j.MK",
    category        = "normal",
    startup         = 7,
    action_ids      = { 652 },
    expected_act_st = ST.JUMP_NORM,
    input_buttons   = { KEY.MK },
    is_aerial       = true,
  }),

  schema.move({
    key             = "j.HK",
    name            = "Jumping Heavy Kick",
    notation        = "j.HK",
    category        = "normal",
    startup         = 8,
    action_ids      = { 653 },
    expected_act_st = ST.JUMP_NORM,
    input_buttons   = { KEY.HK },
    is_aerial       = true,
  }),

  -- -------------------------------------------------------------------------
  -- System & Signature Cancels: Drive Rush Cancel & High Jump Cancel (2~8 / 2~9)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "DRC",
    name            = "Drive Rush Cancel (Parry Macro / F,F)",
    notation        = "DRC",
    category        = "drc",
    startup         = 9,
    action_ids      = { 501 },
    calibrated      = true,
    expected_act_st = ST.DASH,
    input_buttons   = { KEY.MP, KEY.MK },
    macro_key       = "macro_parry_mask",
    requires_cancel = true,
    is_drc          = true,
    notes           = "Press your 1-button Parry macro (or MP+MK / F,F) as the normal connects.",
  }),

  schema.move({
    key                  = "HJC",
    name                 = "High Jump Cancel (2~8 / 2~9)",
    notation             = "HJC",
    category             = "stance",
    startup              = 6, -- 6 prejump frames (ACT_ST.SPECIAL #1037, fr 0..5) -> 40f airborne (#1023, fr 0..39)
    action_ids           = { 1037 },
    air_continuation_ids = { 1022, 1023, 1024 }, -- SF6 airborne High Jump ActionIDs right after prejump ends
    calibrated           = true,
    expected_act_st      = ST.SPECIAL,
    input_buttons        = { KEY.LEVER_UP },
    requires_cancel      = true,
    is_hjc               = true,
    notes                = "Verified High Jump prejump (#1037, 6f) -> airborne (#1023, 40f). Grounded specials cancel f1-5; aerials start f6+.",
  }),

  -- -------------------------------------------------------------------------
  -- Specials: Thunder Dash (214P) & Tracer Combination (214P~6PP)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "L.THUNDER",
    name            = "LP Thunder Dash (214LP)",
    notation        = "L.THUNDER",
    category        = "special",
    startup         = 17,
    action_ids      = { 900 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP },
    notes           = "17f startup. Cancelable into LP Tracer Combination (6PP) or SA3.",
  }),

  schema.move({
    key             = "M.THUNDER",
    name            = "MP Thunder Dash (214MP)",
    notation        = "M.THUNDER",
    category        = "special",
    startup         = 16,
    action_ids      = { 901 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.MP },
    notes           = "16f startup. Juggles after low Air MK Burning Kick; cancels into MP Tracer (6PP) -> SA3.",
  }),

  schema.move({
    key             = "H.THUNDER",
    name            = "HP Thunder Dash (214HP)",
    notation        = "H.THUNDER",
    category        = "special",
    startup         = 7,
    action_ids      = { 903 },
    calibrated      = true,
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HP },
    notes           = "7f upward Thunder Dash. Combos from lights and juggles after Air HK Burning Kick.",
  }),

  schema.move({
    key             = "OD.THUNDER",
    name            = "OD Thunder Dash (214PP)",
    notation        = "OD.THUNDER",
    category        = "special",
    startup         = 18,
    action_ids      = { 908 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP, KEY.MP, KEY.HP },
    macro_key       = "macro_pp_mask",
  }),

  schema.move({
    key             = "L.TRACER",
    name            = "LP Tracer Combination (214LP~6PP)",
    notation        = "6PP",
    category        = "special",
    startup         = 15,
    action_ids      = { 904 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP, KEY.MP, KEY.HP },
    macro_key       = "macro_pp_mask",
    requires_prev   = "L.THUNDER",
    notes           = "Costs 1 Drive bar. Best Tracer version for SA3 cancel (214LP~6PP > SA3).",
  }),

  schema.move({
    key             = "M.TRACER",
    name            = "MP Tracer Combination (214MP~6PP)",
    notation        = "6PP",
    category        = "special",
    startup         = 21,
    action_ids      = { 905 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP, KEY.MP, KEY.HP },
    macro_key       = "macro_pp_mask",
    requires_prev   = "M.THUNDER",
    notes           = "Costs 1 Drive bar. OTG-bounces juggled opponents so SA3 connects cleanly!",
  }),

  schema.move({
    key             = "H.TRACER",
    name            = "HP Tracer Combination (214HP~6PP)",
    notation        = "6PP",
    category        = "special",
    startup         = 17,
    action_ids      = { 916 },
    calibrated      = true,
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP, KEY.MP, KEY.HP },
    macro_key       = "macro_pp_mask",
    requires_prev   = "H.THUNDER",
    notes           = "Costs 1 Drive bar. Hit-only follow-up from HP Thunder Dash with Viper's best oki.",
  }),

  schema.move({
    key             = "THUNDER.FEINT",
    name            = "Thunder Dash Feint (214HP~K)",
    notation        = "FEINT",
    category        = "stance",
    startup         = 6,
    action_ids      = { 907 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    requires_prev   = "H.THUNDER",
    is_non_hitting  = true,
  }),

  -- -------------------------------------------------------------------------
  -- Specials: Grounded Burning Kick (236K) & Follow-ups (PP / KK)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "L.BURN",
    name            = "LK Burning Kick (236LK)",
    notation        = "L.BURN",
    category        = "special",
    startup         = 23,
    action_ids      = { 910 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK },
    late_aerial_moves = { "j.L.BURN", "j.M.BURN", "j.H.BURN" },
    notes           = "23f grounded Burning Kick. Natural combo from CR.MP into Knuckled Pursuit (PP).",
  }),

  schema.move({
    key             = "M.BURN",
    name            = "MK Burning Kick (236MK)",
    notation        = "M.BURN",
    category        = "special",
    startup         = 25,
    action_ids      = { 911 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.MK },
    late_aerial_moves = { "j.M.BURN", "j.L.BURN", "j.H.BURN" },
  }),

  schema.move({
    key             = "H.BURN",
    name            = "HK Burning Kick (236HK)",
    notation        = "H.BURN",
    category        = "special",
    startup         = 27,
    action_ids      = { 912 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HK },
    late_aerial_moves = { "j.H.BURN", "j.M.BURN", "j.L.BURN" },
  }),

  schema.move({
    key             = "OD.BURN",
    name            = "OD Burning Kick (236KK)",
    notation        = "OD.BURN",
    category        = "special",
    startup         = 8,
    action_ids      = { 930 },
    calibrated      = true,
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    macro_key       = "macro_kk_mask",
    late_aerial_moves = { "j.OD.BURN", "j.L.BURN", "j.M.BURN", "j.H.BURN" },
    notes           = "8f 2-hit OD special (2 Drive bars). Cancels cleanly into SA2 or SA3.",
  }),

  schema.move({
    key             = "BK.PURSUIT",
    name            = "Knuckled Pursuit (236K~PP)",
    notation        = "PP",
    category        = "special",
    startup         = 12,
    action_ids      = { 914 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP, KEY.MP, KEY.HP },
    macro_key       = "macro_pp_mask",
    requires_prev   = "L.BURN",
    notes           = "Costs 1 Drive bar. Natural combo follow-up after LK Burning Kick for point-blank +2 oki.",
  }),

  schema.move({
    key             = "BK.DOUBLE",
    name            = "Double Burn (236K~KK)",
    notation        = "KK",
    category        = "special",
    startup         = 21,
    action_ids      = { 915 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    macro_key       = "macro_kk_mask",
    requires_prev   = "L.BURN",
  }),

  -- -------------------------------------------------------------------------
  -- Specials: Aerial Burning Kick (j.236K)
  -- -------------------------------------------------------------------------
  schema.move({
    key                  = "j.L.BURN",
    name                 = "LK Aerial Burning Kick (j.236LK)",
    notation             = "j.L.BURN",
    category             = "special",
    startup              = 22,
    action_ids           = { 920 },
    expected_act_st      = ST.SPECIAL,
    input_buttons        = { KEY.LK },
    is_aerial            = true,
    early_grounded_moves = { "L.BURN", "M.BURN", "H.BURN" },
  }),

  schema.move({
    key                  = "j.M.BURN",
    name                 = "MK Aerial Burning Kick (j.236MK)",
    notation             = "j.M.BURN",
    category             = "special",
    startup              = 20,
    action_ids           = { 921 },
    expected_act_st      = ST.SPECIAL,
    input_buttons        = { KEY.MK },
    is_aerial            = true,
    early_grounded_moves = { "M.BURN", "L.BURN", "H.BURN" },
    notes                = "20f aerial special. Perform low right after HJC liftoff (frame 7+) — too early gives grounded 236MK!",
  }),

  schema.move({
    key                  = "j.H.BURN",
    name                 = "HK Aerial Burning Kick (j.236HK)",
    notation             = "j.H.BURN",
    category             = "special",
    startup              = 18,
    action_ids           = { 929 },
    calibrated           = true,
    expected_act_st      = ST.SPECIAL,
    input_buttons        = { KEY.HK },
    is_aerial            = true,
    early_grounded_moves = { "H.BURN", "M.BURN", "L.BURN" },
    notes                = "18f aerial special. Signature juggle bridge after Seismo > HJC into 214HP~6PP, SA1, or OD.BURN.",
  }),

  schema.move({
    key                  = "j.OD.BURN",
    name                 = "OD Aerial Burning Kick (j.236KK)",
    notation             = "j.OD.BURN",
    category             = "special",
    startup              = 18,
    action_ids           = { 923 },
    expected_act_st      = ST.SPECIAL,
    input_buttons        = { KEY.LK, KEY.MK, KEY.HK },
    macro_key            = "macro_kk_mask",
    is_aerial            = true,
    early_grounded_moves = { "OD.BURN" },
  }),

  -- -------------------------------------------------------------------------
  -- Specials: Seismic Hammer (623P) & Focus Force (214K)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "L.SEISMO",
    name            = "LP Seismic Hammer (623LP)",
    notation        = "L.SEISMO",
    category        = "special",
    startup         = 24,
    action_ids      = { 960 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP },
    notes           = "24f close Seismic Hammer launcher. High Jump Cancelable (18f window) on hit/block!",
  }),

  schema.move({
    key             = "M.SEISMO",
    name            = "MP Seismic Hammer (623MP)",
    notation        = "M.SEISMO",
    category        = "special",
    startup         = 24,
    action_ids      = { 961 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.MP },
  }),

  schema.move({
    key             = "H.SEISMO",
    name            = "HP Seismic Hammer (623HP)",
    notation        = "H.SEISMO",
    category        = "special",
    startup         = 24,
    action_ids      = { 962 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HP },
  }),

  schema.move({
    key             = "OD.SEISMO",
    name            = "OD Seismic Hammer (623PP)",
    notation        = "OD.SEISMO",
    category        = "special",
    startup         = 19,
    action_ids      = { 971, 972, 973 },
    calibrated      = true,
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP, KEY.MP, KEY.HP },
    macro_key       = "macro_pp_mask",
    notes           = "19f wide OD launcher (2 Drive bars). Combos from CR.MP; High Jump Cancelable (21f window).",
  }),

  schema.move({
    key             = "FOCUS",
    name            = "Focus Force Lv.1 (214K)",
    notation        = "FOCUS",
    category        = "special",
    startup         = 13,
    action_ids      = { 940 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    notes           = "13f meterless 2-hit knockdown ender after CR.MP.",
  }),

  schema.move({
    key             = "OD.FOCUS",
    name            = "OD Focus Force Lv.1 (214KK)",
    notation        = "OD.FOCUS",
    category        = "special",
    startup         = 10,
    action_ids      = { 941 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    macro_key       = "macro_kk_mask",
  }),

  -- -------------------------------------------------------------------------
  -- Super Arts
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "SA1",
    name            = "SA1: Limit Decoupler (236236K)",
    notation        = "SA1",
    category        = "super",
    startup         = 8,
    action_ids      = { 1200 },
    calibrated      = true,
    expected_act_st = ST.SUPER,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    notes           = "8f Install Super! Makes High Jump Cancels & Follow-ups free (0 Drive) and regenerates Drive.",
  }),

  schema.move({
    key             = "SA2",
    name            = "SA2: Mission Complete (214214P)",
    notation        = "SA2",
    category        = "super",
    startup         = 7,
    action_ids      = { 1214 },
    calibrated      = true,
    expected_act_st = ST.SUPER,
    input_buttons   = { KEY.LP, KEY.MP, KEY.HP },
    notes           = "7f Super Art. Cancels cleanly from OD Burning Kick (236KK > SA2).",
  }),

  schema.move({
    key             = "SA3",
    name            = "SA3: Hard Luck Rejector (214214K)",
    notation        = "SA3",
    category        = "super",
    startup         = 10,
    action_ids      = { 1220 },
    expected_act_st = ST.SUPER,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    notes           = "10f Level 3 Super. Cancels from 214LP~6PP, juggled 214MP~6PP, or OD 236KK.",
  }),
}
