-- =============================================================================
-- sf6_toolkit/characters/ken/moves.lua
-- Ken Masters (Classic Controls) complete move catalog & scaffolding.
-- Uses ALL-CAPS Street Fighter shorthand (ST. / CR. / L.DP / M.JINRAI / DRC).
--
-- Note on SF6 ActionIDs:
--   Default action_ids are SF6 standard starting ranges. Because Capcom can
--   shift internal ActionIDs across patches, SF6Toolkit provides a 1-click
--   "Learn" button per move in the ImGui Calibration panel that captures and
--   saves the exact live ActionID from your installed SF6 build.
-- =============================================================================

local C      = require("sf6_toolkit.core.constants")
local schema = require("sf6_toolkit.combo.schema")

local KEY = C.KEY_FLAG
local ST  = C.ACT_ST

return {
  -- -------------------------------------------------------------------------
  -- Standing & Crouching Normals (Classic)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "ST.LP",
    name            = "Standing Light Punch",
    notation        = "ST.LP",
    category        = "normal",
    startup         = 4,
    action_ids      = { 600 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LP },
  }),

  schema.move({
    key             = "CR.LP",
    name            = "Crouching Light Punch",
    notation        = "CR.LP",
    category        = "normal",
    startup         = 4,
    action_ids      = { 606 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LP },
  }),

  schema.move({
    key             = "ST.LK",
    name            = "Standing Light Kick",
    notation        = "ST.LK",
    category        = "normal",
    startup         = 5,
    action_ids      = { 603 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LK },
  }),

  schema.move({
    key             = "CR.LK",
    name            = "Crouching Light Kick",
    notation        = "CR.LK",
    category        = "normal",
    startup         = 4,
    action_ids      = { 609 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.LK },
  }),

  schema.move({
    key             = "ST.MP",
    name            = "Standing Medium Punch",
    notation        = "ST.MP",
    category        = "normal",
    startup         = 5,
    action_ids      = { 604 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MP },
    notes           = "Starter for Chin Buster target combo (ST.MP > ST.HP)",
  }),

  schema.move({
    key             = "CR.MP",
    name            = "Crouching Medium Punch",
    notation        = "CR.MP",
    category        = "normal",
    startup         = 6,
    action_ids      = { 607 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MP },
  }),

  schema.move({
    key             = "ST.MK",
    name            = "Standing Medium Kick",
    notation        = "ST.MK",
    category        = "normal",
    startup         = 8,
    action_ids      = { 604 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MK },
  }),

  schema.move({
    key             = "CR.MK",
    name            = "Crouching Medium Kick",
    notation        = "CR.MK",
    category        = "normal",
    startup         = 7,
    action_ids      = { 634 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.MK },
    notes           = "Primary low poke into DRC or Jinrai Kick",
  }),

  schema.move({
    key             = "ST.HP",
    name            = "Standing Heavy Punch",
    notation        = "ST.HP",
    category        = "normal",
    startup         = 10,
    action_ids      = { 602 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HP },
  }),

  schema.move({
    key             = "CR.HP",
    name            = "Crouching Heavy Punch",
    notation        = "CR.HP",
    category        = "normal",
    startup         = 8,
    action_ids      = { 608 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HP },
  }),

  schema.move({
    key             = "ST.HK",
    name            = "Standing Heavy Kick",
    notation        = "ST.HK",
    category        = "normal",
    startup         = 12,
    action_ids      = { 605 },
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HK },
  }),

  -- -------------------------------------------------------------------------
  -- Target Combos
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "ST.HP_TC",
    name            = "Chin Buster (ST.MP > ST.HP)",
    notation        = "ST.HP",
    category        = "target_combo",
    startup         = 9,
    action_ids      = { 677 },
    calibrated      = true,
    expected_act_st = ST.ATCK,
    input_buttons   = { KEY.HP },
    requires_prev   = "ST.MP",
    notes           = "2nd hit of Chin Buster target combo — must cancel out of ST.MP",
  }),

  -- -------------------------------------------------------------------------
  -- System: Drive Rush Cancel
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
    notes           = "Press your 1-button Parry macro (or MP+MK / F,F) as the normal connects",
  }),

  -- -------------------------------------------------------------------------
  -- Specials: Shoryuken (DP + P)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "L.DP",
    name            = "Light Shoryuken",
    notation        = "L.DP",
    category        = "special",
    startup         = 5,
    action_ids      = { 905 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LP },
  }),

  schema.move({
    key             = "M.DP",
    name            = "Medium Shoryuken",
    notation        = "M.DP",
    category        = "special",
    startup         = 6,
    action_ids      = { 906 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.MP },
  }),

  schema.move({
    key             = "H.DP",
    name            = "Heavy Shoryuken",
    notation        = "H.DP",
    category        = "special",
    startup         = 7,
    action_ids      = { 957 },
    calibrated      = true,
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HP },
    notes           = "Classic BnB ender & SA3 cancel route (F, D, DF + HP)",
  }),

  -- -------------------------------------------------------------------------
  -- Specials: Jinrai Kick (QCF + K) & Follow-ups (Scaffolding)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "M.JINRAI",
    name            = "Medium Jinrai Kick",
    notation        = "M.JINRAI",
    category        = "special",
    startup         = 16,
    action_ids      = { 921 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.MK },
  }),

  schema.move({
    key             = "H.JINRAI",
    name            = "Heavy Jinrai Kick",
    notation        = "H.JINRAI",
    category        = "special",
    startup         = 25,
    action_ids      = { 922 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HK },
  }),

  schema.move({
    key             = "JINRAI~LK",
    name            = "Kazekama Shin Kick (F+LK)",
    notation        = "F+LK",
    category        = "special",
    startup         = 11,
    action_ids      = { 925 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK },
    requires_prev   = "M.JINRAI",
  }),

  schema.move({
    key             = "JINRAI~HK",
    name            = "Senka Snap Kick (F+HK)",
    notation        = "F+HK",
    category        = "special",
    startup         = 15,
    action_ids      = { 927 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HK },
    requires_prev   = "H.JINRAI",
  }),

  -- -------------------------------------------------------------------------
  -- Specials: Tatsumaki, Dragonlash & Quick Dash (Scaffolding)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "L.TATSU",
    name            = "Light Tatsumaki Senpu-kyaku",
    notation        = "L.TATSU",
    category        = "special",
    startup         = 4,
    action_ids      = { 910 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK },
  }),

  schema.move({
    key             = "H.TATSU",
    name            = "Heavy Tatsumaki Senpu-kyaku",
    notation        = "H.TATSU",
    category        = "special",
    startup         = 14,
    action_ids      = { 912 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HK },
  }),

  schema.move({
    key             = "H.DRAGONLASH",
    name            = "Heavy Dragonlash Kick",
    notation        = "H.DRAGONLASH",
    category        = "special",
    startup         = 28,
    action_ids      = { 932 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.HK },
  }),

  schema.move({
    key             = "RUN",
    name            = "Quick Dash (KK)",
    notation        = "RUN",
    category        = "stance",
    startup         = 1,
    action_ids      = { 940 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.MK, KEY.HK },
    macro_key       = "macro_kk_mask",
    is_non_hitting  = true,
    notes           = "Press MK+HK (or your KK macro) to cancel heavy normals into Quick Dash",
  }),

  schema.move({
    key             = "STOP",
    name            = "Emergency Stop (RUN > LK)",
    notation        = "STOP",
    category        = "stance",
    startup         = 1,
    action_ids      = { 941 },
    expected_act_st = ST.SPECIAL,
    input_buttons   = { KEY.LK },
    requires_prev   = "RUN",
    is_non_hitting  = true,
    notes           = "Tap LK right as Quick Dash opens (~10-11f) to halt and link into normals",
  }),

  -- -------------------------------------------------------------------------
  -- Super Arts (Scaffolding)
  -- -------------------------------------------------------------------------
  schema.move({
    key             = "SA1",
    name            = "SA1: Dragonlash Flame",
    notation        = "SA1",
    category        = "super",
    startup         = 7,
    action_ids      = { 1000 },
    expected_act_st = ST.SUPER,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
  }),

  schema.move({
    key             = "SA3",
    name            = "SA3: Shinryu Reppa",
    notation        = "SA3",
    category        = "super",
    startup         = 7,
    action_ids      = { 1002 },
    expected_act_st = ST.SUPER,
    input_buttons   = { KEY.LK, KEY.MK, KEY.HK },
    notes           = "Cancels cleanly out of Heavy Shoryuken (H.DP XX SA3)",
  }),
}
