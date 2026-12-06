-- Stinger PSR reticle with lead canoes and a measurement grid.
--
-- The grid is for reading the angular size of targets: ticks on the center
-- axes every GRID_STEP_DEG, labels every GRID_LABEL_DEG (degrees from the
-- center). Optional full grid lines are drawn with GRID_LINES.
--
-- The field of view is derived from the click values (cm@100m per pixel) and
-- the canvas size. The angles below are calculated exactly as in
-- tools/stinger_lead.h (keep the two in sync):
--
--   elevation = min(10, vFOV - gap)
--       vertical angle between the center of ring B and the top line of the
--       canoes; B is elevation/2 above the center, the canoes elevation/2 below
--   R = min(10, hFOV/2 - canoe radius)
--       the largest lead angle the screen allows: the radius of the big circle
--       and the offset of the canoes from the center (field of view only)
--   QMAX = R + asin(D * sin(R) / (Vmax * t)), at most 90
--       the maximum course angle (aspect) at which the lead still fits into the
--       circle, for the fastest target Vmax = TARGET_VMAX_KMH. It depends only
--       on the field of view and the distance, not on the target speed. Labelled
--       on the canoes.
--
-- The lead of the target for the course angle q is exact:
--   alpha = atan2(V * t * sin(q), D + V * t * cos(q))
-- (q is the angle between the target velocity and the line of sight; 90 is
-- crossing). The mark L is drawn for q = 90: alpha = atan(V * t / D). The lead
-- time t = 1 s and the reference values are from an unverified source.
--
-- Parameters can be changed below or passed through the `adjustment` table:
--   adjustment.distance (m), adjustment.speed (km/h)

-- Load the framebuffer module
require("reticledraw")

local BLACK = 0
local WHITE = 1

local CENTER_SMALL_CROSS = true
local QMAX_CIRCLE = true        -- 1-second drift limit circle/arcs centered at screen center
local BIAS_ARROWS = false
local ANGLE_LABELS = false      -- ring B diameter and QMAX over the canoes
local INFO_TEXT = true
local SHOW_TARGET_LEAD = false   -- mark L: lead of the target on the crossing course (uses SPEED_KMH)
local SHOW_SPEED = false         -- target speed V in the info text in the corner

-- Click values are in cm@100m, 1 degree = 174.533 cm@100m
local CM100_PER_DEG = 174.533

-- Target parameters (defaults)
local DISTANCE_M = 2000         -- distance to the target, m
local SPEED_KMH = 600           -- target speed, km/h (only for the mark L)
local TARGET_VMAX_KMH = 1000    -- the fastest target, for QMAX
local LEAD_TIME_S = 1.0         -- lead time, s

-- Reticle angles, degrees
local ELEVATION_DEG = 10        -- vertical angle between B and the canoes' top line
local ELEVATION_GAP_DEG = 0     -- margin when the vertical FOV is too small
local LEAD_MAX_DEG = 10         -- max canoe offset from the center, to each side

-- Elements, degrees
local B_DIAMETER_DEG = 0.5      -- ring B (focusing ring)
local C_DIAMETER_DEG = 1      -- half-circles C and E (canoes)
local C_RAISE_DEG = 0           -- how far the canoes are raised above their base
local D_WIDTH_DEG = C_DIAMETER_DEG         -- notch D, between its vertical sides
local OUTER_LINE_DEG = 1.6      -- length of the outer horizontal lines

-- Measurement grid, degrees
local GRID_ENABLED = false
local GRID_STEP_DEG = 1         -- tick spacing on the center axes
local GRID_LABEL_DEG = 1        -- label spacing (a multiple of GRID_STEP_DEG)
local GRID_TICK_DEG = 0.15      -- half-length of a tick mark
local GRID_LINES = false        -- full grid lines over the whole FOV

local function round(v)
    if v < 0 then
        return math.floor(v)
    elseif v > 0 then
        return math.ceil(v)
    else
        return 0
    end
end

-- Round to the nearest integer (round() above rounds away from zero)
local function nearest(v)
    return math.floor(v + 0.5)
end


