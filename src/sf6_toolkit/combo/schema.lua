-- =============================================================================
-- sf6_toolkit/combo/schema.lua
-- Constructors and helpers for character moves, combo steps, and combo routes.
-- Provides clean scaffolding so adding new Ken routes or new characters is
-- declarative and consistent.
-- =============================================================================

local C = require("sf6_toolkit.core.constants")

local M = {}

--- Define a single character move (normal, target combo, special, DRC, super).
function M.move(def)
  assert(type(def) == "table", "move definition must be a table")
  assert(type(def.key) == "string" and #def.key > 0, "move.key is required")

  local ids = {}
  if type(def.action_ids) == "table" then
    for i, id in ipairs(def.action_ids) do
      ids[i] = id
    end
  end

  return {
    key             = def.key,
    name            = def.name or def.key,
    notation        = def.notation or def.key,
    category        = def.category or "normal",   -- normal | target_combo | special | drc | super
    startup         = def.startup or 5,
    action_ids         = ids,                     -- SF6 internal mActionId list (calibratable)
    default_ids        = { table.unpack(ids) },
    calibrated         = def.calibrated == true,
    default_calibrated = def.calibrated == true,
    expected_act_st = def.expected_act_st,        -- optional C.ACT_ST.* fallback hint
    input_buttons   = def.input_buttons or {},    -- list of C.KEY_FLAG.* bits for raw input tracking
    macro_key       = def.macro_key,              -- optional config macro key (e.g. "macro_parry_mask", "macro_kk_mask")
    requires_prev   = def.requires_prev,          -- optional move key that must precede/cancel into this move (e.g. "ST.MP" for Chin Buster)
    requires_cancel = def.requires_cancel == true or def.is_hjc == true, -- true if move must be learned by cancelling an attack (DRC, HJC)
    is_drc          = def.is_drc == true,
    is_hjc          = def.is_hjc == true,         -- true for High Jump Cancel (2~8 / 2~9), auto-detected via ACT_ST.JUMP
    is_aerial       = def.is_aerial == true,      -- true for jump normals & aerial specials (j.MP, j.HP, j.236MK/HK)
    is_non_hitting  = def.is_non_hitting == true or def.is_drc == true or def.is_hjc == true, -- movement/stance/jump moves that don't deal damage
    early_grounded_moves = def.early_grounded_moves, -- optional list of grounded move keys triggered if aerial input is too early during HJC prejump
    late_aerial_moves    = def.late_aerial_moves,    -- optional list of aerial move keys triggered if grounded prejump HJC input is too late (after liftoff)
    air_continuation_ids = def.air_continuation_ids, -- optional list of internal airborne ActionIDs that follow prejump (e.g. C. Viper HJC #1037 -> #1023)
    notes           = def.notes or "",
  }
end

--- Define a single step inside a combo route.
function M.step(def)
  assert(type(def) == "table", "step definition must be a table")
  assert(type(def.move) == "string" and #def.move > 0, "step.move is required")

  return {
    move          = def.move,
    transition    = def.transition or C.TRANSITION.CANCEL,
    label         = def.label,           -- optional display override (defaults to move.notation)
    window_start  = def.window_start,    -- optional override (frames from hit/actionable)
    window_end    = def.window_end,      -- optional override
    sweet_spot    = def.sweet_spot,      -- optional ideal beat frame offset
    expected_hits  = def.expected_hits or 1,
    is_juggle_link = def.is_juggle_link == true, -- true when linking into a juggled/airborne opponent (p2.damage_time may be 0)
    juggle_slack   = def.juggle_slack,           -- optional link slack (frames) for juggle links when p2.damage_time == 0
    note           = def.note or "",             -- short coaching tip shown on drop / practice
  }
end

--- Define a complete combo trial / training route.
function M.combo(def)
  assert(type(def) == "table", "combo definition must be a table")
  assert(type(def.id) == "string" and #def.id > 0, "combo.id is required")
  assert(type(def.steps) == "table" and #def.steps >= 2, "combo.steps must have at least 2 steps")

  local steps = {}
  for i, s in ipairs(def.steps) do
    local built = M.step(s)
    if i == 1 then
      built.transition = C.TRANSITION.START
    end
    steps[i] = built
  end

  local combo_obj = {
    id           = def.id,
    name         = def.name or def.id,
    character    = def.character or "ken",
    controls     = def.controls or "Classic",
    category     = def.category or C.CATEGORY.BNB,
    difficulty   = def.difficulty or "Starter", -- Starter | Intermediate | Advanced
    description  = def.description or "",
    meter_cost   = def.meter_cost or "Meterless",
    counter_mode = def.counter_mode,            -- optional: "normal" | "counter" | "punish" (nil = auto-detect)
    steps        = steps,
  }
  combo_obj.counter_mode = M.resolve_counter_mode(combo_obj)
  return combo_obj
end

--- Determine required Training Mode dummy Counter State for a combo.
--- Rule: if a combo uses a Run Stop (RUN -> STOP / STANCE_CANCEL) without a
--- preceding Drive Rush Cancel (DRC), it requires "punish" (Punish Counter).
function M.resolve_counter_mode(combo)
  if not combo then return "normal" end
  if combo.counter_mode == "punish" or combo.counter_mode == "counter" or combo.counter_mode == "normal" then
    return combo.counter_mode
  end

  local saw_drc = false
  local has_run_stop_without_drc = false

  for _, step in ipairs(combo.steps or {}) do
    if step.transition == C.TRANSITION.DRC or step.move == "DRC" then
      saw_drc = true
    elseif step.transition == C.TRANSITION.STANCE_CANCEL or step.move == "STOP" then
      if not saw_drc then
        has_run_stop_without_drc = true
      end
    end
  end

  return has_run_stop_without_drc and "punish" or "normal"
end

--- Build a compact human-readable notation string for a combo (e.g. "5MP > 5HP xx 623HP").
function M.format_notation(combo, moves_map)
  local parts = {}
  for i, s in ipairs(combo.steps) do
    local mv = moves_map and moves_map[s.move]
    local text = s.label or (mv and mv.notation) or s.move
    if i == 1 then
      parts[#parts + 1] = text
    else
      local conn = C.TRANSITION_CONNECTORS[s.transition] or ">"
      if conn == "," then
        parts[#parts + 1] = ", " .. text
      else
        parts[#parts + 1] = " " .. conn .. " " .. text
      end
    end
  end
  return table.concat(parts)
end

return M
