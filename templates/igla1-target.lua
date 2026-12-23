-- Load the framebuffer module
require("reticledraw")

local BLACK = 0
local WHITE = 1

local DISPLAY_RULER = false
local DISPLAY_LEGEND = false -- legend: circles with 3.0 KM and 1.5 KM
local DISPLAY_TITLE = false -- "IGLA" and "TARGET: N M" at the top right
local DISPLAY_RANGES_TITLE = false -- "RANGES:" heading of the legend
local CENTER_SMALL_CROSS = false
local DISPLAY_INNER_RINGS = false -- 1.5 км and 3 км circles (off for now)
local DISPLAY_OUTER_27MIL = true -- circle 27 mil in diameter (1.5°), outside the 9 mil one
local DISPLAY_CENTER_DOTS = true -- 1 px dots at 1/4 of the 1.5 км diameter from the center, up/down/left/right
local DISPLAY_DIMENSIONS = false -- dimension lines in mil with arrows: diameters of the 27 and 9 mil circles

-- Text: 10 px font, TEXT_GAP empty columns between characters
local TEXT_GAP = 3 -- px

-- Click values are in cm@100m, 1 degree = 174.533 cm@100m
local CM100_PER_DEG = 174.533

-- Zoom marks (same as the PSR reticle): ticks every ZOOM_MIL_STEP mil
local ZOOM_MIL_STEP = 9
local MIL_DEG = 180 / math.pi / 1000 -- one mil in degrees
local ZOOM_TICK_PX = 5 -- half-length of a tick, px
local ZOOM_TICKS_MAX = 3 -- ticks per side from the center
local ZOOM_SUB_MIL = 4.5 -- small ticks between the big ones, mil
local ZOOM_SUB_TICK_PX = 3 -- half-length of a small tick, px

-- =============================================================
-- КОНФІГУРАЦІЯ ЦІЛІ (Змініть це значення для перерахунку)
-- =============================================================
local TARGET_SIZE = 9 -- 15 для літака, 3 для Шахеда
-- =============================================================

local function round(v)
    if v < 0 then
        return math.floor(v)
    elseif v > 0 then
        return math.ceil(v)
    else
        return 0
    end
end

-- Допоміжна функція малювання сегментів кола
local function draw_dash(fb, rx, ry, a1, a2, color)
    local r1 = math.rad(a1)
    local r2 = math.rad(a2)
    local x1, y1 = rx * math.cos(r1), ry * math.sin(r1)
    local x2, y2 = rx * math.cos(r2), ry * math.sin(r2)
    fb:c_line(round(x1), round(y1), round(x2), round(y2), color)
end

-- Пунктирне коло (для 3.5км та зовнішнього кільця)
local function c_dotted_circle(fb, rx, ry, color, step_deg, dash_deg)
    if rx <= 0 or ry <= 0 then
        return
    end
    for a = 0, 90 - dash_deg, step_deg do
        local a1, a2 = a, a + dash_deg
        draw_dash(fb, rx, ry, a1, a2, color) -- Q1
        draw_dash(fb, rx, ry, 180 - a2, 180 - a1, color) -- Q2
        draw_dash(fb, rx, ry, 180 + a1, 180 + a2, color) -- Q3
        draw_dash(fb, rx, ry, 360 - a2, 360 - a1, color) -- Q4
    end
end

-- Пунктирне коло з довжинами штрихів у пікселях (dash/gap px), щоб пунктир був видимий і на малих колах
local function c_dashed_circle_px(fb, rx, ry, color, dash, gap)
    if rx <= 0 or ry <= 0 then
        return
    end
    local circ = math.pi * (rx + ry)
    local n = math.max(16, math.floor(circ * 4))
    local period = dash + gap
    local px, py
    for k = 0, n do
        local a = 2 * math.pi * k / n
        local x, y = round(rx * math.cos(a)), round(ry * math.sin(a))
        local s = (k / n) * circ
        if px and (s % period) < dash then
            fb:c_line(px, py, x, y, color)
        end
        px, py = x, y
    end
end

