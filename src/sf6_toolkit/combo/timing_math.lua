-- =============================================================================
-- sf6_toolkit/combo/timing_math.lua
-- Pure, deterministic frame-timing evaluator for Street Fighter 6 combos.
-- Supports Links (4f buffer + live hitstun slack), Target Combos, Special
-- Cancels, Drive Rush Cancels (DRC), and Super Cancels.
--
-- Convention:
--   delta < 0  => EARLY (pressed before the ideal beat)
--   delta == 0 => ON BEAT (PERFECT)
--   delta > 0  => LATE  (pressed after the ideal beat)
-- =============================================================================

local C = require("sf6_toolkit.core.constants")

local M = {}

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function fmt_signed_frames(f)
  local n = math.floor(f + (f >= 0 and 0.5 or -0.5))
  if n > 0 then return string.format("+%df", n) end
  if n < 0 then return string.format("%df", n) end
  return "0f"
end

-- ---------------------------------------------------------------------------
-- Default Cancel Window Geometry
-- Computes [win_start, win_end] and ideal sweet_spot relative to hit frame (0).
-- ---------------------------------------------------------------------------

function M.compute_cancel_window(transition, hitstop_total, step)
  if transition == C.TRANSITION.STANCE_CANCEL then
    -- Non-hitting stance/movement cancel (e.g. Ken Quick Dash RUN -> Emergency STOP):
    -- Optimal timing is as early as the stop cancel opens (typically frame ~10-12 of RUN)
    -- so maximum hitstun remains for the post-STOP link!
    local win_start  = (step and step.window_start) or 10
    local win_end    = (step and step.window_end) or 15
    local sweet_spot = (step and step.sweet_spot) or (win_start + 1)
    sweet_spot = clamp(sweet_spot, win_start, win_end)
    return {
      win_start     = win_start,
      win_end       = win_end,
      sweet_spot    = sweet_spot,
      bar_win_start = win_start - sweet_spot,
      bar_win_end   = win_end - sweet_spot,
      bar_buf_start = nil,
    }
  end

  if transition == C.TRANSITION.AIR_CANCEL then
    -- Follow-up out of High Jump Cancel (C. Viper 2~8 / 2~9):
    -- Measured in frames from High Jump start (frames 1-6 = prejump, frame 7+ = airborne).
    -- Grounded prejump cancels override window_start=1, sweet_spot=3, window_end=6.
    -- Aerial follow-ups default to window_start=7, sweet_spot=9, window_end=15.
    local win_start  = (step and step.window_start) or 7
    local win_end    = (step and step.window_end) or 15
    local sweet_spot = (step and step.sweet_spot) or math.min(win_end, win_start + 2)
    sweet_spot = clamp(sweet_spot, win_start, win_end)
    return {
      win_start     = win_start,
      win_end       = win_end,
      sweet_spot    = sweet_spot,
      bar_win_start = win_start - sweet_spot,
      bar_win_end   = win_end - sweet_spot,
      bar_buf_start = nil,
    }
  end

  local hs = math.max(0, math.floor(hitstop_total or 10))
  local win_start = (step and step.window_start) or 0
  local win_end = step and step.window_end

  if not win_end then
    if transition == C.TRANSITION.TARGET_COMBO or transition == C.TRANSITION.CHAIN then
      win_end = hs + 7
    elseif transition == C.TRANSITION.JUMP_CANCEL then
      win_end = hs + 6
    elseif transition == C.TRANSITION.DRC then
      win_end = hs + 5
    elseif transition == C.TRANSITION.SUPER_CANCEL then
      win_end = hs + 6
    else
      -- Standard special cancel window spans hitstop + a small post-hitstop buffer
      win_end = hs + 4
    end
  end

  -- Ideal sweet spot: right around the end of hitstop so the cancel executes crisply
  -- without risking dropping early or running out of cancel frames.
  local sweet_spot = (step and step.sweet_spot)
  if sweet_spot == nil then
    if hs >= 4 then
      sweet_spot = math.max(win_start + 1, hs - 1)
    else
      sweet_spot = math.floor((win_start + win_end) / 2)
    end
  end

  sweet_spot = clamp(sweet_spot, win_start, win_end)

  return {
    win_start  = win_start,
    win_end    = win_end,
    sweet_spot = sweet_spot,
    -- Coordinates relative to 0f sweet spot (for rhythm bar rendering)
    bar_win_start = win_start - sweet_spot,
    bar_win_end   = win_end - sweet_spot,
    bar_buf_start = nil,
  }
