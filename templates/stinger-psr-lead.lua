-- Stinger PSR reticle with lead canoes.
--
-- Geometry is measured from the reticle (degrees):
--   ring B diameter               0.5
--   B to the canoes' top line     10   (B is elevation/2 above the center, the
--                                       canoes' top line elevation/2 below)
--   canoe C and E diameter,       5.2  (notch D width between its vertical sides
--   notch D width                       is the same)
--   left canoe C center           -8.43 from the center
--   right canoe E center          +10.49 from the center
--
-- The canoe centers are fixed; they do not depend on the field of view.
-- The field of view is derived from the click values (cm@100m per pixel) and
-- the canvas size. Only the elevation is squeezed if the vertical FOV is too
-- small.
--
-- Q labels: the course angle (aspect) at which the lead of each canoe is
-- reached for the target distance and speed:
--   q = lead + asin(D * sin(lead) / (V * t)), at most 90
-- 0 = moving away, 90 = crossing, 180 = coming straight at the shooter.
-- Lead time t = 1 s is an assumption, not from the manual.
--
-- Parameters can be changed below or passed through the `adjustment` table:
--   adjustment.distance (m), adjustment.speed (km/h)

-- Load the framebuffer module
require("reticledraw")

local BLACK = 0
local WHITE = 1

local CENTER_SMALL_CROSS = true
local BIAS_ARROWS = true
local ANGLE_LABELS = true
local INFO_TEXT = true

-- Click values are in cm@100m, 1 degree = 174.533 cm@100m
local CM100_PER_DEG = 174.533

-- Target parameters (defaults)
local DISTANCE_M = 1420         -- distance to the target, m
local SPEED_KMH = 950           -- target speed, km/h
local LEAD_TIME_S = 1.0         -- lead time, s

-- Reticle angles, degrees
local ELEVATION_DEG = 10        -- B to the canoes' top line
local ELEVATION_GAP_DEG = 1     -- margin when the vertical FOV is too small

-- Elements, degrees (measured)
local B_DIAMETER_DEG = 0.5      -- ring B (focusing ring)
local NOTCH_WIDTH_DEG = 5.2     -- canoes C and E: diameter; notch D: width
local C_CENTER_DEG = 8.43       -- left canoe center, from the center
local E_CENTER_DEG = 10.49      -- right canoe center, from the center
local OUTER_LINE_DEG = 1.6      -- length of the outer horizontal lines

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
        fb:c_line(math.min(x0, x1), y, math.max(x0, x1), y, BLACK)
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

    -- Course angle for each canoe: the course at which its lead is reached
    local q_c, q_e = 0, 0
    if dist > 0 and speed > 0 then
        q_c = course_for_lead_deg(dist, speed, LEAD_TIME_S, C_CENTER_DEG)
        q_e = course_for_lead_deg(dist, speed, LEAD_TIME_S, E_CENTER_DEG)
    end

    -- Info: FOV and target parameters
    if INFO_TEXT then
        fb:text6(string.format("FOV %.1fx%.1f", fov_x, fov_y), 10, 10, BLACK)
        fb:text6(string.format("D%s V%s", fmt(dist), fmt(speed)), 10, 20, BLACK)
        fb:text6(string.format("LEAD %.2f/%.2f Q%d/%d",
            C_CENTER_DEG, E_CENTER_DEG, nearest(q_c), nearest(q_e)), 10, 30, BLACK)
    end

    -- Small Cross
    if CENTER_SMALL_CROSS then
        c_h_line(-2, 2, 0)
        c_v_line(-2, 2, 0)
    end

    -- Ring B: above the center
    local b_cy = -_yd(elevation / 2)
    fb:c_arc(0, b_cy, _xd(B_DIAMETER_DEG / 2), _yd(B_DIAMETER_DEG / 2), -165, 165, BLACK)

    local brick_offset = _xd(NOTCH_WIDTH_DEG / 2)
    local outer_len = _xd(OUTER_LINE_DEG)

    local canoe_rx = _xd(NOTCH_WIDTH_DEG / 2)
    local canoe_ry = _yd(NOTCH_WIDTH_DEG / 2)

    -- Centers of the half-circles: left C and right E, below the center
    local c_cx = _xd(C_CENTER_DEG)   -- distance from the center, left canoe
    local e_cx = _xd(E_CENTER_DEG)   -- distance from the center, right canoe
    local canoe_cy = _yd(elevation / 2)

    -- The top line of the bricks passes through the arc centers
    local brick_y = canoe_cy

    -- One canoe: s = 1 for the right side (E), -1 for the left (C); a is the
    -- distance of its center from the center
    local function canoe_top_lines(s, a)
        -- Inner: from notch D to the arc (only if the canoe does not touch D)
        if a - canoe_rx > brick_offset then
            c_h_line(s * brick_offset, s * (a - canoe_rx), brick_y)
        end
        -- Outer: from the arc outwards
        c_h_line(s * (a + canoe_rx), s * (a + canoe_rx + outer_len), brick_y)
    end

    -- Horizontal top lines
    canoe_top_lines(-1, c_cx)
    canoe_top_lines(1, e_cx)

    -- Vertical lines
    c_v_line(brick_y, brick_y+canoe_ry, brick_offset)
    c_v_line(brick_y, brick_y+canoe_ry, -brick_offset)

    -- Horizontal bottom line
    c_h_line(brick_offset, -brick_offset, brick_y+canoe_ry)

    -- RIGHT ARC E (use c_arc, coordinates relative to center)
    fb:c_arc(e_cx, canoe_cy, canoe_rx, canoe_ry, 90, 270, BLACK)

    -- LEFT ARC C (use c_arc, coordinates are relative to center)
    fb:c_arc(-c_cx, canoe_cy, canoe_rx, canoe_ry, 90, 270, BLACK)

    -- Labels: B diameter and the course angle (aspect) of each canoe
    if ANGLE_LABELS then
        fb:c_text6(fmt(B_DIAMETER_DEG), _xd(B_DIAMETER_DEG / 2) + 14, b_cy, BLACK)
        fb:c_text6("Q" .. nearest(q_c), -c_cx, canoe_cy - 8, BLACK)
        fb:c_text6("Q" .. nearest(q_e), e_cx, canoe_cy - 8, BLACK)
    end

    -- Bias: a short bar across each canoe with the arrows pointing outwards
    if BIAS_ARROWS then
        local function bias(s, a)
            local x1 = a - 8
            local x2 = a + 8
            local y = canoe_cy + canoe_ry // 3
            c_h_line(s * x1, s * x2, y)
            c_arrow(s * x1, y, s * 90)
        end
        bias(-1, c_cx)
        bias(1, e_cx)
    end

    return fb:to_bmp_1bit()
end
