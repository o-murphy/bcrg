-- Load the framebuffer module
require("reticledraw")

local BLACK = 0
local WHITE = 1

local CENTER_SMALL_CROSS = true
local BIAS_ARROWS = true
local ANGLE_LABELS = true

-- Ring B (focusing ring), sizes in degrees
-- Click values are in cm@100m, 1 degree = 174.533 cm@100m
local CM100_PER_DEG = 174.533
local B_DIAMETER_DEG = 1.5    -- diameter of B in degrees
local B_ELEVATION_DEG = 5     -- center of B above the reticle center

-- Half-circles C and E: centers relative to the reticle center
local C_OFFSET_X_DEG = 8      -- left/right of center
local C_OFFSET_Y_DEG = 5      -- below center
local C_DIAMETER_DEG = 1.5    -- diameter of the half-circles

-- Notch D: width between its vertical sides
local D_WIDTH_DEG = 1.5

local function round(v)
    if v < 0 then
        return math.floor(v)
    elseif v > 0 then
        return math.ceil(v)
    else
        return 0
    end
end


local function arrow(fb, x, y, angle_deg, size, wing_angle_deg, color)
    -- Використовуємо локальну функцію округлення для точності
    local function _round(v)
        return math.floor(v + 0.5)
    end

    -- Напрямок стрілки: віднімаємо 90, щоб 0 градусів було "вгору"
    local angle_rad = math.rad(angle_deg - 90)
    local wing_rad = math.rad(wing_angle_deg)

    -- Обчислюємо вектори крил відносно вершини
    -- Ми використовуємо ПЛЮС для розрахунку точок від вершини назад
    -- angle_rad + math.pi повертає вектор у протилежний від "носа" бік
    local base_angle = angle_rad + math.pi
    
    local x1 = x + size * math.cos(base_angle - wing_rad)
    local y1 = y + size * math.sin(base_angle - wing_rad)
    
    local x2 = x + size * math.cos(base_angle + wing_rad)
    local y2 = y + size * math.sin(base_angle + wing_rad)

    -- Малюємо лінії, використовуючи округлення
    fb:line(_round(x), _round(y), _round(x1), _round(y1), color)
    fb:line(_round(x), _round(y), _round(x2), _round(y2), color)
end


function make_reticle(width, height, click_x, click_y, zoom, adjustment)
    
    local fb = make_canvas(width, height, 1)
    fb:fill(WHITE)

    fb:text6("FOV 17.5x13", 10, 10, BLACK)

    local ax = click_x / zoom
    local ay = click_y / zoom
    --print(ax, ay)  -- for debug only

    local function _x(v)
        return round(v / ax)
    end
    local function _y(v)
        return round(v / ay)
    end

    local function c_h_line(x0, x1, y)
        fb:c_line(x0, y, x1, y, BLACK)
    end

    local function c_v_line(y1, y2, x)
        fb:c_line(x, y1, x, y2, BLACK)
    end

    local function c_arrow(x, y, angle)
        arrow(fb, -x+fb.cx, y+fb.cy, angle, 5, 45, BLACK)
    end

    -- Small Cross
    if CENTER_SMALL_CROSS then
        c_h_line(-2, 2, 0)
        c_v_line(-2, 2, 0)
    end

    -- Focusing arc (ring B)
    local function _xd(deg) return _x(deg * CM100_PER_DEG) end
    local function _yd(deg) return _y(deg * CM100_PER_DEG) end
    fb:c_arc(0, -_yd(B_ELEVATION_DEG), _xd(B_DIAMETER_DEG / 2), _yd(B_DIAMETER_DEG / 2), -165, 165, BLACK)

    local brick_offset = _xd(D_WIDTH_DEG / 2)
    local brick_width = _x(282)

    local canoe_rx = _xd(C_DIAMETER_DEG / 2)
    local canoe_ry = _yd(C_DIAMETER_DEG / 2)

    -- Centers of the half-circles C and E
    local canoe_cx = _xd(C_OFFSET_X_DEG)
    local canoe_cy = _yd(C_OFFSET_Y_DEG)

    -- The top line of the bricks passes through the arc centers
    local brick_y = canoe_cy

    -- Horizontal top lines
    -- Inner: from notch D to the arc
    c_h_line(brick_offset, canoe_cx-canoe_rx, brick_y)
    c_h_line(-brick_offset, -(canoe_cx-canoe_rx), brick_y)
    -- Outer: from the arc outwards
    c_h_line(canoe_cx+canoe_rx, canoe_cx+canoe_rx+brick_width, brick_y)
    c_h_line(-(canoe_cx+canoe_rx), -(canoe_cx+canoe_rx+brick_width), brick_y)

    -- Vertical lines
    c_v_line(brick_y, brick_y+canoe_ry, brick_offset)
    c_v_line(brick_y, brick_y+canoe_ry, -brick_offset)

    -- Horizontal bottom line
    c_h_line(brick_offset, -brick_offset, brick_y+canoe_ry)

    -- RIGHT ARC (use c_arc, coordinates relative to center)
    fb:c_arc(canoe_cx, canoe_cy, canoe_rx, canoe_ry, 90, 270, BLACK)

    -- LEFT ARC (use c_arc, coordinates are relative to center)
    fb:c_arc(-canoe_cx, canoe_cy, canoe_rx, canoe_ry, 90, 270, BLACK)

    -- Angle labels (degrees) next to B and the half-circles
    if ANGLE_LABELS then
        local function fmt(v)
            if v == math.floor(v) then
                return string.format("%d", v)
            end
            return string.format("%.1f", v)
        end
        -- B: diameter, to the right of the ring
        fb:c_text6(fmt(B_DIAMETER_DEG), _xd(B_DIAMETER_DEG / 2) + 14, -_yd(B_ELEVATION_DEG), BLACK)
        -- C / E: horizontal offset from center, above the arc centers
        fb:c_text6("-" .. fmt(C_OFFSET_X_DEG), -canoe_cx, canoe_cy - 8, BLACK)
        fb:c_text6("+" .. fmt(C_OFFSET_X_DEG), canoe_cx, canoe_cy - 8, BLACK)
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

    return fb:to_bmp_1bit()
end