end

-- ---------------------------------------------------------------------------
-- Cancel-Family Evaluation (Target Combo, Special Cancel, DRC, Super Cancel)
-- ---------------------------------------------------------------------------

function M.evaluate_cancel_hit(opts)
  local transition    = opts.transition or C.TRANSITION.CANCEL
  local elapsed       = math.floor(opts.elapsed_since_hit or 0)
  local hitstop_total = math.floor(opts.hitstop_total or 10)
  local step          = opts.step
  local from_name     = opts.from_name or "Move A"
  local to_name       = opts.to_name or "Move B"

  local geom = M.compute_cancel_window(transition, hitstop_total, step)
  local delta = elapsed - geom.sweet_spot

  local grade, headline, detail
  local tlabel = C.TRANSITION_LABELS[transition] or "Cancel"

  if math.abs(delta) <= 1 then
    grade = C.GRADE.PERFECT
    headline = string.format("ON BEAT! (%s)", fmt_signed_frames(delta))
    detail = string.format("%s -> %s: Clean %s right on the beat", from_name, to_name, tlabel)
  elseif delta < -1 then
    grade = C.GRADE.GOOD_EARLY
    headline = string.format("HIT (%s EARLY)", fmt_signed_frames(delta))
    detail = string.format("%s -> %s: %s connected on the early side", from_name, to_name, tlabel)
  elseif transition == C.TRANSITION.STANCE_CANCEL and elapsed > geom.win_end then
    -- Stance cancel (e.g. RUN -> STOP) still fired, but ran past optimal window -> eats hitstun!
    grade = C.GRADE.GOOD_LATE
    headline = string.format("SLOW STOP (%s LATE)", fmt_signed_frames(delta))
    detail = string.format("%s -> %s: Ran %df past optimal stop — tighter link ahead!", from_name, to_name, elapsed - geom.win_end)
  elseif transition == C.TRANSITION.AIR_CANCEL and elapsed > geom.win_end then
    -- Aerial follow-up out of High Jump fired late (high in the air) -> tighter juggle ahead!
    grade = C.GRADE.GOOD_LATE
    headline = string.format("LATE AIR (%s LATE)", fmt_signed_frames(delta))
    detail = string.format("%s -> %s: %df past ideal High Jump window — input earlier for lower juggle!", from_name, to_name, elapsed - geom.win_end)
  else
    grade = C.GRADE.GOOD_LATE
    local margin_left = math.max(0, geom.win_end - elapsed)
    headline = string.format("HIT (%s LATE)", fmt_signed_frames(delta))
    detail = string.format("%s -> %s: %s connected (%df before window closed)", from_name, to_name, tlabel, margin_left)
  end

  return {
    connected        = true,
    grade            = grade,
    delta            = delta,
    delta_label      = fmt_signed_frames(delta),
    headline         = headline,
    detail           = detail,
    transition       = transition,
    from_name         = from_name,
    to_name           = to_name,
    actual_move_label = opts.actual_move_label,
    actual_action_id  = opts.actual_action_id,
    bar_win_start     = geom.bar_win_start,
    bar_win_end      = geom.bar_win_end,
    bar_buf_start    = nil,
    marker_rel       = clamp(delta, -C.TIMING_BAR_HALF_SPAN, C.TIMING_BAR_HALF_SPAN),
    window_width     = math.max(1, geom.win_end - geom.win_start + 1),
  }
end

