-- =============================================================================
-- sf6_toolkit/characters/c_viper/combos.lua
-- C. Viper (Classic Controls) Combo Library — curated from SuperCombo SF6 Wiki.
-- Covers Light Starters, Medium Starters, Heavy Starters (Seismo HJC), and
-- Punish Counter routes (including Grounded Prejump HJC & Triple-HJC Cashout).
--
-- Jump Cancel Timing Reference (C. Viper High Jump = 6f prejump, airborne f7+):
--   - Entering HJC (T.JUMP_CANCEL): cancel on hit from normals or Seismic Hammer.
--   - Grounded Prejump HJC (T.AIR_CANCEL, window 1..6, sweet_spot 3):
--       e.g., ST.MK > HJC ~ L.THUNDER, ST.HK > HJC ~ OD.BURN.
--   - Aerial HJC (T.AIR_CANCEL, window 7..15, sweet_spot 8-9):
--       e.g., L.SEISMO > HJC ~ j.H.BURN / j.M.BURN / j.MP.
--       Inputting during frames 1-6 triggers grounded Burning Kick -> reported
--       as exact "-Nf EARLY (GROUNDED!)" drop!
-- =============================================================================

local C      = require("sf6_toolkit.core.constants")
local schema = require("sf6_toolkit.combo.schema")

local T   = C.TRANSITION
local CAT = C.CATEGORY

