-- =============================================================================
-- sf6_toolkit/characters/ken/combos.lua
-- Ken Masters (Classic Controls) Combo Library.
-- Uses ALL-CAPS Street Fighter shorthand (ST. / CR. / H.DP / M.JINRAI / DRC).
--
-- Implemented Starter Pack (v1):
--   1. Core BnB #1: ST.MP > ST.HP XX H.DP
--      (Target Combo cancel + Special Cancel timing)
--   2. Drive Rush BnB #2: CR.MK XX DRC , ST.MP > ST.HP XX H.DP
--      (DRC + Drive Rush Link + Target Combo + Special Cancel timing)
--
-- Below the 2 active combos is ready-to-enable scaffolding for Jinrai routes,
-- Light links, Corner loops, and Super Art cancels.
-- =============================================================================

local C      = require("sf6_toolkit.core.constants")
local schema = require("sf6_toolkit.combo.schema")

local T   = C.TRANSITION
local CAT = C.CATEGORY

return {
  -- =========================================================================
  -- IMPLEMENTED COMBO #1: Core Classic BnB (Target Combo -> Special Cancel)
  -- =========================================================================
  schema.combo({
    id          = "ken_bnb_tc_dp",
    name        = "BnB #1: Chin Buster -> Heavy DP",
    character   = "ken",
    controls    = "Classic",
    category    = CAT.BNB,
    difficulty  = "Starter",
    meter_cost  = "Meterless",
    description = "Ken's foundational meterless BnB. Practice Target Combo timing (ST.MP > ST.HP) and Special Cancel timing (ST.HP XX H.DP).",
    steps = {
      {
        move = "ST.MP",
        note = "Close/mid range starter. Confirm hit into ST.HP.",
      },
      {
        move       = "ST.HP_TC",
        label      = "ST.HP",
        transition = T.TARGET_COMBO,
        note       = "Tap HP right as ST.MP connects to trigger Chin Buster.",
      },
      {
        move       = "H.DP",
        transition = T.CANCEL,
        note       = "Finish DP+HP during hitstop of Chin Buster (ST.HP).",
      },
    },
  }),

  -- =========================================================================
  -- IMPLEMENTED COMBO #2: Low Poke Drive Rush Cancel BnB
  -- =========================================================================
  schema.combo({
    id          = "ken_drc_2mk_bnb",
    name        = "BnB #2: CR.MK XX DRC -> Chin Buster -> Heavy DP",
    character   = "ken",
    controls    = "Classic",
    category    = CAT.DRC,
    difficulty  = "Intermediate",
    meter_cost  = "3 Drive Bars",
    description = "Ken's signature neutral conversion. Trains Drive Rush Cancel timing, DR link timing into ST.MP, Target Combo, and DP cancel.",
    steps = {
      {
        move = "CR.MK",
        note = "Poke with crouching MK at mid-range.",
      },
      {
        move         = "DRC",
        transition   = T.DRC,
        window_start = 9, -- minimum frames inside Drive Rush before normal can cancel out
        note         = "Press MP+MK (or F,F) during CR.MK hitstop to Drive Rush Cancel.",
      },
      {
        move       = "ST.MP",
        transition = T.LINK,
        note       = "Press ST.MP right as Ken finishes the initial Drive Rush burst.",
      },
      {
        move       = "ST.HP_TC",
        label      = "ST.HP",
        transition = T.TARGET_COMBO,
        note       = "Chain straight into ST.HP Chin Buster.",
      },
      {
        move       = "H.DP",
        transition = T.CANCEL,
        note       = "Special cancel Chin Buster into Heavy Shoryuken.",
      },
    },
  }),

  -- =========================================================================
  -- IMPLEMENTED COMBO #3: Run Stop Punish Counter BnB (Meterless)
  -- =========================================================================
  schema.combo({
    id          = "ken_run_stop_pc_bnb",
    name        = "Run Stop #1: CR.HP (PC) XX RUN > STOP , Chin Buster XX H.DP",
    character   = "ken",
    controls    = "Classic",
    category    = CAT.RUN_STOP,
    difficulty  = "Advanced",
    meter_cost  = "Meterless (Auto Punish Counter)",
    description = "Ken's signature meterless Run Stop punish! Automatically sets the Training dummy to Punish Counter (+7 after STOP -> 3f link into ST.MP).",
    steps = {
      {
        move = "CR.HP",
        note = "Land Punish Counter CR.HP (dummy is auto-set to Punish Counter).",
      },
      {
        move       = "RUN",
        transition = T.CANCEL,
        note       = "Special cancel CR.HP on hit into Quick Dash (MK+HK).",
      },
      {
        move         = "STOP",
        transition   = T.STANCE_CANCEL,
        window_start = 10,
        sweet_spot   = 11,
        window_end   = 14,
        note         = "Tap LK right as Quick Dash allows Emergency Stop (~10-12f) to keep +7.",
      },
      {
        move       = "ST.MP",
        transition = T.LINK,
        note       = "Link ST.MP right as Emergency Stop finishes (~16f recovery, 4f SF6 buffer).",
      },
      {
        move       = "ST.HP_TC",
        label      = "ST.HP",
        transition = T.TARGET_COMBO,
        note       = "Chain ST.MP into ST.HP Chin Buster.",
      },
      {
        move       = "H.DP",
        transition = T.CANCEL,
        note       = "Special cancel Chin Buster into Heavy Shoryuken.",
      },
    },
  }),

  -- =========================================================================
  -- IMPLEMENTED COMBO #4: Normal-Hit DRC Run Stop Extension (No Dummy Setup!)
  -- =========================================================================
  schema.combo({
    id          = "ken_drc_run_stop_bnb",
    name        = "Run Stop #2: CR.MK XX DRC , CR.HP XX RUN > STOP , Chin Buster XX H.DP",
    character   = "ken",
    controls    = "Classic",
    category    = CAT.RUN_STOP,
    difficulty  = "Advanced",
    meter_cost  = "3 Drive Bars (Normal Hit)",
    description = "Full tournament DRC Run Stop route — works on standard Normal Hit! Trains DRC, DR link, RUN > STOP timing, and post-STOP link.",
    steps = {
      {
        move = "CR.MK",
        note = "Low poke starter (works on Normal Hit, no Punish Counter needed).",
      },
      {
        move         = "DRC",
        transition   = T.DRC,
        window_start = 9,
        note         = "Press MP+MK (or F,F) during CR.MK hitstop to Drive Rush Cancel.",
      },
      {
        move       = "CR.HP",
        transition = T.LINK,
        note       = "Press CR.HP cleanly out of Drive Rush for +4 DR hitstun bonus.",
      },
      {
        move       = "RUN",
        transition = T.CANCEL,
        note       = "Cancel DR CR.HP immediately into Quick Dash (MK+HK).",
      },
      {
        move         = "STOP",
        transition   = T.STANCE_CANCEL,
        window_start = 10,
        sweet_spot   = 11,
        window_end   = 14,
        note         = "Tap LK immediately at the earliest stop frame (~10-12f) to keep your link.",
      },
      {
        move       = "ST.MP",
        transition = T.LINK,
        note       = "Link ST.MP right as Emergency Stop recovers (use the 4f buffer!).",
      },
      {
        move       = "ST.HP_TC",
        label      = "ST.HP",
        transition = T.TARGET_COMBO,
        note       = "Chain into ST.HP Chin Buster.",
      },
      {
        move       = "H.DP",
        transition = T.CANCEL,
        note       = "Cancel Chin Buster into Heavy Shoryuken.",
      },
    },
  }),

  -- =========================================================================
  -- SCAFFOLDING TEMPLATES (Ready to uncomment & calibrate when expanding!)
  -- =========================================================================
  --[[
  -- Light Hit-Confirm Link BnB (CR.LP , ST.LK XX H.DP):
  schema.combo({
    id          = "ken_light_link_dp",
    name        = "Light Link: CR.LP , ST.LK XX H.DP",
    character   = "ken",
    controls    = "Classic",
    category    = CAT.LINK,
    difficulty  = "Starter",
    meter_cost  = "Meterless",
    description = "Pure 4f-buffer link practice from crouch jab into standing LK XX Heavy DP.",
    steps = {
      { move = "CR.LP" },
      { move = "ST.LK", transition = T.LINK,   note = "Press ST.LK right as CR.LP recovers (4f buffer)." },
      { move = "H.DP",  transition = T.CANCEL, note = "Cancel ST.LK hitstop directly into H.DP." },
    },
  }),

  -- Jinrai Kick Route (CR.MK XX M.JINRAI -> F+LK):
  schema.combo({
    id          = "ken_jinrai_poke",
    name        = "Jinrai Route: CR.MK XX M.JINRAI -> F+LK",
    character   = "ken",
    controls    = "Classic",
    category    = CAT.JINRAI,
    difficulty  = "Starter",
    meter_cost  = "Meterless",
    description = "Meterless low poke into Medium Jinrai and Low follow-up.",
    steps = {
      { move = "CR.MK" },
      { move = "M.JINRAI",  transition = T.CANCEL, note = "Cancel CR.MK on hit into M.JINRAI." },
      { move = "JINRAI~LK", transition = T.CANCEL, note = "Press F+LK during Jinrai hitstop." },
    },
  }),

  -- Super Art 3 Cancel (ST.MP > ST.HP XX H.DP XX SA3):
  schema.combo({
    id          = "ken_bnb_sa3_cancel",
    name        = "Super Cancel: ST.MP > ST.HP XX H.DP XX SA3",
    character   = "ken",
    controls    = "Classic",
    category    = CAT.SUPER,
    difficulty  = "Intermediate",
    meter_cost  = "3 Super Bars",
    description = "Cancel Heavy Shoryuken into SA3 Shinryu Reppa (QCF+P -> QCF+K shortcut).",
    steps = {
      { move = "ST.MP" },
      { move = "ST.HP_TC", label = "ST.HP", transition = T.TARGET_COMBO },
      { move = "H.DP",     transition = T.CANCEL },
      { move = "SA3",      transition = T.SUPER_CANCEL, note = "Buffer QCFx2+K during H.DP startup/hit." },
    },
  }),
  ]]
}