local function arrow(fb, x, y, angle_deg, size, wing_angle_deg, color)
    -- 0 degrees is "up"
    local angle_rad = math.rad(angle_deg - 90)
    local wing_rad = math.rad(wing_angle_deg)

    local base_angle = angle_rad + math.pi

    local x1 = x + size * math.cos(base_angle - wing_rad)
    local y1 = y + size * math.sin(base_angle - wing_rad)

    local x2 = x + size * math.cos(base_angle + wing_rad)
    local y2 = y + size * math.sin(base_angle + wing_rad)

    fb:line(nearest(x), nearest(y), nearest(x1), nearest(y1), color)
    fb:line(nearest(x), nearest(y), nearest(x2), nearest(y2), color)
end


-- atan2(y, x): Lua 5.3+ has a two-argument math.atan, older versions math.atan2
local atan2 = math.atan2 or math.atan

-- Lead angle in degrees for the course angle (aspect): the angle between the
-- line of sight to the target now and after t seconds. The course angle is the
-- angle between the target velocity and the line of sight (90 = crossing,
-- 0 = moving away, 180 = coming straight at the shooter).
local function lead_angle_deg(dist_m, speed_kmh, course_deg, t_s)
    local s = speed_kmh / 3.6 * t_s
    local q = math.rad(course_deg)
    return math.deg(atan2(s * math.sin(q), dist_m + s * math.cos(q)))
end

-- Course angle (deg, 90 at most) at which the given lead is reached. From the
-- triangle: sin(q - lead) = D * sin(lead) / (V * t).
local function course_for_lead_deg(dist_m, speed_kmh, t_s, lead_deg)
    local s = speed_kmh / 3.6 * t_s
    local k = dist_m * math.sin(math.rad(lead_deg)) / s
    if k >= 1 then
        return 90
    end
    return math.min(90, lead_deg + math.deg(math.asin(k)))
end