return {
  -- =========================================================================
  -- LIGHT STARTERS (SuperCombo: Light Starter — Normal Hit)
  -- =========================================================================
  schema.combo({
    id          = "viper_light_chain_hp_thunder",
    name        = "Light #1: CR.LK ~ CR.LP ~ ST.LP XX H.THUNDER > 6PP",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.LIGHT_STARTER,
    difficulty  = "Starter",
    meter_cost  = "1 Drive Bar (1540 dmg)",
    description = "Simple low light chain that frame-traps reversal buttons on block, ending in HP Thunder Dash + Tracer Combination for Viper's best oki.",
    steps = {
      {
        move = "CR.LK",
        note = "Low starter (5f). Chain straight into CR.LP.",
      },
      {
        move       = "CR.LP",
        transition = T.CHAIN,
        note       = "Chain cancel CR.LK into CR.LP during hitstop.",
      },
      {
        move       = "ST.LP",
        transition = T.CHAIN,
        note       = "Chain cancel into ST.LP while hit-confirming.",
      },
      {
        move       = "H.THUNDER",
        transition = T.CANCEL,
        note       = "Special cancel ST.LP into HP Thunder Dash (214HP).",
      },
      {
        move       = "H.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Press 6PP (or Forward + PP macro) on HP Thunder Dash hit for Tracer follow-up.",
      },
    },
  }),

  schema.combo({
    id          = "viper_light_link_5lk_thunder",
    name        = "Light #2: CR.LK ~ CR.LP ~ CR.LP , ST.LK XX H.THUNDER > 6PP",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.LIGHT_STARTER,
    difficulty  = "Starter",
    meter_cost  = "1 Drive Bar (1580 dmg)",
    description = "Extended 3-light hit-confirm chain with a tight 0f-slack (+5 into 5f) link into ST.LK XX HP Thunder Dash > 6PP. Great for catching walk-back.",
    steps = {
      {
        move = "CR.LK",
        note = "Start with CR.LK at close range to catch walk-back.",
      },
      {
        move       = "CR.LP",
        transition = T.CHAIN,
        note       = "Chain CR.LK into CR.LP.",
      },
      {
        move       = "CR.LP",
        transition = T.CHAIN,
        note       = "Chain a second CR.LP (+5 on hit sets up the ST.LK link).",
      },
      {
        move       = "ST.LK",
        transition = T.LINK,
        note       = "Frame-1 link (4f SF6 buffer) right as CR.LP recovers!",
      },
      {
        move       = "H.THUNDER",
        transition = T.CANCEL,
        note       = "Cancel ST.LK cleanly into HP Thunder Dash (214HP).",
      },
      {
        move       = "H.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Confirm hit into 6PP Tracer Combination.",
      },
    },
  }),

  schema.combo({
    id          = "viper_light_od_burn_sa2",
    name        = "Light #3: CR.LK ~ CR.LP XX OD.BURN XX SA2",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.LIGHT_STARTER,
    difficulty  = "Starter",
    meter_cost  = "2 Drive + 2 Super (3090 dmg)",
    description = "Reliable light-confirm Super cashout. 2 lights scales best into OD Burning Kick (236KK) XX SA2 Mission Complete.",
    steps = {
      {
        move = "CR.LK",
        note = "Low light starter.",
      },
      {
        move       = "CR.LP",
        transition = T.CHAIN,
        note       = "Chain into CR.LP while confirming hit.",
      },
      {
        move          = "OD.BURN",
        transition    = T.CANCEL,
        expected_hits = 2,
        note          = "Cancel CR.LP into OD Burning Kick (236KK — 2 hits).",
      },
      {
        move       = "SA2",
        transition = T.SUPER_CANCEL,
        window_end = 18,
        note       = "Super cancel OD Burning Kick into SA2 (214214P) on hit!",
      },
    },
  }),

  -- =========================================================================
  -- MEDIUM STARTERS (SuperCombo: Medium Starter — Normal Hit)
  -- =========================================================================
  schema.combo({
    id          = "viper_med_meterless_focus",
    name        = "Medium #1: ST.MP , CR.MP XX FOCUS",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.MEDIUM_STARTER,
    difficulty  = "Starter",
    meter_cost  = "Meterless (2000 dmg)",
    description = "Core meterless knockdown BnB. ST.MP (+6) links cleanly into 6f CR.MP -> Focus Force (214K). Forward dash after for +3 oki.",
    steps = {
      {
        move = "ST.MP",
        note = "Confirm ST.MP (+6 on hit).",
      },
      {
        move       = "CR.MP",
        transition = T.LINK,
        note       = "Link 6f CR.MP right at recovery end (use the 4f SF6 buffer).",
      },
      {
        move          = "FOCUS",
        transition    = T.CANCEL,
        expected_hits = 2,
        note          = "Special cancel CR.MP into Focus Force Lv.1 (214K).",
      },
    },
  }),

  schema.combo({
    id          = "viper_med_lk_burn_pursuit",
    name        = "Medium #2: ST.MP , CR.MP XX L.BURN > PP",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.MEDIUM_STARTER,
    difficulty  = "Starter",
    meter_cost  = "1 Drive Bar (2480 dmg)",
    description = "High-damage 1-bar medium BnB ending in LK Burning Kick > Knuckled Pursuit (PP) for point-blank +2 dash oki.",
    steps = {
      {
        move = "ST.MP",
        note = "Starter ST.MP (+6 on hit).",
      },
      {
        move       = "CR.MP",
        transition = T.LINK,
        note       = "Link 6f CR.MP cleanly out of ST.MP.",
      },
      {
        move       = "L.BURN",
        transition = T.CANCEL,
        note       = "Special cancel CR.MP into LK Burning Kick (236LK).",
      },
      {
        move       = "BK.PURSUIT",
        label      = "PP",
        transition = T.CANCEL,
        note       = "Press PP (or PP macro) on Burning Kick hit for Knuckled Pursuit.",
      },
    },
  }),

  schema.combo({
    id          = "viper_med_lp_thunder_sa3",
    name        = "Medium #3: ST.MP , CR.MP XX L.THUNDER > 6PP XX SA3",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.MEDIUM_STARTER,
    difficulty  = "Starter",
    meter_cost  = "1 Drive + 3 Super (4340 dmg)",
    description = "1-bar medium confirm into LP Thunder Dash > Tracer Combination with clean SA3 Hard Luck Rejector cancel (4340 dmg!).",
    steps = {
      {
        move = "ST.MP",
        note = "Starter ST.MP (+6 on hit).",
      },
      {
        move       = "CR.MP",
        transition = T.LINK,
        note       = "Link 6f CR.MP.",
      },
      {
        move       = "L.THUNDER",
        transition = T.CANCEL,
        note       = "Cancel CR.MP into LP Thunder Dash (214LP).",
      },
      {
        move       = "L.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Cancel LP Thunder Dash into 6PP Tracer Combination.",
      },
      {
        move       = "SA3",
        transition = T.SUPER_CANCEL,
        note       = "Cancel LP Tracer Combination hitstop directly into SA3 (214214K).",
      },
    },
  }),

  schema.combo({
    id          = "viper_med_2mk_low_confirm",
    name        = "Medium #4: CR.MK , ST.LK XX H.THUNDER > 6PP",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.MEDIUM_STARTER,
    difficulty  = "Starter",
    meter_cost  = "1 Drive Bar (1770 dmg)",
    description = "Low poke hit-confirm! CR.MK (+5 on hit) links into 5f ST.LK -> HP Thunder Dash > 6PP.",
    steps = {
      {
        move = "CR.MK",
        note = "Low poke starter (+5 on hit).",
      },
      {
        move       = "ST.LK",
        transition = T.LINK,
        note       = "Frame-1 buffered link into 5f ST.LK right as CR.MK recovers.",
      },
      {
        move       = "H.THUNDER",
        transition = T.CANCEL,
        note       = "Cancel ST.LK into HP Thunder Dash (214HP).",
      },
      {
        move       = "H.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Follow up on hit with 6PP Tracer Combination.",
      },
    },
  }),

  schema.combo({
    id          = "viper_med_od_seismo_hjc_5hk",
    name        = "Medium #5: ST.MP , CR.MP XX OD.SEISMO > HJC ~ j.M.BURN , ST.HK",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.MEDIUM_STARTER,
    difficulty  = "Advanced",
    meter_cost  = "3 Drive Bars (3090 dmg)",
    description = "Anywhere-on-screen OD Seismo HJC route! Trains OD Seismic Hammer -> High Jump Cancel -> low Air MK Burning Kick -> landing juggle link into ST.HK.",
    steps = {
      {
        move = "ST.MP",
        note = "Medium starter ST.MP (+6).",
      },
      {
        move       = "CR.MP",
        transition = T.LINK,
        note       = "Link CR.MP cleanly out of ST.MP.",
      },
      {
        move       = "OD.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel CR.MP into OD Seismic Hammer (623PP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 20,
        note         = "High Jump Cancel (2~9) immediately as OD Seismo launches!",
      },
      {
        move         = "j.M.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 8,
        window_end   = 12,
        note         = "Input Air MK Burning Kick (j.236MK) right after liftoff (f6+) — too early gives grounded 236MK!",
      },
      {
        move           = "ST.HK",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 7,
        note           = "Link ST.HK right as you finish landing recovery to juggle!",
      },
    },
  }),

  schema.combo({
    id          = "viper_med_od_seismo_hjc_sa1",
    name        = "Medium #6: ST.MP , CR.MP XX OD.SEISMO > HJC ~ j.H.BURN , SA1",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.MEDIUM_STARTER,
    difficulty  = "Intermediate",
    meter_cost  = "3 Drive + 1 Super (3750 dmg)",
    description = "Medium hit-confirm into OD Seismo HJC -> Air HK Burning Kick -> SA1 Limit Decoupler install to immediately start regenerating Drive meter!",
    steps = {
      {
        move = "ST.MP",
        note = "Starter ST.MP (+6).",
      },
      {
        move       = "CR.MP",
        transition = T.LINK,
        note       = "Link CR.MP.",
      },
      {
        move       = "OD.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel CR.MP into OD Seismic Hammer (623PP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 20,
        note         = "High Jump Cancel (2~9) on OD Seismo hit.",
      },
      {
        move         = "j.H.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "Input Air HK Burning Kick (j.236HK) once airborne (f6+).",
      },
      {
        move           = "SA1",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 8,
        note           = "Buffer SA1 (236236K) right as you land from j.236HK!",
      },
    },
  }),

  -- =========================================================================
  -- HEAVY STARTERS (SuperCombo: Heavy Starter — Signature Seismo HJC BnBs!)
  -- =========================================================================
  schema.combo({
    id          = "viper_heavy_seismo_hjc_bnb",
    name        = "Heavy #1: CR.HP XX L.SEISMO > HJC ~ j.H.BURN , H.THUNDER > 6PP",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.HEAVY_STARTER,
    difficulty  = "Intermediate",
    meter_cost  = "2 Drive Bars (3150 dmg)",
    description = "C. Viper's signature 2-bar Seismo HJC bread-and-butter! Trains Seismo -> High Jump Cancel -> Air HK Burning Kick -> landing juggle link into HP Thunder Dash > 6PP.",
    steps = {
      {
        move = "CR.HP",
        note = "Heavy starter CR.HP (9f).",
      },
      {
        move       = "L.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel CR.HP on hit into LP Seismic Hammer (623LP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 17,
        note         = "High Jump Cancel (2~9) right as LP Seismo launches (18f HJC window)!",
      },
      {
        move         = "j.H.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "Perform Air HK Burning Kick (j.236HK) right after liftoff (f6+).",
      },
      {
        move           = "H.THUNDER",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 8,
        note           = "Land and immediately juggle with HP Thunder Dash (214HP)!",
      },
      {
        move       = "H.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Finish with 6PP Tracer Combination for strong oki.",
      },
    },
  }),

  schema.combo({
    id          = "viper_heavy_seismo_hjc_safejump",
    name        = "Heavy #2: CR.HP XX L.SEISMO > HJC ~ j.MP XX j.M.BURN",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.HEAVY_STARTER,
    difficulty  = "Intermediate",
    meter_cost  = "1 Drive Bar (2610 dmg)",
    description = "1-bar safe jump setup route! Trains High Jump Cancel -> Air Normal (j.MP) -> Air Special Cancel (j.236MK).",
    steps = {
      {
        move = "CR.HP",
        note = "Heavy starter CR.HP.",
      },
      {
        move       = "L.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel CR.HP into LP Seismic Hammer (623LP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 17,
        note         = "High Jump Cancel (2~9) on LP Seismo hit.",
      },
      {
        move         = "j.MP",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 11,
        window_end   = 18,
        note         = "Hit juggled opponent with j.MP in the air.",
      },
      {
        move       = "j.M.BURN",
        transition = T.CANCEL,
        note       = "Air-special cancel j.MP on hit into Air MK Burning Kick (j.236MK).",
      },
    },
  }),

  schema.combo({
    id          = "viper_heavy_seismo_low_mk_sa3",
    name        = "Heavy #3: CR.HP XX L.SEISMO > HJC ~ j.M.BURN , M.THUNDER > 6PP XX SA3",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.HEAVY_STARTER,
    difficulty  = "Advanced",
    meter_cost  = "2 Drive + 3 Super (5210 dmg)",
    description = "Strict low Air MK Burning Kick timing! Too early during HJC prejump gives grounded 236MK; too late whiffs 214MP. Grants +9 dash oki or low-cost SA3 cashout.",
    steps = {
      {
        move = "CR.HP",
        note = "Heavy starter CR.HP.",
      },
      {
        move       = "L.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel CR.HP into LP Seismic Hammer (623LP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 17,
        note         = "High Jump Cancel (2~9) immediately on Seismo hit.",
      },
      {
        move         = "j.M.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 8,
        window_end   = 11,
        note         = "STRICT! Wait until airborne (f6) then hit j.236MK as low as possible (f6-11).",
      },
      {
        move           = "M.THUNDER",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 6,
        note           = "Land and immediately juggle with MP Thunder Dash (214MP).",
      },
      {
        move       = "M.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Cancel MP Thunder Dash into 6PP Tracer (OTG bounce).",
      },
      {
        move       = "SA3",
        transition = T.SUPER_CANCEL,
        note       = "Cancel bounced MP Tracer directly into SA3 (214214K)!",
      },
    },
  }),

  schema.combo({
    id          = "viper_heavy_seismo_hjc_sa1",
    name        = "Heavy #4: CR.HP XX L.SEISMO > HJC ~ j.H.BURN , SA1",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.HEAVY_STARTER,
    difficulty  = "Intermediate",
    meter_cost  = "2 Drive + 1 Super (3610 dmg)",
    description = "Core heavy starter into Seismo HJC -> Air HK Burning Kick -> SA1 Limit Decoupler install.",
    steps = {
      {
        move = "CR.HP",
        note = "Heavy starter CR.HP.",
      },
      {
        move       = "L.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel into LP Seismic Hammer (623LP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 17,
        note         = "High Jump Cancel (2~9) on Seismo hit.",
      },
      {
        move         = "j.H.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "Air HK Burning Kick (j.236HK) right after liftoff.",
      },
      {
        move           = "SA1",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 8,
        note           = "Link SA1 (236236K) immediately on landing.",
      },
    },
  }),

  schema.combo({
    id          = "viper_heavy_seismo_hjc_od_burn_sa3",
    name        = "Heavy #5: CR.HP XX L.SEISMO > HJC ~ j.H.BURN , OD.BURN XX SA3",
    character   = "c_viper",
    controls    = "Classic",
    category    = CAT.HEAVY_STARTER,
    difficulty  = "Intermediate",
    meter_cost  = "4 Drive + 3 Super (5270 dmg)",
    description = "Heavy Seismo HJC cashout route! Juggle landing into OD Burning Kick (236KK) XX SA3 Hard Luck Rejector.",
    steps = {
      {
        move = "CR.HP",
        note = "Heavy starter CR.HP.",
      },
      {
        move       = "L.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel into LP Seismic Hammer (623LP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 17,
        note         = "High Jump Cancel (2~9) on Seismo hit.",
      },
      {
        move         = "j.H.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "Air HK Burning Kick (j.236HK) right after liftoff.",
      },
      {
        move           = "OD.BURN",
        transition     = T.LINK,
        expected_hits  = 2,
        is_juggle_link = true,
        juggle_slack   = 8,
        note           = "Land and juggle with OD Burning Kick (236KK).",
      },
      {
        move       = "SA3",
        transition = T.SUPER_CANCEL,
        window_end = 18,
        note       = "Super cancel OD Burning Kick hit into SA3 (214214K)!",
      },
    },
  }),

  -- =========================================================================
  -- PUNISH COUNTER & GROUNDED PREJUMP HJC ROUTES (Auto-Sets Punish Counter!)
  -- =========================================================================
  schema.combo({
    id           = "viper_pc_5lp_5mk_grounded_hjc",
    name         = "Punish #1: ST.LP (PC) , ST.MK > HJC ~ L.THUNDER > 6PP",
    character    = "c_viper",
    controls     = "Classic",
    category     = CAT.PUNISH,
    difficulty   = "Intermediate",
    meter_cost   = "2 Drive Bars (Auto Punish Counter)",
    counter_mode = "punish",
    description  = "Master C. Viper's GROUNDED Prejump HJC Cancel! ST.MK is NOT special-cancelable — cancel ST.MK into HJC and cancel prejump frames 2-6 straight into grounded 214LP!",
    steps = {
      {
        move = "ST.LP",
        note = "Punish Counter ST.LP (+8 on PC -> links 8f ST.MK).",
      },
      {
        move       = "ST.MK",
        transition = T.LINK,
        note       = "Link 8f ST.MK cleanly on recovery end (4f buffer).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 8,
        window_end   = 14,
        note         = "High Jump Cancel ST.MK (2~8) on hit!",
      },
      {
        move         = "L.THUNDER",
        transition   = T.AIR_CANCEL,
        window_start = 1,
        sweet_spot   = 3,
        window_end   = 5,
        note         = "GROUNDED HJC CANCEL! Finish 214LP during HJC prejump frames 1-5 (before liftoff at f6)!",
      },
      {
        move       = "L.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Finish with 6PP Tracer Combination.",
      },
    },
  }),

  schema.combo({
    id           = "viper_pc_2lp_seismo_hjc_bnb",
    name         = "Punish #2: CR.LP (PC) , CR.HP XX L.SEISMO > HJC ~ j.H.BURN , H.THUNDER > 6PP",
    character    = "c_viper",
    controls     = "Classic",
    category     = CAT.PUNISH,
    difficulty   = "Intermediate",
    meter_cost   = "2 Drive Bars (2680 dmg, Auto Punish Counter)",
    counter_mode = "punish",
    description  = "Punish Counter 4f CR.LP (+9) opens up a link straight into 9f CR.HP for C. Viper's full Seismo HJC BnB!",
    steps = {
      {
        move = "CR.LP",
        note = "Punish Counter CR.LP (+9 -> links 9f CR.HP).",
      },
      {
        move       = "CR.HP",
        transition = T.LINK,
        note       = "Frame-1 buffered link into 9f CR.HP!",
      },
      {
        move       = "L.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel CR.HP into LP Seismic Hammer (623LP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 17,
        note         = "High Jump Cancel (2~9) on Seismo hit.",
      },
      {
        move         = "j.H.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "Air HK Burning Kick (j.236HK) right after liftoff.",
      },
      {
        move           = "H.THUNDER",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 8,
        note           = "Land and juggle with HP Thunder Dash (214HP).",
      },
      {
        move       = "H.TRACER",
        label      = "6PP",
        transition = T.CANCEL,
        note       = "Confirm 6PP Tracer Combination.",
      },
    },
  }),

  schema.combo({
    id           = "viper_pc_corner_triple_hjc_sa3",
    name         = "Punish #3 (Corner): ST.HK (PC) > HJC ~ j.HP , CR.HP XX OD.SEISMO > HJC ~ j.H.BURN , ST.HK > HJC ~ OD.BURN XX SA3",
    character    = "c_viper",
    controls     = "Classic",
    category     = CAT.PUNISH,
    difficulty   = "Advanced",
    meter_cost   = "6 Drive + 3 Super (6740 dmg, Auto Punish Counter)",
    counter_mode = "punish",
    description  = "All-in Corner Punish showcasing ALL THREE HJC skills: HJC ~ j.HP landing link, OD Seismo HJC ~ j.236HK juggle, and ST.HK > Grounded Prejump HJC ~ OD 236KK XX SA3!",
    steps = {
      {
        move = "ST.HK",
        note = "Corner Punish Counter ST.HK.",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "High Jump Cancel ST.HK on Punish Counter hit!",
      },
      {
        move         = "j.HP",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 14,
        window_end   = 22,
        note         = "Hit deep j.HP on the way down so CR.HP links cleanly on landing.",
      },
      {
        move           = "CR.HP",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 8,
        note           = "Land from j.HP and link CR.HP!",
      },
      {
        move       = "OD.SEISMO",
        transition = T.CANCEL,
        note       = "Cancel CR.HP into OD Seismic Hammer (623PP).",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 6,
        window_end   = 20,
        note         = "High Jump Cancel OD Seismo.",
      },
      {
        move         = "j.H.BURN",
        transition   = T.AIR_CANCEL,
        window_start = 6,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "Air HK Burning Kick (j.236HK) right after liftoff.",
      },
      {
        move           = "ST.HK",
        transition     = T.LINK,
        is_juggle_link = true,
        juggle_slack   = 7,
        note           = "Land and juggle with ST.HK!",
      },
      {
        move         = "HJC",
        transition   = T.JUMP_CANCEL,
        window_start = 0,
        sweet_spot   = 9,
        window_end   = 16,
        note         = "High Jump Cancel ST.HK (2~8) immediately on hit!",
      },
      {
        move          = "OD.BURN",
        transition    = T.AIR_CANCEL,
        expected_hits = 2,
        window_start  = 1,
        sweet_spot    = 3,
        window_end    = 5,
        note          = "GROUNDED PREJUMP HJC CANCEL! Input 236KK during frames 1-5 before liftoff at f6!",
      },
      {
        move       = "SA3",
        transition = T.SUPER_CANCEL,
        window_end = 18,
        note       = "Super cancel OD Burning Kick into SA3 (214214K) for 6740 dmg!",
      },
    },
  }),
}
