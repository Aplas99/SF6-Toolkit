-- =============================================================================
-- sf6_toolkit/ui/hud_overlay.lua
-- On-screen Training Mode HUD rendered via REFramework's immediate-mode draw.*
-- API. Features:
--   - Active combo header + success rate / streak
--   - Trial-style step pills (Done / Active / Dropped / Upcoming)
--   - Frame delta callout banner (ON BEAT / EARLY / LATE + drop reason)
--   - Rhythm-game style visual timing bar (-10f .. +10f) with dynamic valid
--     window, 4f buffer highlight, live sweeping playhead, landed pin, and
--     last-5 ghost markers
--   - Per-step frame delta breakdown strip
-- =============================================================================

local C       = require("sf6_toolkit.core.constants")
local config  = require("sf6_toolkit.core.config")
local tracker = require("sf6_toolkit.combo.tracker")

local M = {}

-- ---------------------------------------------------------------------------
-- Drawing Primitives (100% safe across REFramework versions)
-- ---------------------------------------------------------------------------

local function get_screen_size()
  if draw and draw.get_width and draw.get_height then
    local ok_w, w = pcall(draw.get_width)
    local ok_h, h = pcall(draw.get_height)
    if ok_w and ok_h and w and h and w > 0 and h > 0 then
      return w, h
    end
  end
  if imgui and imgui.get_display_size then
    local ok, sz = pcall(imgui.get_display_size)
    if ok and sz and sz.x and sz.y and sz.x > 0 then
      return sz.x, sz.y
    end
  end
  return 1920, 1080
end

local function rect_fill(x, y, w, h, col)
  if w <= 0 or h <= 0 then return end
  draw.filled_rect(math.floor(x), math.floor(y), math.floor(w), math.floor(h), col)
end

local function rect_border(x, y, w, h, thickness, col)
  thickness = thickness or 1
  rect_fill(x, y, w, thickness, col)                      -- top
  rect_fill(x, y + h - thickness, w, thickness, col)      -- bottom
  rect_fill(x, y, thickness, h, col)                      -- left
  rect_fill(x + w - thickness, y, thickness, h, col)      -- right
end

local function draw_text(text, x, y, col)
  if not text or #text == 0 then return end
  -- Subtle 1px drop shadow for readability over bright SF6 stages
  draw.text(text, math.floor(x) + 1, math.floor(y) + 1, C.rgba(0, 0, 0, 210))
  draw.text(text, math.floor(x), math.floor(y), col)
end

local function measure_text_width(text)
  if not text or #text == 0 then return 0 end
  if imgui and imgui.calc_text_size then
    local ok, sz = pcall(imgui.calc_text_size, text)
    if ok and sz then
      if type(sz) == "number" and sz > 0 then
        return sz
      elseif sz.x and type(sz.x) == "number" and sz.x > 0 then
        return sz.x
      end
    end
  end
  return #text * 7.5
end

