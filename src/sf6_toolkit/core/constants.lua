-- =============================================================================
-- sf6_toolkit/core/constants.lua
-- Core SF6 constants, verified internal enums (from Enums_Internal.hpp),
-- transition types, timing grades, and color palette.
-- =============================================================================

local M = {}

M.VERSION = "0.1.0"
M.TOOLKIT_NAME = "SF6Toolkit"

-- ---------------------------------------------------------------------------
-- SF6 Internal Fighter IDs (verified from app.training.TrainingData)
-- ---------------------------------------------------------------------------
M.FIGHTER_ID = {
  RYU      = 1,
  LUKE     = 2,
  KIMBERLY = 3,
  CHUN_LI  = 4,
  MANON    = 5,
  ZANGIEF  = 6,
  JP       = 7,
  DHALSIM  = 8,
  CAMMY    = 9,
  KEN      = 10,
  DEE_JAY  = 11,
  LILY     = 12,
  AKI      = 13,
  RASHID   = 14,
  BLANKA   = 15,
  JURI     = 16,
  MARISA   = 17,
  GUILE    = 18,
  ED       = 19,
  E_HONDA  = 20,
  JAMIE    = 21,
  AKUMA    = 22,
  SAGAT    = 25,
  M_BISON  = 26,
  TERRY    = 27,
  MAI      = 28,
  ELENA    = 29,
  C_VIPER  = 30,
  ALEX     = 31,
  INGRID   = 32,
}

-- ---------------------------------------------------------------------------
-- SF6 Action States (nBattle::ACT_ST::ID from Enums_Internal.hpp)
-- ---------------------------------------------------------------------------
M.ACT_ST = {
  NONE       = -1,
  FOOTWORK   = 0,
  SIT        = 1,
  WIN        = 2,
  SITD       = 3,
  STAND      = 4,
  STAND_TURN = 5,
  SIT_TURN   = 6,
  WALK       = 8,
  DUCK_WALK  = 9,
  DASH       = 10,
  KDASH      = 12,
  ATCK_LAND  = 13,
  JUMP       = 14,
  JUMP_NORM  = 15,
  JUMP_LAND  = 16,
  DEF        = 27,
  JDEF       = 28,
  ATCK       = 29,
  SPECIAL    = 30,
  SUPER      = 31,
  DAMAGE     = 32,
  SLEEP      = 34,
  GETUP      = 35,
  UKEMI      = 36,
  CATCH      = 37,
  HOLD       = 38,
  PARRY      = 39,
}

M.ACT_ST_NAMES = {}
for name, id in pairs(M.ACT_ST) do
  M.ACT_ST_NAMES[id] = name
end

-- ---------------------------------------------------------------------------
-- SF6 Live Battle Engine Input Bitmask (cPlayer.pl_input_now / pl_input_new)
-- Hardware-agnostic: SF6 maps Haute42 leverless, XInput, DInput, PS4/PS5,
-- fightsticks, and keyboard into this exact battle bitmask before simulation.
-- ---------------------------------------------------------------------------
M.KEY_FLAG = {
  NONE        = 0,
  LEVER_UP    = 0x001, -- 1
  LEVER_DOWN  = 0x002, -- 2
  LEVER_LEFT  = 0x004, -- 4
  LEVER_RIGHT = 0x008, -- 8
  LP          = 0x010, -- 16
  MP          = 0x020, -- 32
  HP          = 0x040, -- 64
  LK          = 0x080, -- 128
  MK          = 0x100, -- 256
  HK          = 0x200, -- 512
}

M.ALL_ATTACK_BUTTONS = M.KEY_FLAG.LP
  | M.KEY_FLAG.MP
  | M.KEY_FLAG.HP
  | M.KEY_FLAG.LK
  | M.KEY_FLAG.MK
  | M.KEY_FLAG.HK

M.DIRECTION_NAMES = {
  { bit = M.KEY_FLAG.LEVER_UP,    label = "U" },
  { bit = M.KEY_FLAG.LEVER_DOWN,  label = "D" },
  { bit = M.KEY_FLAG.LEVER_LEFT,  label = "L" },
  { bit = M.KEY_FLAG.LEVER_RIGHT, label = "R" },
}

M.BUTTON_NAMES = {
  { bit = M.KEY_FLAG.LP, label = "LP" },
  { bit = M.KEY_FLAG.MP, label = "MP" },
  { bit = M.KEY_FLAG.HP, label = "HP" },
  { bit = M.KEY_FLAG.LK, label = "LK" },
  { bit = M.KEY_FLAG.MK, label = "MK" },
  { bit = M.KEY_FLAG.HK, label = "HK" },
}

-- ---------------------------------------------------------------------------
-- SF6 Mechanics Constants
-- ---------------------------------------------------------------------------
M.INPUT_BUFFER_FRAMES = 4       -- SF6's universal 4-frame input buffer for links/reversals
M.TIMING_BAR_HALF_SPAN = 10     -- Rhythm bar spans -10f (EARLY) to +10f (LATE)
M.DRIVE_GAUGE_MAX = 60000       -- 6 Drive bars (10000 per bar)
M.DRC_COST = 30000              -- Drive Rush Cancel costs 3 Drive bars
M.HJC_COST = 10000              -- C. Viper High Jump Cancel costs 1 Drive bar (0 during SA1)