function M.evaluate_cancel_drop(opts)
  local transition    = opts.transition or C.TRANSITION.CANCEL
  local hitstop_total = math.floor(opts.hitstop_total or 10)
  local step          = opts.step
  local from_name     = opts.from_name or "Move A"
  local to_name       = opts.to_name or "Move B"
  local reason        = opts.reason or "timeout" -- early_press | late_press | late_action | blocked | whiffed | wrong_move | timeout
  local elapsed       = opts.elapsed_since_hit   -- may be nil if never pressed
  local note          = (step and step.note) or ""

  local geom = M.compute_cancel_window(transition, hitstop_total, step)
  local tlabel = C.TRANSITION_LABELS[transition] or "Cancel"

  local grade, delta, headline, detail

  if reason == "early_grounded" and elapsed ~= nil then
    local frames_early = geom.win_start - elapsed
    if frames_early < 1 then frames_early = 1 end
    delta = -(frames_early) + geom.bar_win_start
    grade = C.GRADE.DROP_EARLY
    headline = string.format("-%df EARLY (GROUNDED!)", frames_early)
    local got = opts.actual_move_label or "grounded move"
    detail = string.format("%s -> %s: Came out grounded (%s) during HJC prejump — wait %df until airborne!", from_name, to_name, got, frames_early)
  elseif reason == "late_airborne" and elapsed ~= nil then
    local frames_late = elapsed - geom.win_end
    if frames_late < 1 then frames_late = 1 end
    delta = geom.bar_win_end + frames_late
    grade = C.GRADE.DROP_LATE
    headline = string.format("+%df LATE (AIRBORNE!)", frames_late)
    local got = opts.actual_move_label or "aerial move"
    detail = string.format("%s -> %s: Left ground before prejump cancel (%s) — cancel during 2-6f prejump!", from_name, to_name, got)
  elseif reason == "early_press" and elapsed ~= nil then
    local frames_early = geom.win_start - elapsed
    if frames_early < 1 then frames_early = 1 end
    delta = -(frames_early) + geom.bar_win_start
    grade = C.GRADE.DROP_EARLY
    headline = string.format("-%df EARLY (DROPPED)", frames_early)
    detail = string.format("%s -> %s: Pressed before %s hit/window", from_name, to_name, from_name)
  elseif (reason == "late_press" or reason == "late_action") and elapsed ~= nil then
    local frames_late = elapsed - geom.win_end
    if frames_late < 1 then frames_late = 1 end
    delta = geom.bar_win_end + frames_late
    grade = C.GRADE.DROP_LATE
    headline = string.format("+%df LATE (DROPPED)", frames_late)
    if reason == "late_action" then
      detail = string.format("%s -> %s: Came out after %s recovered (missed %s window)", from_name, to_name, from_name, tlabel)
    else
      detail = string.format("%s -> %s: Pressed after %s window closed", from_name, to_name, tlabel)
    end
  elseif reason == "blocked" then
    delta = geom.bar_win_end + 3
    grade = C.GRADE.DROP_LATE
    headline = "BLOCKED (TOO LATE)"
    detail = string.format("%s -> %s: Dummy blocked %s — cancel earlier", from_name, to_name, to_name)
  elseif reason == "whiffed" then
    delta = nil
    grade = C.GRADE.DROP_OTHER
    headline = "WHIFFED"
    detail = string.format("%s -> %s: %s did not connect (check spacing)", from_name, to_name, from_name)
  elseif reason == "wrong_move" then
    delta = nil
    grade = C.GRADE.DROP_OTHER
    headline = "WRONG FOLLOW-UP"
    local got = opts.actual_move_label or "another move"
    detail = string.format("Expected %s after %s, got %s", to_name, from_name, got)
  else
    delta = geom.bar_win_end + 4
    grade = C.GRADE.DROP_LATE
    headline = "MISSED CANCEL (LATE)"
    detail = string.format("%s -> %s: %s recovered before %s came out", from_name, to_name, from_name, to_name)
  end

  if #note > 0 and grade ~= C.GRADE.DROP_OTHER then
    detail = detail .. " | Tip: " .. note
  end

  return {
    connected        = false,
    grade            = grade,
    delta            = delta,
    delta_label      = delta and fmt_signed_frames(delta) or "--",
    headline         = headline,
    detail           = detail,
    transition       = transition,
    from_name         = from_name,
    to_name           = to_name,
    actual_move_label = opts.actual_move_label,
    actual_action_id  = opts.actual_action_id,
    bar_win_start     = geom.bar_win_start,
    bar_win_end      = geom.bar_win_end,
    bar_buf_start    = nil,
    marker_rel       = delta and clamp(delta, -C.TIMING_BAR_HALF_SPAN, C.TIMING_BAR_HALF_SPAN) or nil,
    window_width     = math.max(1, geom.win_end - geom.win_start + 1),
  }