local function word_wrap_px(text, max_px)
  if not text or #text == 0 then return {} end
  if measure_text_width(text) <= max_px then return { text } end
  local lines = {}
  local current = ""
  for word in text:gmatch("%S+") do
    local candidate = (#current == 0) and word or (current .. " " .. word)
    if #current == 0 or measure_text_width(candidate) <= max_px then
      current = candidate
    else
      lines[#lines + 1] = current
      current = word
    end
  end
  if #current > 0 then
    lines[#lines + 1] = current
  end
  return lines
end

local function word_wrap(text, max_chars)
  if not text or #text == 0 then return {} end
  max_chars = max_chars or 62
  if #text <= max_chars then return { text } end
  local lines = {}
  local rem = text
  while #rem > max_chars do
    local cut = max_chars
    while cut > 1 and rem:sub(cut, cut) ~= " " do
      cut = cut - 1
    end
    if cut <= 1 then cut = max_chars end
    lines[#lines + 1] = rem:sub(1, cut):match("^(.-)%s*$")
    rem = rem:sub(cut + 1):match("^%s*(.*)")
  end
  if #rem > 0 then
    lines[#lines + 1] = rem
  end
  return lines
end

local function grade_color(grade)
  if grade == C.GRADE.PERFECT then return C.COLORS.PERFECT end
  if grade == C.GRADE.GOOD_EARLY then return C.COLORS.GOOD end
  if grade == C.GRADE.GOOD_LATE then return C.COLORS.WARN end
  if grade == C.GRADE.DROP_EARLY then return C.COLORS.EARLY end
  if grade == C.GRADE.DROP_LATE then return C.COLORS.LATE end
  return C.COLORS.LATE
end

local function rel_to_x(rel, bar_x, bar_w)
  local span = C.TIMING_BAR_HALF_SPAN
  local norm = (rel + span) / (span * 2)
  if norm < 0 then norm = 0 end
  if norm > 1 then norm = 1 end
  return bar_x + norm * bar_w
end

-- ---------------------------------------------------------------------------
-- Rhythm-Game Style Visual Timing Bar
-- ---------------------------------------------------------------------------

local function draw_rhythm_bar(x, y, w, h, state, cfg)
  local res      = state.last_result
  local playhead = state.live_playhead
  local active_src = (cfg.show_playhead and playhead) or res

  -- Bar background
  rect_fill(x, y, w, h, C.COLORS.BG_BAR)

  -- Determine window zone geometry (defaults to a centered +/-3f band when idle)
  local win_start = (active_src and active_src.bar_win_start) or -3
  local win_end   = (active_src and active_src.bar_win_end) or 3
  local buf_start = active_src and active_src.bar_buf_start or nil

  local left_edge_x  = rel_to_x(buf_start or win_start, x, w)
  local win_start_x  = rel_to_x(win_start, x, w)
  local win_end_x    = rel_to_x(win_end, x, w)
  local right_edge_x = x + w

  -- 1. Early Zone (left of buffer/window)
  if left_edge_x > x then
    rect_fill(x, y + 2, left_edge_x - x, h - 4, C.COLORS.ZONE_EARLY)
  end

  -- 2. SF6 4-Frame Input Buffer Zone (for Links)
  if buf_start ~= nil and win_start_x > left_edge_x then
    rect_fill(left_edge_x, y + 2, win_start_x - left_edge_x, h - 4, C.COLORS.ZONE_BUFFER)
  end

  -- 3. Valid Hit / Cancel / Link Window (green band)
  local green_w = math.max(6, win_end_x - win_start_x)
  rect_fill(win_start_x, y + 2, green_w, h - 4, C.COLORS.ZONE_WINDOW)

  -- 4. Late Zone (right of window)
  if right_edge_x > (win_start_x + green_w) then
    rect_fill(win_start_x + green_w, y + 2, right_edge_x - (win_start_x + green_w), h - 4, C.COLORS.ZONE_LATE)
  end

  -- 5. Frame tick marks (-10, -5, 0, +5, +10)
  local ticks = { -10, -5, 0, 5, 10 }
  for _, t in ipairs(ticks) do
    local tx = rel_to_x(t, x, w)
    local is_zero = (t == 0)
    local tick_h = is_zero and h or 8
    local tick_y = is_zero and y or (y + h - tick_h)
    local col = is_zero and C.COLORS.BEAT_LINE or C.rgba(255, 255, 255, 90)
    rect_fill(tx - (is_zero and 1 or 0), tick_y, is_zero and 3 or 1, tick_h, col)
  end

  -- 6. Ghost markers (last 5 attempts on this transition)
  if cfg.show_ghost_markers and state.ghost_markers then
    for _, g_rel in ipairs(state.ghost_markers) do
      local gx = rel_to_x(g_rel, x, w)
      rect_fill(gx - 1, y + 5, 2, h - 10, C.COLORS.GHOST_MARKER)
    end
  end

  -- 7. Live sweeping playhead cursor while executing a transition
  if cfg.show_playhead and playhead and playhead.active then
    local px = rel_to_x(playhead.rel, x, w)
    rect_fill(px - 2, y - 3, 4, h + 6, C.COLORS.PLAYHEAD)
  end

  -- 8. Landed input marker pin + delta tag
  local show_result = res and (state.last_result_age <= (cfg.feedback_hold_sec or 3.0) or state.phase == tracker.PHASE.DROPPED)
  if show_result and res.marker_rel ~= nil then
    local mx = rel_to_x(res.marker_rel, x, w)
    local pin_col = grade_color(res.grade)
    -- Pin shaft
    rect_fill(mx - 2, y - 2, 4, h + 4, pin_col)
    -- Pin cap (circle or diamond cap)
    if draw.filled_circle then
      draw.filled_circle(math.floor(mx), math.floor(y + h / 2), 6, pin_col, 10)
      draw.filled_circle(math.floor(mx), math.floor(y + h / 2), 3, C.rgba(15, 18, 24, 255), 8)
    end
    -- Small delta tag right above pin
    if res.delta_label then
      local tag_x = math.max(x, math.min(x + w - 34, mx - 12))
      draw_text(res.delta_label, tag_x, y - 16, pin_col)
    end
  end

  -- Outer border
  rect_border(x, y, w, h, 1, C.COLORS.BORDER)

  -- Axis labels underneath bar
  draw_text("EARLY (-10f)", x, y + h + 4, C.COLORS.EARLY)
  draw_text("ON BEAT (0f)", x + (w / 2) - 42, y + h + 4, C.COLORS.TEXT_PRIMARY)
  draw_text("LATE (+10f)", x + w - 74, y + h + 4, C.COLORS.LATE)
end

-- ---------------------------------------------------------------------------
-- Trial-Style Step Pill Row
-- ---------------------------------------------------------------------------

local function measure_step_pills_height(max_w, state)
  local ch    = state.character
  local combo = state.combo
  if not ch or not combo then return 28 end

  local cur_x  = 0
  local cur_y  = 0
  local pill_h = 24
  for i, step in ipairs(combo.steps) do
    local mv = ch.moves[step.move]
    local label = step.label or (mv and mv.notation) or step.move
    local conn = (i > 1) and (C.TRANSITION_CONNECTORS[step.transition] or ">") or nil
    if conn then
      cur_x = cur_x + (#conn * 8) + 8
    end
    local pill_w = math.max(44, (#label * 9) + 18)
    if cur_x + pill_w > max_w then
      cur_x = 0
      cur_y = cur_y + pill_h + 6
    end
    cur_x = cur_x + pill_w + 4
  end
  return cur_y + pill_h
end

local function draw_step_pills(x, y, max_w, state)
  local ch    = state.character
  local combo = state.combo
  if not ch or not combo then return 0 end

  local cur_x = x
  local cur_y = y
  local pill_h = 24
  local phase  = state.phase
  local sidx   = state.step_idx
  local fidx   = state.failed_step

  for i, step in ipairs(combo.steps) do
    local mv = ch.moves[step.move]
    local label = step.label or (mv and mv.notation) or step.move
    local conn = (i > 1) and (C.TRANSITION_CONNECTORS[step.transition] or ">") or nil

    -- Connector glyph between steps
    if conn then
      local conn_w = (#conn * 8) + 8
      draw_text(conn, cur_x + 3, cur_y + 4, C.COLORS.TEXT_MUTED)
      cur_x = cur_x + conn_w
    end

    local pill_w = math.max(44, (#label * 9) + 18)
    if (cur_x - x) + pill_w > max_w then
      cur_x = x
      cur_y = cur_y + pill_h + 6
    end

    local bg = C.COLORS.STEP_IDLE_BG
    local border = C.COLORS.BORDER
    local txt_col = C.COLORS.TEXT_PRIMARY

    if phase == tracker.PHASE.COMPLETED then
      bg = C.COLORS.STEP_DONE_BG
      border = C.COLORS.PERFECT
    elseif phase == tracker.PHASE.DROPPED then
      if i < (fidx or 0) then
        bg = C.COLORS.STEP_DONE_BG
        border = C.COLORS.GOOD
      elseif i == fidx then
        bg = C.COLORS.STEP_DROP_BG
        border = C.COLORS.LATE
      end
    elseif phase == tracker.PHASE.IN_STEP or phase == tracker.PHASE.RECOVERY_GAP then
      if i < sidx then
        bg = C.COLORS.STEP_DONE_BG
        border = C.COLORS.GOOD
      elseif i == sidx then
        bg = C.COLORS.STEP_CURR_BG
        border = C.COLORS.BORDER_ACCENT
      end
    end

    rect_fill(cur_x, cur_y, pill_w, pill_h, bg)
    rect_border(cur_x, cur_y, pill_w, pill_h, 1, border)
    draw_text(label, cur_x + 9, cur_y + 4, txt_col)

    cur_x = cur_x + pill_w + 4
  end

  return (cur_y - y) + pill_h
end

-- ---------------------------------------------------------------------------
-- Main Render Callback (called every frame inside re.on_frame)
-- ---------------------------------------------------------------------------

function M.render(is_in_battle)
  if not draw then return end
  local cfg = config.get()
  if not cfg.hud_visible then return end
  if not is_in_battle then return end

  local state = tracker.get_state()
  local ch    = state.character
  local combo = state.combo
  if not ch or not combo then return end

  local sw, sh = get_screen_size()
  local pad   = 14
  local box_w = math.floor(cfg.hud_width or 540)
  local px    = math.floor((cfg.hud_x or 0.24) * sw)
  local py    = math.floor((cfg.hud_y or 0.08) * sh)
  local inner_w = box_w - (pad * 2)

  -- Determine callout headline & detail text
  local function step_display_name(step)
    if not step then return "" end
    local mv = ch.moves[step.move]
    return step.label or (mv and mv.notation) or step.move
  end

  local headline = "READY — Perform " .. step_display_name(combo.steps[1]) .. " to begin"
  local headline_col = C.COLORS.TEXT_GOLD
  local detail = combo.description or ""
  local show_result = state.last_result
    and (state.last_result_age <= (cfg.feedback_hold_sec or 3.0) or state.phase == tracker.PHASE.DROPPED)

  if state.learn_macro_key then
    headline = "BINDING MACRO: " .. tostring(state.learn_macro_lbl or state.learn_macro_key)
    headline_col = C.COLORS.WARN
    detail = state.learn_status or "Press your macro button once in Training Mode."
  elseif state.learn_move_key then
    local learn_mv = ch.moves[state.learn_move_key]
    local learn_label = (learn_mv and learn_mv.notation) or tostring(state.learn_move_key)
    headline = "CALIBRATING: " .. learn_label
    headline_col = C.COLORS.WARN
    detail = state.learn_status or "Perform this move once in Training Mode to bind its SF6 ActionID."
  elseif state.phase == tracker.PHASE.COMPLETED and state.last_result_age <= (cfg.feedback_hold_sec or 3.0) then
    local last_delta = state.last_result and (" | Last step: " .. state.last_result.headline) or ""
    headline = "COMBO COMPLETE!" .. last_delta
    headline_col = C.COLORS.PERFECT
    detail = state.last_result and state.last_result.detail or "Clean execution!"
  elseif show_result then
    headline = state.last_result.headline
    headline_col = grade_color(state.last_result.grade)
    detail = state.last_result.detail or ""
  elseif state.phase == tracker.PHASE.IN_STEP or state.phase == tracker.PHASE.RECOVERY_GAP then
    local next_s = combo.steps[state.step_idx + 1]
    if next_s then
      local tlabel = C.TRANSITION_LABELS[next_s.transition] or "Next"
      headline = string.format("NEXT: %s (%s)", step_display_name(next_s), tlabel)
      headline_col = C.COLORS.WARN
      detail = next_s.note or ""
    end
  end

  local detail_lines = word_wrap(detail, math.floor(inner_w / 7.5))
  if #detail_lines > 2 then
    detail_lines = { detail_lines[1], detail_lines[2] }
  end

  -- Check if any step in this combo still needs Step 1 calibration
  local uncalibrated_count = 0
  for _, s in ipairs(combo.steps) do
    local mv = ch.moves[s.move]
    if mv and not mv.calibrated then
      uncalibrated_count = uncalibrated_count + 1
    end
  end

  -- Build per-step delta footer string
  local history_line = ""
  if cfg.show_step_history and state.attempt_deltas and #state.attempt_deltas > 0 then
    local parts = {}
    for _, item in ipairs(state.attempt_deltas) do
      parts[#parts + 1] = string.format("%s->%s: %s", item.from_name, item.to_name, item.delta_label)
    end
    history_line = table.concat(parts, "  |  ")
  end

  -- Build header layout (separate meta/stats row from move/combo title so they never overlap)
  local stats = state.stats
  local rate = stats.attempts > 0 and math.floor((stats.completed / stats.attempts) * 100) or 0
  local header_brand = string.format("SF6TOOLKIT  |  %s [%s]", ch.name:upper(), ch.controls)
  local right_stat   = string.format("%d/%d (%d%%)  Streak: %d", stats.completed, stats.attempts, rate, stats.streak)
  local combo_title  = combo.name or ""

  local header_line_h = 18
  local header_gap_px = 20
  local brand_w       = measure_text_width(header_brand)
  local stat_w        = measure_text_width(right_stat)
  local stats_same_row = (brand_w + header_gap_px + stat_w) <= inner_w

  local title_lines = word_wrap_px(combo_title, inner_w)
  if #title_lines > 2 then
    local second = title_lines[2]
    while #second > 3 and measure_text_width(second .. "...") > inner_w do
      second = second:sub(1, #second - 1)
    end
    title_lines = { title_lines[1], second .. "..." }
  end

  local meta_rows = stats_same_row and 1 or 2
  local header_h  = (meta_rows * header_line_h) + (#title_lines > 0 and (4 + #title_lines * header_line_h) or 0)

  -- Compute total panel height cleanly (supports multi-row header & step pills for long routes)
  local pills_h    = math.max(28, measure_step_pills_height(inner_w, state))
  local banner_h   = 24 + (#detail_lines * 18)
  local bar_area_h = 18 + 34 + 20 -- top tag margin + bar height + axis labels
  local footer_h   = (#history_line > 0 and 22 or 0) + (uncalibrated_count > 0 and 20 or 0)
  local box_h      = pad + header_h + 8 + pills_h + 10 + banner_h + 12 + bar_area_h + footer_h + pad

  -- Clamp panel inside screen bounds
  px = math.max(8, math.min(sw - box_w - 8, px))
  py = math.max(8, math.min(sh - box_h - 8, py))

  -- Panel backdrop & accent border
  rect_fill(px, py, box_w, box_h, C.COLORS.BG_MAIN)
  rect_border(px, py, box_w, box_h, 1, C.COLORS.BORDER)
  -- Top accent bar (per-character theme accent)
  rect_fill(px, py, box_w, 3, ch.accent_color or C.COLORS.TEXT_KEN)

  local cy = py + pad

  -- 1. Header Strip (Row 1: toolkit/character + right-aligned stats/streak; Row 2+: combo/move title)
  if stats_same_row then
    local stat_x = math.max(px + pad + brand_w + header_gap_px, px + box_w - pad - stat_w)
    draw_text(header_brand, px + pad, cy, C.COLORS.TEXT_MUTED)
    draw_text(right_stat, stat_x, cy, C.COLORS.TEXT_MUTED)
    cy = cy + header_line_h
  else
    draw_text(header_brand, px + pad, cy, C.COLORS.TEXT_MUTED)
    cy = cy + header_line_h
    draw_text(right_stat, px + pad, cy, C.COLORS.TEXT_MUTED)
    cy = cy + header_line_h
  end

  if #title_lines > 0 then
    cy = cy + 4
    for _, tline in ipairs(title_lines) do
      draw_text(tline, px + pad, cy, C.COLORS.TEXT_GOLD)
      cy = cy + header_line_h
    end
  end
  cy = cy + 6

  -- 2. Combo Step Pills
  local actual_pills_h = draw_step_pills(px + pad, cy, inner_w, state)
  cy = cy + math.max(pills_h, actual_pills_h) + 10

  -- 3. Frame Delta Callout Banner
  rect_fill(px + pad, cy, inner_w, banner_h + 4, C.rgba(255, 255, 255, 12))
  rect_fill(px + pad, cy, 4, banner_h + 4, headline_col)
  draw_text(headline, px + pad + 12, cy + 4, headline_col)
  for idx, line in ipairs(detail_lines) do
    draw_text(line, px + pad + 12, cy + 24 + (idx - 1) * 17, C.COLORS.TEXT_PRIMARY)
  end
  cy = cy + banner_h + 18

  -- 4. Rhythm-Game Timing Bar
  draw_rhythm_bar(px + pad, cy + 12, inner_w, 34, state, cfg)
  cy = cy + bar_area_h + 4

  -- 5. Per-step delta breakdown footer
  if #history_line > 0 then
    draw_text("Attempt: " .. history_line, px + pad, cy, C.COLORS.TEXT_MUTED)
    cy = cy + 20
  end

  -- 6. Calibration hint if Step 1 moves still need verification
  if uncalibrated_count > 0 then
    draw_text("Tip: Open REFramework (Insert) -> SF6Toolkit -> STEP 1: Setup & Calibration", px + pad, cy, C.COLORS.WARN)
  end
end

return M
