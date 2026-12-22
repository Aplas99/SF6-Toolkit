-- =============================================================================
-- sf6_toolkit/characters/c_viper/init.lua
-- Registers C. Viper (Classic) with the SF6Toolkit Combo Registry.
-- =============================================================================

local C        = require("sf6_toolkit.core.constants")
local registry = require("sf6_toolkit.combo.registry")
local moves    = require("sf6_toolkit.characters.c_viper.moves")
local combos   = require("sf6_toolkit.characters.c_viper.combos")

local M = {}

function M.register()
  registry.register_character({
    id           = "c_viper",
    name         = "C. Viper",
    fighter_id   = C.FIGHTER_ID.C_VIPER,
    controls     = "Classic",
    accent_color = C.COLORS.TEXT_VIPER,
    moves        = moves,
    combos       = combos,
  })
end

return M