end

-- ---------------------------------------------------------------------------
-- Link Evaluation (Recovery End + 4f SF6 Input Buffer + Live Hitstun Slack)
-- 0f = first actionable frame after Move A recovery.
-- [-4f, 0f] = SF6 input buffer (comes out frame-1 = 0f gap!).
-- [0f, link_slack] = valid link window where Move B still combos.
-- ---------------------------------------------------------------------------

function M.evaluate_link_hit(opts)
  local gap_frames    = math.max(0, math.floor(opts.gap_frames or 0))
  local raw_press_rel = opts.raw_press_rel -- nil if raw input not captured, else signed frames rel to actionable_frame
  local link_slack    = math.max(0, math.floor(opts.link_slack or 2))
  local from_name     = opts.from_name or "Move A"
  local to_name       = opts.to_name or "Move B"

  local buf = C.INPUT_BUFFER_FRAMES -- 4 frames
  local delta = gap_frames
  if gap_frames == 0 and raw_press_rel ~= nil and raw_press_rel >= -buf and raw_press_rel <= 0 then
    delta = raw_press_rel
  end

  local grade, headline, detail

  if gap_frames == 0 then
    grade = C.GRADE.PERFECT
    if raw_press_rel ~= nil and raw_press_rel < 0 then
      headline = string.format("ON BEAT! (Buffered %df)", raw_press_rel)
      detail = string.format("%s , %s: Frame-1 link! (Caught by SF6 4f buffer)", from_name, to_name)
    else
      headline = "ON BEAT! (0f PERFECT)"
      detail = string.format("%s , %s: Exact Frame-1 link!", from_name, to_name)
    end
  elseif gap_frames <= math.max(1, math.floor(link_slack / 2)) then
    grade = C.GRADE.GOOD_LATE
    headline = string.format("HIT (+%df LATE)", gap_frames)
    detail = string.format("%s , %s: Linked cleanly (%df slack left)", from_name, to_name, math.max(0, link_slack - gap_frames))
  else
    grade = C.GRADE.GOOD_LATE
    headline = string.format("HIT (+%df LATE — TIGHT!)", gap_frames)
    detail = string.format("%s , %s: Barely linked (%df/%df window)", from_name, to_name, gap_frames, link_slack)
  end

  return {
    connected        = true,
    grade            = grade,
    delta            = delta,
    delta_label      = fmt_signed_frames(delta),
    headline         = headline,
    detail           = detail,
    transition       = C.TRANSITION.LINK,
    from_name         = from_name,
    to_name           = to_name,
    actual_move_label = opts.actual_move_label,
    actual_action_id  = opts.actual_action_id,
    bar_buf_start     = -buf,
    bar_win_start    = 0,
    bar_win_end      = link_slack,
    marker_rel       = clamp(delta, -C.TIMING_BAR_HALF_SPAN, C.TIMING_BAR_HALF_SPAN),
    window_width     = buf + link_slack + 1,
  }
end

