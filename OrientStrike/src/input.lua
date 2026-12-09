-- Input polling and 8-directional vector normalization.
-- Converts raw keyboard/mouse hardware states into per-frame gameplay intent.

local Input = {}

-- Edge-triggered latches populated by love.keypressed / love.mousepressed callbacks
-- and consumed once per frame by Input.poll().
local pending = {
    dash_pressed = false,
    toggle_mega = false,
    left_mouse_pressed = false,
    toggle_debug = false,
}

function Input.keypressed(key)
    if key == "space" or key == "lshift" then
        pending.dash_pressed = true
    elseif key == "z" then
        pending.toggle_mega = true
    elseif key == "f3" then
        pending.toggle_debug = true
    end
end

function Input.mousepressed(_x, _y, button)
    if button == 1 then
        pending.left_mouse_pressed = true
    end
end

-- Computes a normalized 8-directional movement vector (dx, dy) from directional booleans.
-- Opposing keys cancel out, and diagonals are normalized to unit length (1.0).
function Input.compute_move_dir(up, down, left, right)
    local raw_x = 0.0
    local raw_y = 0.0

    if left then
        raw_x = raw_x - 1.0
    end
    if right then
        raw_x = raw_x + 1.0
    end
    if up then
        raw_y = raw_y - 1.0
    end
    if down then
        raw_y = raw_y + 1.0
    end

    local len_sq = raw_x * raw_x + raw_y * raw_y
    if len_sq > 1e-8 then
        local inv_len = 1.0 / math.sqrt(len_sq)
        return raw_x * inv_len, raw_y * inv_len
    end

    return 0.0, 0.0
end

-- Returns an idle input snapshot (also convenient for unit tests).
function Input.default_state()
    return {
        move_x = 0.0,
        move_y = 0.0,
        dash_pressed = false,
        toggle_mega = false,
        mouse_x = 0.0,
        mouse_y = 0.0,
        has_aim_click = false,
        aim_screen_x = 0.0,
        aim_screen_y = 0.0,
        left_mouse_pressed = false,
        right_mouse_down = false,
        toggle_debug = false,
    }
end

-- Polls LÖVE input devices and flushes edge-triggered press latches for the current frame.
function Input.poll()
    local is_down = love.keyboard.isDown
    local up = is_down("w") or is_down("up")
    local down = is_down("s") or is_down("down")
    local left = is_down("a") or is_down("left")
    local right = is_down("d") or is_down("right")

    local move_x, move_y = Input.compute_move_dir(up, down, left, right)
    local mx, my = love.mouse.getPosition()
    local left_down = love.mouse.isDown(1)
    local right_down = love.mouse.isDown(2)

    local state = {
        move_x = move_x,
        move_y = move_y,
        dash_pressed = pending.dash_pressed,
        toggle_mega = pending.toggle_mega,
        mouse_x = mx,
        mouse_y = my,
        has_aim_click = left_down,
        aim_screen_x = mx,
        aim_screen_y = my,
        left_mouse_pressed = pending.left_mouse_pressed,
        right_mouse_down = right_down,
        toggle_debug = pending.toggle_debug,
    }

    pending.dash_pressed = false
    pending.toggle_mega = false
    pending.left_mouse_pressed = false
    pending.toggle_debug = false

    return state
end

return Input
