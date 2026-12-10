-- Stinger PSR reticle: "I O I" on top, three U brackets (C, D, E) at the bottom,
-- the big QMAX circle and a measurement grid.
--
-- The grid is for reading the angular size of targets: ticks on the center
-- axes every GRID_STEP_DEG, labels every GRID_LABEL_DEG (degrees from the
-- center). Optional full grid lines are drawn with GRID_LINES.
--
-- The field of view is derived from the click values (cm@100m per pixel) and
-- the canvas size. The angles below are calculated exactly as in
-- tools/stinger_lead.h (keep the two in sync):
--
--   R = min(10, half of the angle between the centers of brackets C and E)
--       the largest lead angle the screen allows: the radius of the big circle
--       (field of view only)
--   QMAX = R + asin(D * sin(R) / (Vmax * t)), at most 90
--       the maximum course angle (aspect) at which the lead still fits into the
--       circle, for the fastest target Vmax = TARGET_VMAX_KMH. It depends only
--       on the field of view and the distance, not on the target speed. Labelled
--       over the C and E brackets.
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
local TEXT_GAP = 2 -- empty columns between characters of the text, px

local CENTER_SMALL_CROSS = true
local QMAX_CIRCLE = false -- 1-second drift limit circle/arcs centered at screen center
local BIAS_ARROWS = false
local ANGLE_LABELS = false -- QMAX over the C and E brackets
local INFO_TEXT = true
local SHOW_TARGET_LEAD = false -- mark L: lead of the target on the crossing course (uses SPEED_KMH)
local SHOW_SPEED = false -- target speed V in the info text in the corner
local SHOW_VQ = false

-- Click values are in cm@100m, 1 degree = 174.533 cm@100m
local CM100_PER_DEG = 174.533

-- Zoom > 1: ticks every ZOOM_MIL_STEP mil (milliradian) on the crosshair
local ZOOM_MIL_STEP = 9
local MIL_DEG = 180 / math.pi / 1000 -- one mil in degrees
local ZOOM_TICK_PX = 5 -- half-length of a tick, px
local ZOOM_TICKS_MAX = 3 -- ticks per side from the center
local ZOOM_SUB_MIL = 4.5 -- small ticks between the big ones, mil
local ZOOM_SUB_TICK_PX = 3 -- half-length of a small tick, px

-- Target parameters (defaults)
local DISTANCE_M = 2000 -- distance to the target, m
local SPEED_KMH = 600 -- target speed, km/h (only for the mark L)
local SHOW_SPEED_RINGS = false -- dashed rings: lead of a target on the crossing course for each speed in RING_SPEEDS_KMH (uses DISTANCE_M)
local RING_SPEEDS_KMH = {200, 400, 600, 800, 1000}
local SHOW_COURSE_SCALES = false -- rulers under the horizontal axis: lead of each speed in RING_SPEEDS_KMH for the courses in SCALE_COURSES_DEG
local SCALE_COURSES_DEG = {90, 60, 30}
local SHOW_COURSE_SECTORS = false -- polar course grid: speed-course polar grid: rays by course q, rings by speed, the line is the reachability boundary
local SECTOR_STEP_DEG = 30
local SECTOR_DOT_PX = 4 -- distance between the dots of the rings and rays, px
local TARGET_ELEVATION_DEG = 0 -- elevation angle of the target (line of sight above the horizon), degrees
local VMAX_COURSES_DEG = {60, 30} -- courses q for the extra V lines in the info text
local TARGET_VMAX_KMH = 1000 -- the fastest target, for QMAX
local LEAD_TIME_S = 1.0 -- lead time, s

-- Reticle angles, degrees
local ELEVATION_DEG = 10 -- vertical angle between the center of B and the top line of the brackets
local ELEVATION_GAP_DEG = 0 -- margin when the vertical FOV is too small
local VERT_SHIFT_DEG = 0.3 -- shift of the whole group (ring B and the brackets) down from the vertical center
local LEAD_MAX_DEG = 10 -- max offset of the C and E brackets from the center
-- Shift of ring B and the center bracket D to the right of the screen center,
-- degrees (does not depend on hFOV). Measured on the PAS-18 picture (0.61-0.69 deg);
-- the mechanical sight has a larger offset (angles C-D 10.49 / D-E 8.42 give 1.035).
local D_OFFSET_DEG = 0.6
local MAX_LAYOUT_DEG = 20 -- the layout C..E spans the whole screen width, at most this angle