-- ---------------------------------------------------------------------------
-- Combo Transition Types
-- ---------------------------------------------------------------------------
M.TRANSITION = {
  START         = "start",         -- First move of the combo
  LINK          = "link",          -- Wait for recovery end (4f buffer + hitstun slack)
  CHAIN         = "chain",         -- Light normal chain cancel (e.g. 2LK ~ 2LP ~ 5LP)
  TARGET_COMBO  = "target_combo",  -- Target combo cancel window during hit/active/early recovery
  CANCEL        = "cancel",        -- Special cancel window on hit
  STANCE_CANCEL = "stance_cancel", -- Non-hitting stance/movement cancel (e.g. RUN > STOP)
  JUMP_CANCEL   = "jump_cancel",   -- High Jump Cancel on hit (e.g. C. Viper 2~8 / 2~9)
  AIR_CANCEL    = "air_cancel",    -- Follow-up out of High Jump (prejump special or instant aerial)
  DRC           = "drc",           -- Drive Rush Cancel on hit (MP+MK / 66)
  SUPER_CANCEL  = "super_cancel",  -- Super Art cancel on hit from normal or special
}

M.TRANSITION_LABELS = {
  start         = "Starter",
  link          = "Link",
  chain         = "Light Chain",
  target_combo  = "Target Combo",
  cancel        = "Special Cancel",
  stance_cancel = "Run Stop Cancel",
  jump_cancel   = "High Jump Cancel",
  air_cancel    = "HJC Follow-up",
  drc           = "Drive Rush Cancel",
  super_cancel  = "Super Cancel",
}

M.TRANSITION_CONNECTORS = {
  start         = "",
  link          = ",",
  chain         = "~",
  target_combo  = ">",
  cancel        = "XX",
  stance_cancel = ">",
  jump_cancel   = ">",
  air_cancel    = "~",
  drc           = "XX",
  super_cancel  = "XX",
}

-- ---------------------------------------------------------------------------
-- Combo Categories (Scaffolding for full character combo packs)
-- ---------------------------------------------------------------------------
M.CATEGORY = {
  BNB            = "Core BnB",
  LIGHT_STARTER  = "Light Starter",
  MEDIUM_STARTER = "Medium Starter",
  HEAVY_STARTER  = "Heavy Starter",
  PUNISH         = "Punish Counter",
  HJC            = "High Jump Cancel",
  RUN_STOP       = "Run Stop",
  LINK           = "Links",
  TARGET_COMBO   = "Target Combos",
  JINRAI         = "Jinrai Routes",
  DRC            = "Drive Rush Cancel",
  SUPER          = "Super Cancels",
  CORNER         = "Corner Routes",
}

-- ---------------------------------------------------------------------------
-- Timing Judgment Grades
-- ---------------------------------------------------------------------------
M.GRADE = {
  PERFECT     = "PERFECT",     -- On beat (0f or dead-center sweet spot)
  GOOD_EARLY  = "GOOD_EARLY",  -- Connected, slightly early side of window
  GOOD_LATE   = "GOOD_LATE",   -- Connected, slightly late side of window
  DROP_EARLY  = "DROP_EARLY",  -- Dropped: pressed too early
  DROP_LATE   = "DROP_LATE",   -- Dropped: pressed too late
  DROP_OTHER  = "DROP_OTHER",  -- Dropped: wrong move, blocked, whiffed, or timeout
}

-- ---------------------------------------------------------------------------
-- Color Helpers (ABGR packed uint32 for REFramework draw.* API)
-- ---------------------------------------------------------------------------
function M.rgba(r, g, b, a)
  a = a or 255
  return (r & 0xFF) | ((g & 0xFF) << 8) | ((b & 0xFF) << 16) | ((a & 0xFF) << 24)
end

M.COLORS = {
  -- Panel chrome
  BG_MAIN       = M.rgba(12,  14,  20,  218),
  BG_BAR        = M.rgba(22,  26,  36,  235),
  BORDER        = M.rgba(85,  105, 145, 220),
  BORDER_ACCENT = M.rgba(255, 165, 50,  240),

  -- Text
  TEXT_PRIMARY  = M.rgba(242, 245, 250, 255),
  TEXT_MUTED    = M.rgba(165, 175, 195, 235),
  TEXT_GOLD     = M.rgba(255, 205, 70,  255),
  TEXT_KEN      = M.rgba(255, 95,  65,  255),
  TEXT_VIPER    = M.rgba(75,  205, 255, 255), -- Electric cyan-blue accent for C. Viper

  -- Timing grades
  PERFECT       = M.rgba(60,  245, 220, 255), -- Bright cyan-mint
  GOOD          = M.rgba(90,  235, 120, 255), -- Bright green
  WARN          = M.rgba(255, 195, 60,  255), -- Warm gold/amber
  EARLY         = M.rgba(255, 145, 45,  255), -- Orange
  LATE          = M.rgba(255, 75,  85,  255), -- Coral red

  -- Rhythm bar zones
  ZONE_EARLY    = M.rgba(180, 85,  25,  110),
  ZONE_BUFFER   = M.rgba(55,  165, 190, 130), -- SF6 4f buffer zone
  ZONE_WINDOW   = M.rgba(45,  195, 95,  155), -- Valid hit/cancel/link zone
  ZONE_LATE     = M.rgba(190, 40,  55,  110),
  BEAT_LINE     = M.rgba(255, 255, 255, 245),
  PLAYHEAD      = M.rgba(255, 230, 95,  255),
  GHOST_MARKER  = M.rgba(220, 230, 255, 115),

  -- Step pills
  STEP_DONE_BG  = M.rgba(30,  115, 65,  220),
  STEP_CURR_BG  = M.rgba(190, 120, 25,  235),
  STEP_DROP_BG  = M.rgba(165, 35,  45,  235),
  STEP_IDLE_BG  = M.rgba(36,  42,  56,  210),
}

return M