-- Пунктирна лінія для далекомірної шкали (Ruler)
local function dashed_line(fb, x0, y0, x1, y1, color, dash_len, gap_len)
    dash_len, gap_len = dash_len or 5, gap_len or 3
    local period = dash_len + gap_len
    local dx, dy = math.abs(x1 - x0), math.abs(y1 - y0)
    local x, y, dist = x0, y0, 0
    local sx = (x0 < x1) and 1 or -1
    local sy = (y0 < y1) and 1 or -1

    if dx > dy then
        local err = dx / 2
        while x ~= x1 do
            if (dist % period) < dash_len then
                fb:pixel(x, y, color)
            end
            dist, err, x = dist + 1, err - dy, x + sx
            if err < 0 then
                y, err = y + sy, err + dx
            end
        end
    else
        local err = dy / 2
        while y ~= y1 do
            if (dist % period) < dash_len then
                fb:pixel(x, y, color)
            end
            dist, err, y = dist + 1, err - dx, y + sy
            if err < 0 then
                x, err = x + sx, err + dy
            end
        end
    end
end

function make_reticle(width, height, click_x, click_y, zoom, adjustment)
    local ax = click_x / zoom
    local ay = click_y / zoom

    -- АВТОМАТИЧНИЙ РОЗРАХУНОК ГЕОМЕТРІЇ (см/100м)
    -- Базове коло на 1.5 км
    local dia_1500m = (TARGET_SIZE / 1500) * 10000
    local radius_1500m = dia_1500m / 2

    -- Далекомірні кола
    local radius_3000m = radius_1500m * (1500 / 3000)
    local radius_3500m = radius_1500m * (1500 / 3500)

    -- Зовнішнє обмежувальне коло (в 3 рази більше за основне)
    local big_radius = radius_1500m * 1.5 -- outer circle: diameter 9 mil
    -- 27 mil diameter -> radius 13.5 mil, in cm@100m
    local r27_cm = 13.5 * MIL_DEG * CM100_PER_DEG
    -- 1 mil in cm@100m (10 cm at 100 m)
    local CM100_PER_MIL = CM100_PER_DEG * MIL_DEG

    -- Переклад фізичних одиниць у пікселі з захистом від нульового розміру
    local function _px(v)
        local p = round(v / ax)
        if v > 0 and p == 0 then
            return 1
        end -- гарантуємо видимість
        return p
    end
    local function _py(v)
        local p = round(v / ay)
        if v > 0 and p == 0 then
            return 1
        end
        return p
    end

    local fb = make_canvas(width, height, 1)
    fb:fill(WHITE)

    -- 1. Малюємо кола прицілу
    if DISPLAY_OUTER_27MIL then
        fb:c_ellipse(0, 0, _px(r27_cm), _py(r27_cm), BLACK)
    end
    fb:c_ellipse(0, 0, _px(big_radius), _py(big_radius), BLACK) -- Зовнішнє 9 міл (суцільне)
    if DISPLAY_INNER_RINGS then
        fb:c_ellipse(0, 0, _px(radius_1500m), _py(radius_1500m), BLACK) -- 1.5 км (Л)
        fb:c_ellipse(0, 0, _px(radius_3000m), _py(radius_3000m), BLACK) -- 3.0 км
    end
    if DISPLAY_CENTER_DOTS and zoom > 1 then -- dots on zoom > 1 only
        -- 1/4 of the 1.5 км diameter = radius/2
        local dx, dy = _px(radius_1500m / 2), _py(radius_1500m / 2)
        fb:c_line(dx, 0, dx, 0, BLACK)
        fb:c_line(-dx, 0, -dx, 0, BLACK)
        fb:c_line(0, dy, 0, dy, BLACK)
        fb:c_line(0, -dy, 0, -dy, BLACK)
    end
    -- c_dotted_circle(fb, _px(radius_3500m), _py(radius_3500m), BLACK, 8, 1) -- 3.5 км

    -- 2. Текстова інформація (праворуч згори, щоб не злипатися з FOV і шкалою зліва)
    local right_x, top_m, h_sp, v_sp = width - 160, 60, 20, 15
    if DISPLAY_TITLE then
        fb:text10("IGLA", right_x, top_m, BLACK, TEXT_GAP)
        fb:text10("TARGET: " .. TARGET_SIZE .. "M", right_x, top_m + 15, BLACK, TEXT_GAP)
    end

    -- 3. Легенда (якщо увімкнена)
    if DISPLAY_LEGEND then
        local leg_y = top_m + 40
        if DISPLAY_RANGES_TITLE then
            fb:text10("RANGES:", right_x, leg_y, BLACK, TEXT_GAP)
        end
        fb:ellipse(right_x + 5, leg_y + v_sp + 4, 2, 2, BLACK)
        fb:text10("3.0 KM", right_x + h_sp, leg_y + v_sp, BLACK, TEXT_GAP)
        fb:ellipse(right_x + 5, leg_y + v_sp * 2 + 4, 4, 4, BLACK)
        fb:text10("1.5 KM", right_x + h_sp, leg_y + v_sp * 2, BLACK, TEXT_GAP)
    end

    -- 4. Далекомірна лінійка (Ruler)
    local left_m = 60
    if DISPLAY_RULER then
        -- Шкала 1.5 км
        dashed_line(fb, left_m, fb.cy - _py(radius_1500m), left_m, fb.cy + _py(radius_1500m), BLACK, 2, 4)
        fb:line(left_m - 3, fb.cy - _py(radius_1500m), left_m + 3, fb.cy - _py(radius_1500m), BLACK)
        fb:line(left_m - 3, fb.cy + _py(radius_1500m), left_m + 3, fb.cy + _py(radius_1500m), BLACK)
        fb:text10("1.5KM", left_m + 10, fb.cy + _py(radius_1500m) - 3, BLACK, TEXT_GAP)

        -- Шкала 3 км
        dashed_line(fb, left_m + 25, fb.cy - _py(radius_3000m), left_m + 25, fb.cy + _py(radius_3000m), BLACK, 2, 4)
        fb:line(left_m + 22, fb.cy - _py(radius_3000m), left_m + 28, fb.cy - _py(radius_3000m), BLACK)
        fb:line(left_m + 22, fb.cy + _py(radius_3000m), left_m + 28, fb.cy + _py(radius_3000m), BLACK)
        fb:text10("3KM", left_m + 35, fb.cy + _py(radius_3000m) - 3, BLACK, TEXT_GAP)
    end

    -- 5. Перехрестя і поділки як у PSR (zoom-мітки)
    -- Розміри в градусах -> пікселі (ax, ay вже поділені на zoom)
    local function _xd(deg)
        return round(deg * CM100_PER_DEG / ax)
    end
    local function _yd(deg)
        return round(deg * CM100_PER_DEG / ay)
    end
    local function c_h_line(x0, x1, y)
        fb:c_line(x0, y, x1, y, BLACK)
    end
    local function c_v_line(y1, y2, x)
        fb:c_line(x, y1, x, y2, BLACK)
    end

    -- Малий хрестик у центрі (x1)
    if CENTER_SMALL_CROSS then
        c_h_line(-2, 2, 0)
        c_v_line(-2, 2, 0)
    end

    local step = ZOOM_MIL_STEP * MIL_DEG
    local zfov_x = width * ax / CM100_PER_DEG
    local zfov_y = height * ay / CM100_PER_DEG

    -- FOV і 9 міл з позначкою |-|
    fb:text10("ІГЛА 1", 20, 60, BLACK, TEXT_GAP)
    fb:text10(string.format("FOV %.2fx%.2f", zfov_x, zfov_y), 20, 80, BLACK, TEXT_GAP)
    fb:text10("9MIL ~= 9М at 1000М", 20, 96, BLACK, TEXT_GAP)
    local bar_w = _xd(9 * MIL_DEG)
    local bar_y = 112
    fb:line(20, bar_y, 20 + bar_w, bar_y, BLACK)
    fb:line(20, bar_y - 4, 20, bar_y + 4, BLACK)
    fb:line(20 + bar_w, bar_y - 4, 20 + bar_w, bar_y + 4, BLACK)

    local n_x = math.min(ZOOM_TICKS_MAX, math.floor(zfov_x / 2 / step))
    local n_y = math.min(ZOOM_TICKS_MAX, math.floor(zfov_y / 2 / step))
    -- Перехрестя від першої великої поділки до останньої (zoom > 1), без центру
    local hx = _xd(n_x * step)
    local hy = _yd(n_y * step)
    local fx = _xd(step)
    local fy = _yd(step)
    if zoom > 1 and n_x > 0 then
        c_h_line(fx, hx, 0)
        c_h_line(-hx, -fx, 0)
    end
    if zoom > 1 and n_y > 0 then
        c_v_line(fy, hy, 0)
        c_v_line(-hy, -fy, 0)
    end
    -- Горизонтальна вісь: поділки, підписи під ними (zoom > 1)
    for i = -n_x, n_x do
        if i ~= 0 then
            local x = _xd(i * step)
            c_v_line(-ZOOM_TICK_PX, ZOOM_TICK_PX, x)
            if zoom > 1 then
                fb:c_text10(tostring(math.abs(i * ZOOM_MIL_STEP)), x, ZOOM_TICK_PX + 8, BLACK, TEXT_GAP)
            end
        end
    end
    -- Малі поділки між великими (zoom > 1)
    if zoom > 1 then
        for m = -(2 * n_x - 1), 2 * n_x - 1, 2 do
            c_v_line(-ZOOM_SUB_TICK_PX, ZOOM_SUB_TICK_PX, _xd(m * ZOOM_SUB_MIL * MIL_DEG))
        end
        for m = -(2 * n_y - 1), 2 * n_y - 1, 2 do
            c_h_line(-ZOOM_SUB_TICK_PX, ZOOM_SUB_TICK_PX, _yd(m * ZOOM_SUB_MIL * MIL_DEG))
        end
    end
    -- Вертикальна вісь: поділки, підписи праворуч (zoom > 1)
    for j = -n_y, n_y do
        if j ~= 0 then
            local y = _yd(j * step)
            c_h_line(-ZOOM_TICK_PX, ZOOM_TICK_PX, y)
            if zoom > 1 then
                local label = tostring(math.abs(j * ZOOM_MIL_STEP))
                local hw = (#label * (5 + TEXT_GAP) - TEXT_GAP) // 2
                fb:c_text10(label, ZOOM_TICK_PX + 4 + hw, y, BLACK, TEXT_GAP)
            end
        end
    end

    -- 6. Розміри в міліах (опційно, як на кресленні): діаметри кіл і крок точок
    if DISPLAY_DIMENSIONS then
        local ARROW = 3 -- довжина стрілки, px
        local EXT_GAP = 3 -- відступ виносної лінії від контуру, px
        local EXT_OVER = 2 -- виносна лінія виходить за розмірну на стільки px
        local TEXT_SIDE_PX = 6 -- підпис починається праворуч від вісі прицілу, px

        local function fmt_mil(cm)
            return string.format("%g", cm / CM100_PER_MIL)
        end
        -- Розмірна лінія з стрілками на кінцях; текст по центру в розриві лінії
        local function dim_line(x0, x1, y, text, text_y)
            fb:c_line(x0, y, x1, y, BLACK)
            -- стрілки: вершина на кінці, крила назад під кутом
            fb:c_line(x0, y, x0 + ARROW, y - 2, BLACK)
            fb:c_line(x0, y, x0 + ARROW, y + 2, BLACK)
            fb:c_line(x1, y, x1 - ARROW, y - 2, BLACK)
            fb:c_line(x1, y, x1 - ARROW, y + 2, BLACK)
            -- текст над/під лінією, зсунутий праворуч від вісі прицілу (TEXT_SIDE_PX від неї);
            -- білий фон під ним, щоб вісь не перетинала цифри
            local tw = #text * (5 + TEXT_GAP) - TEXT_GAP
            local cx = TEXT_SIDE_PX + tw // 2
            for yy = text_y - 7, text_y + 7 do
                fb:c_line(cx - tw // 2 - 2, yy, cx + tw // 2 + 2, yy, WHITE)
            end
            fb:c_text10(text, cx, text_y, BLACK, TEXT_GAP)
        end
        -- Виносна лінія від точки контуру до розмірної лінії
        local function ext_line(x, y_obj, y_dim)
            local s = (y_dim < y_obj) and -1 or 1
            fb:c_line(x, y_obj + s * EXT_GAP, x, y_dim + s * EXT_OVER, BLACK)
        end

        -- Відступ розмірної лінії від контуру, px (збільшено, щоб підписи не накладались)
        local DIM_OFFSET = 16
        -- Коло 27 міл: розмір над колом, підпис над лінією
        local x27, y27 = _px(r27_cm), _py(r27_cm)
        local top_y = -y27 - DIM_OFFSET
        ext_line(-x27, 0, top_y)
        ext_line(x27, 0, top_y)
        dim_line(-x27, x27, top_y, fmt_mil(2 * r27_cm) .. " MIL", top_y - 9)

        -- Коло 9 міл: розмір під колом 27 міл, підпис під лінією
        -- (щоб не збігався з підписом 27 міл; виносні лінії перетинають коло 27 міл)
        local x9, y9 = _px(big_radius), _py(big_radius)
        local bot_y = y27 + DIM_OFFSET
        ext_line(-x9, 0, bot_y)
        ext_line(x9, 0, bot_y)
        dim_line(-x9, x9, bot_y, fmt_mil(2 * big_radius) .. " MIL", bot_y + 9)
    end

    return fb:to_bmp_1bit()
end