-- Layout: proportions of the real reticle picture (652x434 px frame), taken as
-- fractions of the screen, so it looks the same on any screen and FOV. "I O I"
-- on top, three U brackets (C, D, E) at the bottom. Pixels of the picture:
local REF_W, REF_H = 652, 434
local REF_SPAN = 644 -- the row C..E in the picture: left edge of C to right edge of E
local REF_B = {
    tick_dx = 95.75,
    tick_h = 29
} -- ring B (above D) and the ticks at +-tick_dx from it
local B_DIAMETER_DEG = 0.5 -- ring B (focusing ring), degrees, not scaled

-- Sizes of the U brackets, degrees (measured on the PAS-18 picture at 20x12 degrees)
local C_W_DEG = 1.72 -- C (left)
local D_W_DEG = 1.38 -- D (center)
local E_W_DEG = 1.23 -- E (right)
local BRACKET_H_DEG = 0.83 -- the same depth for all three
local B_GAP_CHORD_B = 0.2 -- chord of the gap in ring B (at the bottom), in B diameters
local B_LABEL = true -- diameter of the top ring B next to it

-- Dots at fractions of the diameter of ring B from its center: up, down, left, right
local B_DOTS = true
local B_DOT_FRACTIONS = {1 / 4}
local B_DOT_R_PX = 0 -- half size of a dot, px (0 = 1x1)

-- Horizontal offset of each bracket center from the screen center, written under it
local BRACKET_LABELS = true

-- Ruler at the right edge: from the center of ring B down to the top of the brackets
local ELEVATION_RULER = true
local RULER_TOP_LABEL = -5 -- label at the center of B, counts up going down
local RULER_X_PX = 8 -- from the right edge, px
local RULER_STEP_DEG = 1 -- small ticks
local RULER_MAJOR_DEG = 5 -- long ticks
local RULER_LABEL_DEG = 5 -- label spacing (a multiple of RULER_STEP_DEG)
local RULER_TICK_PX = 5 -- length of a small tick, px
local RULER_MAJOR_TICK_PX = 10 -- length of a long tick, px

