-- =============================================================================
-- sf6_toolkit/characters/ken/init.lua
-- Registers Ken Masters (Classic) with the SF6Toolkit Combo Registry.
-- =============================================================================

local C        = require("sf6_toolkit.core.constants")
local registry = require("sf6_toolkit.combo.registry")
local moves    = require("sf6_toolkit.characters.ken.moves")
local combos   = require("sf6_toolkit.characters.ken.combos")

local M = {}

function M.register()
  registry.register_character({
    id         = "ken",
    name       = "Ken",
    fighter_id = C.FIGHTER_ID.KEN,
    controls   = "Classic",
    moves      = moves,
    combos     = combos,
  })
end

return M
