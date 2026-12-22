-- =============================================================================
-- sf6_toolkit/combo/registry.lua
-- Central registry of characters, move catalogs, and combo routes.
-- Applies saved per-character calibrated Action IDs automatically.
-- =============================================================================

local config = require("sf6_toolkit.core.config")

local M = {}

local _characters = {}     -- [char_id] = { id, name, fighter_id, controls, moves, combos }
local _char_order = {}     -- ordered list of char_ids

function M.register_character(char_def)
  assert(type(char_def) == "table" and char_def.id, "Invalid character definition")
  local id = char_def.id

  if not _characters[id] then
    _char_order[#_char_order + 1] = id
  end

  -- Index moves by key
  local moves_by_key = {}
  local move_order = {}
  for _, mv in ipairs(char_def.moves or {}) do
    moves_by_key[mv.key] = mv
    move_order[#move_order + 1] = mv.key
  end

  -- Index combos by id
  local combos_by_id = {}
  local combo_list = {}
  for _, combo in ipairs(char_def.combos or {}) do
    combos_by_id[combo.id] = combo
    combo_list[#combo_list + 1] = combo
  end

  _characters[id] = {
    id           = id,
    name         = char_def.name or id,
    fighter_id   = char_def.fighter_id,
    controls     = char_def.controls or "Classic",
    accent_color = char_def.accent_color,
    moves        = moves_by_key,
    move_order   = move_order,
    combos       = combo_list,
    combos_by_id = combos_by_id,
  }

  -- Overlay any previously calibrated Action IDs saved on disk
  M.apply_saved_calibrations(id)
end

local function contains_id(list, target)
  if type(list) ~= "table" then return false end
  for _, v in ipairs(list) do
    if v == target then return true end
  end
  return false
end

function M.apply_saved_calibrations(char_id)
  local ch = _characters[char_id]
  if not ch then return end
  local saved = config.get_character_ids(char_id)
  if type(saved) ~= "table" then return end

  for move_key, id_list in pairs(saved) do
    local mv = ch.moves[move_key]
    if mv and type(id_list) == "table" and #id_list > 0 then
      local parsed = {}
      local all_in_defaults = (mv.default_calibrated == true) and (#(mv.default_ids or {}) > 0)
      for i, aid in ipairs(id_list) do
        local num = tonumber(aid)
        parsed[i] = num
        if all_in_defaults and not contains_id(mv.default_ids, num) then
          all_in_defaults = false
        end
      end

      -- If every saved ID is already a subset of verified multi-ID defaults
      -- (e.g. saved OD.SEISMO=[971] vs defaults={971,972,973}), preserve all
      -- sibling default IDs so variant inputs aren't dropped!
      if all_in_defaults and #mv.default_ids > #parsed then
        mv.action_ids = { table.unpack(mv.default_ids) }
      else
        mv.action_ids = parsed
      end
      mv.calibrated = true
    end
  end
end

function M.set_move_action_id(char_id, move_key, action_id, append)
  local ch = _characters[char_id]
  if not ch then return false end
  local mv = ch.moves[move_key]
  if not mv then return false end

  local aid = math.floor(tonumber(action_id) or -1)
  if aid < 0 then return false end

  if append then
    for _, existing in ipairs(mv.action_ids) do
      if existing == aid then
        mv.calibrated = true
        return true
      end
    end
    mv.action_ids[#mv.action_ids + 1] = aid
  else
    mv.action_ids = { aid }
  end
  mv.calibrated = true

  -- Persist to JSON
  local saved = config.get_character_ids(char_id)
  saved[move_key] = { table.unpack(mv.action_ids) }
  config.save_character_ids(char_id, saved)
  return true
end

function M.reset_character_calibrations(char_id)
  local ch = _characters[char_id]
  if not ch then return end
  for _, mv in pairs(ch.moves) do
    mv.action_ids = { table.unpack(mv.default_ids or {}) }
    mv.calibrated = (mv.default_calibrated == true)
  end
  config.save_character_ids(char_id, {})
end

function M.get_character(char_id)
  return _characters[char_id]
end

function M.get_character_by_fighter_id(fighter_id)
  if fighter_id == nil then return nil end
  for _, ch in pairs(_characters) do
    if ch.fighter_id == fighter_id then
      return ch
    end
  end
  return nil
end

function M.list_characters()
  local out = {}
  for i, id in ipairs(_char_order) do
    out[i] = _characters[id]
  end
  return out
end

function M.get_combo(char_id, combo_id)
  local ch = _characters[char_id]
  if not ch then return nil end
  return ch.combos_by_id[combo_id] or ch.combos[1]
end

function M.list_combos(char_id, category_filter)
  local ch = _characters[char_id]
  if not ch then return {} end
  if not category_filter or category_filter == "All" then
    return ch.combos
  end
  local out = {}
  for _, c in ipairs(ch.combos) do
    if c.category == category_filter then
      out[#out + 1] = c
    end
  end
  return out
end

--- Check if a live P1 ActionID matches a move definition.
function M.matches_move_id(mv, action_id)
  if not mv or not action_id or action_id < 0 then return false end
  for _, id in ipairs(mv.action_ids or {}) do
    if id == action_id then
      return true
    end
  end
  return false
end

--- Find a calibrated move matching a live ActionID (ignores uncalibrated placeholders).
function M.identify_calibrated_action_id(char_id, action_id)
  local ch = _characters[char_id]
  if not ch or not action_id or action_id < 0 then return nil end
  for _, key in ipairs(ch.move_order) do
    local mv = ch.moves[key]
    if mv and mv.calibrated and M.matches_move_id(mv, action_id) then
      return mv
    end
  end
  return nil
end

--- Find move key(s) matching a live ActionID for telemetry display.
--- Always prioritizes calibrated moves over uncalibrated placeholder IDs,
--- and falls back to default_ids so known variants still resolve cleanly.
function M.identify_action_id(char_id, action_id)
  local ch = _characters[char_id]
  if not ch or not action_id or action_id < 0 then return nil end
  local cal = M.identify_calibrated_action_id(char_id, action_id)
  if cal then return cal end
  for _, key in ipairs(ch.move_order) do
    local mv = ch.moves[key]
    if M.matches_move_id(mv, action_id) then
      return mv
    end
  end
  for _, key in ipairs(ch.move_order) do
    local mv = ch.moves[key]
    if mv and contains_id(mv.default_ids, action_id) then
      return mv
    end
  end
  return nil
end

return M