-- Measurement grid, degrees
local GRID_ENABLED = false
local GRID_STEP_DEG = 1 -- tick spacing on the center axes
local GRID_LABEL_DEG = 1 -- label spacing (a multiple of GRID_STEP_DEG)
local GRID_TICK_DEG = 0.15 -- half-length of a tick mark
local GRID_LINES = false -- full grid lines over the whole FOV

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

    local ax = click_x / zoom
    local ay = click_y / zoom

    local function _x(v)
        return round(v / ax)
    end
    local function _y(v)
        return round(v / ay)
    end
    local function _xd(deg)
        return _x(deg * CM100_PER_DEG)
    end
    local function _yd(deg)
        return _y(deg * CM100_PER_DEG)
    end

    local function c_h_line(x0, x1, y)
        fb:c_line(x0, y, x1, y, BLACK)
    end

    local function c_v_line(y1, y2, x)
        fb:c_line(x, y1, x, y2, BLACK)
    end

    local function c_arrow(x, y, angle)
        arrow(fb, -x + fb.cx, y + fb.cy, angle, 5, 45, BLACK)
    end

    local function fmt(v)
        if v == math.floor(v) then
            return string.format("%d", v)
        end
        return string.format("%.1f", v)
    end

    -- Zoom marks: crosshair over the canvas and ticks every ZOOM_MIL_STEP mil
    -- from the center on both axes (the scale is already divided by the zoom)
    local function draw_zoom_marks()
        -- Scale under the FOV (all zooms): "9 MIL" and a |-| piece of the grid 9 mil wide
        fb:text10("9 MIL", 20, 76, BLACK, TEXT_GAP)
        local bar_w = _xd(9 * MIL_DEG)
        local bar_y = 92
        fb:line(20, bar_y, 20 + bar_w, bar_y, BLACK)
        fb:line(20, bar_y - 4, 20, bar_y + 4, BLACK)
        fb:line(20 + bar_w, bar_y - 4, 20 + bar_w, bar_y + 4, BLACK)

        local step = ZOOM_MIL_STEP * MIL_DEG
        local zfov_x = width * ax / CM100_PER_DEG
        local zfov_y = height * ay / CM100_PER_DEG
        -- Field of view (all zooms)
        fb:text10(string.format("FOV %.2fx%.2f", zfov_x, zfov_y), 20, 60, BLACK, TEXT_GAP)
        local n_x = math.min(ZOOM_TICKS_MAX, math.floor(zfov_x / 2 / step))
        local n_y = math.min(ZOOM_TICKS_MAX, math.floor(zfov_y / 2 / step))
        -- Crosshair up to the last tick on each side (zoom > 1)
        local hx = _xd(n_x * step)
        local hy = _yd(n_y * step)
        if zoom > 1 then -- on x1 only the ticks, the small cross stays
            c_h_line(-hx, hx, 0)
            c_v_line(-hy, hy, 0)
        end
        -- Horizontal axis: ticks, labels under them
        for i = -n_x, n_x do
            if i ~= 0 then
                local x = _xd(i * step)
                c_v_line(-ZOOM_TICK_PX, ZOOM_TICK_PX, x)
                if zoom > 1 then -- labels on zoom > 1 only
                    fb:c_text10(tostring(math.abs(i * ZOOM_MIL_STEP)), x, ZOOM_TICK_PX + 8, BLACK, TEXT_GAP)
                end
            end
        end
        -- Small ticks between the big ones (odd multiples of ZOOM_SUB_MIL), zoom > 1 only
        if zoom > 1 then
            for m = -(2 * n_x - 1), 2 * n_x - 1, 2 do
                c_v_line(-ZOOM_SUB_TICK_PX, ZOOM_SUB_TICK_PX, _xd(m * ZOOM_SUB_MIL * MIL_DEG))
            end
            for m = -(2 * n_y - 1), 2 * n_y - 1, 2 do
                c_h_line(-ZOOM_SUB_TICK_PX, ZOOM_SUB_TICK_PX, _yd(m * ZOOM_SUB_MIL * MIL_DEG))
            end
        end
        -- Vertical axis: ticks, labels to the right of them
        for j = -n_y, n_y do
            if j ~= 0 then
                local y = _yd(j * step)
                c_h_line(-ZOOM_TICK_PX, ZOOM_TICK_PX, y)
                if zoom > 1 then -- labels on zoom > 1 only
                    local label = tostring(math.abs(j * ZOOM_MIL_STEP))
                    local hw = (#label * (6 + TEXT_GAP) - TEXT_GAP) // 2
                    fb:c_text10(label, ZOOM_TICK_PX + 4 + hw, y, BLACK, TEXT_GAP)
                end
            end
        end
        -- Zoom 2 to 6: the captions start at 1/5 of the screen width from the left edge
        local function caption_x(text)
            local hw = (utf8_length(text) * (5 + TEXT_GAP) - TEXT_GAP) // 2
            return -(width // 2) + width // 5 + hw
        end
        -- Caption above the crosshair (zoom 2 to 6)
        if zoom >= 2 then
            fb:c_text10("9MIL ~= 9М/1000КМ", caption_x("9MIL ~= 9М/1000КМ"), -(height // 2) + height // 5, BLACK, TEXT_GAP) -- fixed: 1/5 of the screen from the top
        end
        -- Captions near the bottom (zoom > 1 only)
        if zoom > 1 then
            fb:c_text10("ДЛЯ ЗАХОПЛЕННЯ ЦІЛІ", caption_x("ДЛЯ ЗАХОПЛЕННЯ ЦІЛІ"), height // 2 - height // 5, BLACK, TEXT_GAP) -- 1/5 of the screen from the bottom
            fb:c_text10("ПЕРЕМКНІТЬСЯ НА X1", caption_x("ПЕРЕМКНІТЬСЯ НА X1"), height // 2 - height // 6, BLACK, TEXT_GAP) -- 1/5 of the screen from the bottom
        end
    end

    if zoom > 1 then
        draw_zoom_marks()
        return fb:to_bmp_1bit()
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

    -- Layout: the row C..E (from the left edge of C to the right edge of E)
    -- spans the whole screen width, but at most MAX_LAYOUT_DEG when hFOV is larger.
    local layout_deg = math.min(fov_x, MAX_LAYOUT_DEG)
    local c_w = C_W_DEG -- widths of the brackets, degrees
    local d_w_deg = D_W_DEG
    local e_w = E_W_DEG
    -- Only the ticks beside ring B are scaled with the row: pixels per picture pixel
    local k = layout_deg / fov_x * width / REF_SPAN

    -- Elevation: the distance between the center of ring B and the top line of the
    -- brackets. Always ELEVATION_DEG; if the vertical FOV is too small, the reticle
    -- is squeezed to fit the image (the top of ring B and the bottom of the brackets
    -- touch the edges), leaving the gap
    local elevation = math.max(0,
        math.min(ELEVATION_DEG, fov_y - B_DIAMETER_DEG / 2 - BRACKET_H_DEG - ELEVATION_GAP_DEG))
    -- The group (ring B top .. brackets bottom) is centered vertically, then shifted
    local group_h = B_DIAMETER_DEG / 2 + elevation + BRACKET_H_DEG
    local b_cy_deg = -group_h / 2 + B_DIAMETER_DEG / 2 + VERT_SHIFT_DEG
    local bottom_deg = b_cy_deg + elevation + BRACKET_H_DEG

    -- R (L MAX): half of the angle between the centers of the C and E brackets, at
    -- most LEAD_MAX_DEG. It is the radius of the big circle, symmetric about the center
    local c_cx_deg = -layout_deg / 2 + c_w / 2
    local e_cx_deg = layout_deg / 2 - e_w / 2
    local circle_info = math.max(0, math.min(LEAD_MAX_DEG, (e_cx_deg - c_cx_deg) / 2))
    -- QMAX: the maximum course angle for the fastest target, FOV and distance only
    local qmax = 0
    if dist > 0 then
        qmax = course_for_lead_deg(dist, TARGET_VMAX_KMH, LEAD_TIME_S, circle_info)
    end

    -- Info: FOV and target parameters
    if INFO_TEXT then
        -- Max speed on the crossing course for this distance: the circle radius
        -- is R, V = 3.6 * D * tan(R) / t
        local vmax_info = 3.6 * dist * math.tan(math.rad(circle_info)) / LEAD_TIME_S
        if SHOW_VQ then
            fb:text10(string.format("Q MAX %d", nearest(qmax)), 20, 30, BLACK, TEXT_GAP)
        end
        if SHOW_VQ then
            fb:text10(string.format("L MAX %.2f", circle_info), 20, 40, BLACK, TEXT_GAP)
        end
        if SHOW_VQ then
            fb:text10(string.format("V Q90 %d KM/H", nearest(vmax_info)), 20, 50, BLACK, TEXT_GAP)
        end
        -- The same for the other courses q: sin(q - R) = D * sin(R) / (V * t)
        local row_y = 60
        for _, q in ipairs(VMAX_COURSES_DEG) do
            local v = "ANY"
            if q > circle_info then
                v = tostring(nearest(
                    3.6 * dist * math.sin(math.rad(circle_info)) / math.sin(math.rad(q - circle_info)) / LEAD_TIME_S))
            end
            if SHOW_VQ then
                fb:text10(string.format("V Q%d %s%s", q, v, v == "ANY" and "" or " KM/H"), 20, row_y, BLACK, TEXT_GAP)
            end
            row_y = row_y + 10
        end
        if SHOW_VQ then
            if SHOW_SPEED then
                fb:text10(string.format("D%s V%s", fmt(dist), fmt(speed)), 20, row_y, BLACK, TEXT_GAP)
            else
                fb:text10(string.format("AT %sM", fmt(dist)), 20, row_y, BLACK, TEXT_GAP)
            end
        end
    end

    -- Small Cross
    if CENTER_SMALL_CROSS then
        c_h_line(-2, 2, 0)
        c_v_line(-2, 2, 0)
    end

    -- Qmax 1-second drift limit circle / side arcs centered at (0, 0)
    -- Radius = the largest lead the screen allows (the nearer of the C and E bracket
    -- centers, at most LEAD_MAX_DEG). It does not depend on the target speed or distance.
    local circle_deg = circle_info
    if QMAX_CIRCLE and circle_deg > 0 then
        local rx = _xd(circle_deg)
        local ry = _yd(circle_deg)
        local max_y = math.floor(height / 2) - 2
        if true then -- full circle, even beyond the frame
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

    -- Speed rings: radius = lead of a target on the crossing course, atan(V * t / D).
    -- Only the rings that fit into the big circle are drawn
    if SHOW_SPEED_RINGS and dist > 0 then
        for _, v in ipairs(RING_SPEEDS_KMH) do
            local lead = lead_angle_deg(dist, v, 90, LEAD_TIME_S)
            if lead < circle_info - 0.05 then
                local rx, ry = _xd(lead), _yd(lead)
                for a0 = 0, 345, 15 do -- dashes: 8 degrees on, 7 off
                    fb:c_arc(0, 0, rx, ry, a0, a0 + 8, BLACK)
                end
                fb:c_text10(tostring(v), rx + 3, -8, BLACK, TEXT_GAP)
            end
        end
    end

    -- Course scales: one ruler per course q under the horizontal axis (left and
    -- right: the target may move either way). A tick at the lead
    -- alpha(V, q) = atan2(V t sin q, D + V t cos q) for each speed; labeled Qxx
    if SHOW_COURSE_SCALES and dist > 0 then
        local y = 12
        for _, q in ipairs(SCALE_COURSES_DEG) do
            c_h_line(-_xd(circle_info), _xd(circle_info), y)
            for _, v in ipairs(RING_SPEEDS_KMH) do
                local lead = lead_angle_deg(dist, v, q, LEAD_TIME_S)
                if lead <= circle_info then
                    local lx = _xd(lead)
                    c_v_line(y - 3, y + 3, lx)
                    c_v_line(y - 3, y + 3, -lx)
                end
            end
            fb:c_text10("Q" .. q, _xd(circle_info) + 12, y, BLACK, TEXT_GAP)
            fb:c_text10("Q" .. q, -_xd(circle_info) - 12, y, BLACK, TEXT_GAP)
            y = y + 14
        end
    end

    -- Course sectors: a polar (speed, course) grid inside the big circle for the
    -- current distance. Angle from the vertical = the course q (0 up, 90 sideways,
    -- 180 down; both sides), radius = target speed, the edge is TARGET_VMAX_KMH.
    -- The pairs (q, V) whose lead alpha(V, q) does not fit into the circle lie beyond the boundary line
    if SHOW_COURSE_SECTORS and dist > 0 and circle_info > 0 then
        local rx, ry = _xd(circle_info), _yd(circle_info)
        -- Reachability boundary: for each course q the largest speed whose lead fits
        -- into the circle, V = 3.6 D sin(R) / (t sin(q3d - R)); the pairs beyond the line
        -- (farther from the center) are unreachable. Where the line is outside the
        -- edge (V > TARGET_VMAX_KMH) it is not drawn
        local R_rad = math.rad(circle_info)
        local eps = math.rad(TARGET_ELEVATION_DEG)
        local function boundary_rho(q)
            -- the grid angle is the horizontal aspect of a horizontally flying target:
            -- cos(q3d) = cos(q) * cos(elevation)
            local q3d = math.acos(math.cos(math.rad(q)) * math.cos(eps))
            if q3d <= R_rad then
                return nil
            end
            return 3.6 * dist * math.sin(R_rad) / (LEAD_TIME_S * math.sin(q3d - R_rad)) / TARGET_VMAX_KMH
        end
        for _, side in ipairs({1, -1}) do
            local px, py
            for q = 0, 180, 1 do
                local rho = boundary_rho(q)
                if rho and rho < 1 then
                    local x = nearest(side * math.sin(math.rad(q)) * rx * rho)
                    local y = nearest(-math.cos(math.rad(q)) * ry * rho)
                    if px then
                        fb:c_line(px, py, x, y, BLACK)
                    end
                    px, py = x, y
                else
                    px = nil
                end
            end
        end
        -- Speed rings (equal steps) with the speed written on the vertical axis
        for _, v in ipairs(RING_SPEEDS_KMH) do
            local rho = v / TARGET_VMAX_KMH
            if rho < 1 then
                -- dotted ring: a dot every SECTOR_DOT_PX along the line
                local n = math.max(8, math.floor(2 * math.pi * math.max(rx, ry) * rho / SECTOR_DOT_PX + 0.5))
                for k = 0, n - 1 do
                    local a = 2 * math.pi * k / n
                    local x, y = nearest(rx * rho * math.cos(a)), nearest(ry * rho * math.sin(a))
                    fb:c_line(x, y, x, y, BLACK)
                end
            end
            fb:c_text10(tostring(v), 10, nearest(-ry * rho) - 4, BLACK, TEXT_GAP)
        end
        -- Rays by course
        local q = 0
        while q <= 180 do
            local th = math.rad(q)
            for _, side in ipairs({1, -1}) do
                if not ((q == 0 or q == 180) and side == -1) then
                    local sx, sy = side * math.sin(th), -math.cos(th)
                    -- dotted ray from the center to the circle
                    local len = math.sqrt((sx * rx) ^ 2 + (sy * ry) ^ 2)
                    for k = 0, math.floor(len / SECTOR_DOT_PX) do
                        local f = k * SECTOR_DOT_PX / len
                        local x, y = nearest(sx * rx * f), nearest(sy * ry * f)
                        fb:c_line(x, y, x, y, BLACK)
                    end
                    fb:c_text10(tostring(q), nearest(sx * (rx + 14)), nearest(sy * (ry + 8)), BLACK, TEXT_GAP)
                end
            end
            q = q + SECTOR_STEP_DEG
        end
    end

    -- U bracket: open at the top
    local function bracket(x0, x1, yb)
        x0 = math.max(x0, -(width // 2)) -- keep the edge lines on the canvas
        x1 = math.min(x1, width // 2 - 1)
        local yt = yb - _yd(BRACKET_H_DEG)
        yb = math.min(yb, height // 2 - 1)
        c_v_line(yt, yb, x0)
        c_v_line(yt, yb, x1)
        c_h_line(x0, x1, yb)
        return (x0 + x1) // 2, yt, yb
    end
    -- The top line of the brackets is the elevation below the center of B
    local bottom_y = _yd(bottom_deg)
    -- C and E touch the edges of the row; D is shifted by a fixed angle
    local c_cx, c_top, c_bot = bracket(_xd(-layout_deg / 2), _xd(-layout_deg / 2 + c_w), bottom_y)
    local d_x0 = _xd(D_OFFSET_DEG - d_w_deg / 2)
    bracket(d_x0, _xd(D_OFFSET_DEG + d_w_deg / 2), bottom_y)
    local e_cx, e_top = bracket(_xd(layout_deg / 2 - e_w), _xd(layout_deg / 2), bottom_y)

    -- Ring B (0.5 degrees) and two vertical ticks ("I O I")
    local b_cx = _xd(D_OFFSET_DEG) -- B is above D, both shifted by D_OFFSET_DEG
    local b_cy = _yd(b_cy_deg) -- the elevation above the top line of the brackets
    local b_rx, b_ry = _xd(B_DIAMETER_DEG / 2), _yd(B_DIAMETER_DEG / 2)
    -- The gap is at the bottom; its chord is B_GAP_CHORD_B diameters, so the half
    -- angle of the gap is asin(chord / diameter)
    local gap_half = math.deg(math.asin(B_GAP_CHORD_B))
    fb:c_arc(b_cx, b_cy, b_rx, b_ry, -(180 - gap_half), 180 - gap_half, BLACK)
    if B_LABEL then
        fb:c_text10(fmt(B_DIAMETER_DEG) .. "°", b_cx + b_rx + 20, b_cy, BLACK, TEXT_GAP)
    end
    local tick_h = nearest(REF_B.tick_h * k / 2)
    c_v_line(b_cy - tick_h, b_cy + tick_h, b_cx - nearest(REF_B.tick_dx * k))
    c_v_line(b_cy - tick_h, b_cy + tick_h, b_cx + nearest(REF_B.tick_dx * k))

    if B_DOTS then
        local function dot(x, y)
            for dy = -B_DOT_R_PX, B_DOT_R_PX do
                c_h_line(x - B_DOT_R_PX, x + B_DOT_R_PX, y + dy)
            end
        end
        for _, f in ipairs(B_DOT_FRACTIONS) do
            local dx, dy = _xd(f * B_DIAMETER_DEG), _yd(f * B_DIAMETER_DEG)
            dot(b_cx, b_cy - dy)
            dot(b_cx, b_cy + dy)
            dot(b_cx - dx, b_cy)
            dot(b_cx + dx, b_cy)
        end
    end

    if ELEVATION_RULER and elevation > 0 then
        local x = width // 2 - RULER_X_PX
        c_v_line(b_cy, c_top, x)
        for a = 0, math.floor(elevation), RULER_STEP_DEG do
            local y = b_cy + nearest(a / elevation * (c_top - b_cy))
            local len = a % RULER_MAJOR_DEG == 0 and RULER_MAJOR_TICK_PX or RULER_TICK_PX
            c_h_line(x - len, x, y)
            if a % RULER_LABEL_DEG == 0 then
                fb:c_text10(tostring(RULER_TOP_LABEL + a), x - RULER_MAJOR_TICK_PX - 9, y, BLACK, TEXT_GAP)
            end
        end
    end

    if BRACKET_LABELS then
        local y = math.min(c_bot + 10, height // 2 - 6) -- keep the text on the canvas
        local y2 = math.min(c_bot - 10, height // 2 - 6)
        for _, b in ipairs({{c_cx_deg, C_W_DEG}, {D_OFFSET_DEG, D_W_DEG}, {e_cx_deg, E_W_DEG}}) do
            local a, w = b[1], b[2]
            fb:c_text10(string.format("%.2f°", a), _xd(a), y, BLACK, TEXT_GAP)
            fb:c_text10(string.format("%.1f°", w), _xd(a), y2, BLACK, TEXT_GAP)
        end
    end

    -- Horizontal ticks under the bracket labels: one every 1 degree, long ones every 5
    if BRACKET_LABELS then
        local ry = math.min(c_bot, height // 2 - 2)
        local half = _xd(layout_deg / 2)
        for a = -math.floor(layout_deg / 2), math.floor(layout_deg / 2) do
            local x = _xd(a)
            local len = a % 5 == 0 and 8 or 4
            c_v_line(ry, ry + len, x)
        end
    end

    -- Labels: QMAX over the C and E brackets
    if ANGLE_LABELS then
        local q_text = "Q" .. nearest(qmax)
        fb:c_text10(q_text, c_cx, c_top - 8, BLACK, TEXT_GAP)
        fb:c_text10(q_text, e_cx, e_top - 8, BLACK, TEXT_GAP)
    end

    -- Target lead for the crossing course, shown separately from the brackets
    if SHOW_TARGET_LEAD and dist > 0 and speed > 0 then
        local target = lead_angle_deg(dist, speed, 90, LEAD_TIME_S)
        local tlabel = "L" .. string.format("%.1f", target)
        local mid = (c_top + c_bot) // 2
        if target <= circle_info then
            local lx = _xd(target)
            c_v_line(mid - 8, mid + 8, lx)
            c_v_line(mid - 8, mid + 8, -lx)
            fb:c_text10(tlabel, lx, mid + 12, BLACK, TEXT_GAP)
            fb:c_text10(tlabel, -lx, mid + 12, BLACK, TEXT_GAP)
        else
            fb:c_text10(tlabel .. " OUT", e_cx, mid + 12, BLACK, TEXT_GAP)
            fb:c_text10(tlabel .. " OUT", c_cx, mid + 12, BLACK, TEXT_GAP)
        end
    end

    -- Bias
    if BIAS_ARROWS then
        local y = (c_top + c_bot) // 2
        c_h_line(c_cx - 8, c_cx + 8, y)
        c_h_line(e_cx - 8, e_cx + 8, y)
        c_arrow(c_cx - 8, y, 90)
        c_arrow(e_cx + 8, y, -90)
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
                    fb:c_text10(fmt(a), x, tick_h + 6, BLACK, TEXT_GAP)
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
                    fb:c_text10(fmt(a), tick_w + 4, y, BLACK, TEXT_GAP)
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

    draw_zoom_marks()

    return fb:to_bmp_1bit()
end