function M.evaluate_link_drop(opts)
  local reason     = opts.reason or "timeout" -- early_press | late_action | blocked | wrong_move | timeout
  local press_rel  = opts.press_rel           -- frames relative to actionable_frame (0f)
  local link_slack = math.max(0, math.floor(opts.link_slack or 2))
  local from_name  = opts.from_name or "Move A"
  local to_name    = opts.to_name or "Move B"
  local step       = opts.step
  local note       = (step and step.note) or ""

  local buf = C.INPUT_BUFFER_FRAMES
  local grade, delta, headline, detail

  if reason == "early_press" and press_rel ~= nil then
    local before_buf = (-buf) - press_rel
    if before_buf < 1 then before_buf = 1 end
    delta = press_rel
    grade = C.GRADE.DROP_EARLY
    headline = string.format("%df EARLY (DROPPED)", delta)
    detail = string.format("%s , %s: Pressed %df before 4f buffer (eaten by recovery)", from_name, to_name, before_buf)
  elseif (reason == "late_action" or reason == "blocked") and press_rel ~= nil then
    local past_slack = math.max(1, press_rel - link_slack)
    delta = math.max(link_slack + 1, press_rel)
    grade = C.GRADE.DROP_LATE
    headline = string.format("+%df LATE (DROPPED)", delta)
    detail = string.format("%s , %s: %df past link window — dummy recovered/blocked", from_name, to_name, past_slack)
  elseif reason == "blocked" then
    delta = link_slack + 2
    grade = C.GRADE.DROP_LATE
    headline = "BLOCKED (TOO LATE)"
    detail = string.format("%s , %s: Dummy blocked %s — press closer to recovery end", from_name, to_name, to_name)
  elseif reason == "wrong_move" then
    delta = nil
    grade = C.GRADE.DROP_OTHER
    headline = "WRONG FOLLOW-UP"
    local got = opts.actual_move_label or "another move"
    detail = string.format("Expected %s after %s, got %s", to_name, from_name, got)
  else
    delta = link_slack + 4
    grade = C.GRADE.DROP_LATE
    headline = "MISSED LINK (TOO LATE)"
    detail = string.format("%s , %s: No follow-up came out within link window", from_name, to_name)
  end

  if #note > 0 and grade ~= C.GRADE.DROP_OTHER then
    detail = detail .. " | Tip: " .. note
  end

  return {
    connected        = false,
    grade            = grade,
    delta            = delta,
    delta_label      = delta and fmt_signed_frames(delta) or "--",
    headline         = headline,
    detail           = detail,
    transition       = C.TRANSITION.LINK,
    from_name         = from_name,
    to_name           = to_name,
    actual_move_label = opts.actual_move_label,
    actual_action_id  = opts.actual_action_id,
    bar_buf_start     = -buf,
    bar_win_start    = 0,
    bar_win_end      = link_slack,
    marker_rel       = delta and clamp(delta, -C.TIMING_BAR_HALF_SPAN, C.TIMING_BAR_HALF_SPAN) or nil,
    window_width     = buf + link_slack + 1,
  }
end

-- ---------------------------------------------------------------------------
-- Live Rhythm Playhead Calculation
-- Returns current playhead position in [-TIMING_BAR_HALF_SPAN, +TIMING_BAR_HALF_SPAN]
-- plus current window geometry so the bar animates smoothly as you press moves!
-- ---------------------------------------------------------------------------

function M.compute_live_playhead(opts)
  local transition = opts.transition
  if transition == C.TRANSITION.LINK then
    local remaining = math.floor(opts.frames_to_actionable or 0)
    local link_slack = math.max(0, math.floor(opts.link_slack or 2))
    local rel = -remaining -- negative while counting down to 0f actionable frame, positive after
    return {
      rel           = clamp(rel, -C.TIMING_BAR_HALF_SPAN, C.TIMING_BAR_HALF_SPAN),
      bar_buf_start = -C.INPUT_BUFFER_FRAMES,
      bar_win_start = 0,
      bar_win_end   = link_slack,
      active        = true,
    }
  else
    local geom = M.compute_cancel_window(transition, opts.hitstop_total or 10, opts.step)
    local elapsed = math.floor(opts.elapsed_since_hit or 0)
    local rel = elapsed - geom.sweet_spot
    return {
      rel           = clamp(rel, -C.TIMING_BAR_HALF_SPAN, C.TIMING_BAR_HALF_SPAN),
      bar_buf_start = nil,
      bar_win_start = geom.bar_win_start,
      bar_win_end   = geom.bar_win_end,
      active        = true,
    }
  end
end

return M