function make_reticle(width, height, click_x, click_y, zoom, adjustment)

    local fb = make_canvas(width, height, 1)
    fb:fill(WHITE)

    if zoom > 1 then
        fb:c_text6("OUT OF RANGE", 0, -10, BLACK)
        fb:c_text6("PLEASE SWITCH TO X1", 0, 10, BLACK)
        return fb:to_bmp_1bit()
    end

    local ax = click_x / zoom
    local ay = click_y / zoom

    local function _x(v)
        return round(v / ax)
    end
    local function _y(v)
        return round(v / ay)
    end
    local function _xd(deg) return _x(deg * CM100_PER_DEG) end
    local function _yd(deg) return _y(deg * CM100_PER_DEG) end

    local function c_h_line(x0, x1, y)
        fb:c_line(x0, y, x1, y, BLACK)
    end

    local function c_v_line(y1, y2, x)
        fb:c_line(x, y1, x, y2, BLACK)
    end

    local function c_arrow(x, y, angle)
        arrow(fb, -x+fb.cx, y+fb.cy, angle, 5, 45, BLACK)
    end

    local function fmt(v)
        if v == math.floor(v) then
            return string.format("%d", v)
        end
        return string.format("%.1f", v)
    end

    -- Field of view from the clicks, degrees
    local fov_x = width * ax / CM100_PER_DEG
    local fov_y = height * ay / CM100_PER_DEG

    -- Target parameters
    local dist = DISTANCE_M
    local speed = SPEED_KMH
    if type(adjustment) == "table" then
        dist = adjustment.distance or dist
        speed = adjustment.speed or speed
    end

    -- Elevation: always ELEVATION_DEG; if the vertical FOV is too small, the
    -- reticle is squeezed to fit the image, leaving the gap at the edges
    local elevation = math.max(0, math.min(ELEVATION_DEG, fov_y - ELEVATION_GAP_DEG))

    -- R: the largest lead angle the screen allows, at most LEAD_MAX_DEG. The
    -- canoe center is at most half FOV minus its radius.
    local circle_info = math.max(0, math.min(LEAD_MAX_DEG, fov_x / 2 - C_DIAMETER_DEG / 2))
    -- QMAX: the maximum course angle for the fastest target, FOV and distance only
    local qmax = 0
    if dist > 0 then
        qmax = course_for_lead_deg(dist, TARGET_VMAX_KMH, LEAD_TIME_S, circle_info)
    end

    -- Info: FOV and target parameters
    if INFO_TEXT then
        fb:text6(string.format("FOV %.1fx%.1f", fov_x, fov_y), 20, 20, BLACK)
        if SHOW_SPEED then
            fb:text6(string.format("D%s V%s", fmt(dist), fmt(speed)), 20, 60, BLACK)
        else
            fb:text6(string.format("AT %sM", fmt(dist)), 20, 60, BLACK)
        end
        -- Max speed on the crossing course for this distance: the circle radius
        -- is R, V = 3.6 * D * tan(R) / t
        local vmax_info = 3.6 * dist * math.tan(math.rad(circle_info)) / LEAD_TIME_S
        fb:text6(string.format("Q MAX %d", nearest(qmax)), 20, 30, BLACK)
        fb:text6(string.format("L MAX %.2f", circle_info), 20, 40, BLACK)
        fb:text6(string.format("V MAX %d KM/H", nearest(vmax_info)), 20, 50, BLACK)
    end

    -- Small Cross
    if CENTER_SMALL_CROSS then
        c_h_line(-2, 2, 0)
        c_v_line(-2, 2, 0)
    end

    -- Qmax 1-second drift limit circle / side arcs centered at (0, 0)
    -- Radius = the largest lead the screen allows (HFOV/2 minus canoe radius,
    -- at most LEAD_MAX_DEG). It does not depend on the target speed or distance.
    local circle_deg = circle_info
    if QMAX_CIRCLE and circle_deg > 0 then
        local rx = _xd(circle_deg)
        local ry = _yd(circle_deg)
        local max_y = math.floor(height / 2) - 2
        if true then  -- full circle, even beyond the frame
            -- arc() cannot take 0..360 (360 wraps to 0), so draw two halves
            fb:c_arc(0, 0, rx, ry, 0, 180, BLACK)
            fb:c_arc(0, 0, rx, ry, 180, 359.99, BLACK)
        else
            local sin_clip = max_y / ry
            local clip_deg = math.deg(math.asin(math.min(1, sin_clip)))
            fb:c_arc(0, 0, rx, ry, 180 - clip_deg, 180 + clip_deg, BLACK)
            fb:c_arc(0, 0, rx, ry, -clip_deg, clip_deg, BLACK)
        end
    end

    -- Ring B: above the center
    local b_cy = -_yd(elevation / 2) + _yd(B_DIAMETER_DEG/2)
    fb:c_arc(0, b_cy, _xd(B_DIAMETER_DEG / 2), _yd(B_DIAMETER_DEG / 2), -165, 165, BLACK)

    local brick_offset = _xd(D_WIDTH_DEG / 2)
    local outer_len = _xd(OUTER_LINE_DEG)

    local canoe_rx = _xd(C_DIAMETER_DEG / 2)
    local canoe_ry = _yd(C_DIAMETER_DEG / 2)

    -- Centers of the half-circles C and E: at the lead angle, below the center
    -- Canoes: at LEAD_MAX if the FOV allows it, otherwise touching the screen edges
    local canoe_deg = circle_info
    local canoe_cx = _xd(canoe_deg)
    -- Canoes are raised by C_RAISE_DEG
    local canoe_cy = _yd(elevation / 2 - C_RAISE_DEG) - _yd(B_DIAMETER_DEG/2)

    -- The top line of the bricks passes through the arc centers
    local brick_y = canoe_cy

    -- Horizontal top lines
    -- Inner: from notch D to the arc (only if the canoe does not touch D)
    if canoe_cx - canoe_rx > brick_offset then
        c_h_line(brick_offset, canoe_cx-canoe_rx, brick_y)
        c_h_line(-brick_offset, -(canoe_cx-canoe_rx), brick_y)
    end
    -- Outer: from the arc outwards
    c_h_line(canoe_cx+canoe_rx, canoe_cx+canoe_rx+outer_len, brick_y)
    c_h_line(-(canoe_cx+canoe_rx), -(canoe_cx+canoe_rx+outer_len), brick_y)

    -- Vertical lines
    c_v_line(brick_y, brick_y+canoe_ry, brick_offset)
    c_v_line(brick_y, brick_y+canoe_ry, -brick_offset)

    -- Horizontal bottom line
    c_h_line(brick_offset, -brick_offset, brick_y+canoe_ry)

    -- RIGHT ARC (use c_arc, coordinates relative to center)
    fb:c_arc(canoe_cx, canoe_cy, canoe_rx, canoe_ry, 90, 270, BLACK)

    -- LEFT ARC (use c_arc, coordinates are relative to center)
    fb:c_arc(-canoe_cx, canoe_cy, canoe_rx, canoe_ry, 90, 270, BLACK)

    -- Labels: B diameter and QMAX
    if ANGLE_LABELS then
        fb:c_text6(fmt(B_DIAMETER_DEG), _xd(B_DIAMETER_DEG / 2) + 14, b_cy, BLACK)
        local q_text = "Q" .. nearest(qmax)
        fb:c_text6(q_text, -canoe_cx, canoe_cy - 8, BLACK)
        fb:c_text6(q_text, canoe_cx, canoe_cy - 8, BLACK)
    end

    -- Target lead for the crossing course, shown separately from the canoes
    if SHOW_TARGET_LEAD and dist > 0 and speed > 0 then
        local target = lead_angle_deg(dist, speed, 90, LEAD_TIME_S)
        local tlabel = "L" .. string.format("%.1f", target)
        if target <= canoe_deg then
            local lx = _xd(target)
            c_v_line(canoe_cy-8, canoe_cy+8, lx)
            c_v_line(canoe_cy-8, canoe_cy+8, -lx)
            fb:c_text6(tlabel, lx, canoe_cy+12, BLACK)
            fb:c_text6(tlabel, -lx, canoe_cy+12, BLACK)
        else
            fb:c_text6(tlabel .. " OUT", canoe_cx, canoe_cy+12, BLACK)
            fb:c_text6(tlabel .. " OUT", -canoe_cx, canoe_cy+12, BLACK)
        end
    end

    -- Bias
    if BIAS_ARROWS then
        local x1 = canoe_cx-8
        local x2 = canoe_cx+8
        local y = canoe_cy+canoe_ry//3
        c_h_line(x1, x2, y)
        c_h_line(-x1, -x2, y)
        c_arrow(x1, y, 90)
        c_arrow(-x1, y, -90)
    end

    -- Measurement grid
    if GRID_ENABLED then
        local label_every = math.max(1, math.floor(GRID_LABEL_DEG / GRID_STEP_DEG + 0.5))
        local tick_h = _yd(GRID_TICK_DEG)
        local tick_w = _xd(GRID_TICK_DEG)
        local n_x = math.floor(fov_x / 2 / GRID_STEP_DEG)
        local n_y = math.floor(fov_y / 2 / GRID_STEP_DEG)

        -- Horizontal axis: ticks and labels along x
        for i = -n_x, n_x do
            if i ~= 0 then
                local a = i * GRID_STEP_DEG
                local x = _xd(a)
                c_v_line(-tick_h, tick_h, x)
                if i % label_every == 0 then
                    fb:c_text6(fmt(a), x, tick_h + 6, BLACK)
                end
            end
        end

        -- Vertical axis: ticks and labels along y
        for j = -n_y, n_y do
            if j ~= 0 then
                local a = j * GRID_STEP_DEG
                local y = _yd(a)
                c_h_line(-tick_w, tick_w, y)
                if j % label_every == 0 then
                    fb:c_text6(fmt(a), tick_w + 4, y, BLACK)
                end
            end
        end

        -- Full grid lines
        if GRID_LINES then
            for i = -n_x, n_x do
                if i ~= 0 then
                    local x = _xd(i * GRID_STEP_DEG)
                    c_v_line(-_yd(fov_y / 2), _yd(fov_y / 2), x)
                end
            end
            for j = -n_y, n_y do
                if j ~= 0 then
                    local y = _yd(j * GRID_STEP_DEG)
                    c_h_line(-_xd(fov_x / 2), _xd(fov_x / 2), y)
                end
            end
        end
    end

    return fb:to_bmp_1bit()
end
