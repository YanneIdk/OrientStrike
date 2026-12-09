-- Virtual pixel-art canvas (640x360) and 2D world camera.
-- Renders the world into a fixed nearest-neighbor Canvas using push/translate/scale,
-- then letterboxes it onto the window so screen-space HUD renders cleanly afterward.

local Camera = {}
Camera.__index = Camera

Camera.VIRTUAL_WIDTH = 640
Camera.VIRTUAL_HEIGHT = 360

Camera.MODE_FOLLOW = "follow"
Camera.MODE_FREEPAN = "freepan"

local function clamp(val, min_v, max_v)
    if val < min_v then
        return min_v
    elseif val > max_v then
        return max_v
    end
    return val
end

local function round(v)
    if v >= 0.0 then
        return math.floor(v + 0.5)
    else
        return math.ceil(v - 0.5)
    end
end

function Camera.new(init_x, init_y)
    local canvas = nil
    if love and love.graphics and love.graphics.newCanvas then
        canvas = love.graphics.newCanvas(Camera.VIRTUAL_WIDTH, Camera.VIRTUAL_HEIGHT)
        canvas:setFilter("nearest", "nearest")
    end

    local self = {
        x = init_x,
        y = init_y,
        zoom = 1.0,
        mode = Camera.MODE_FOLLOW,
        has_drag_anchor = false,
        drag_anchor_x = 0.0,
        drag_anchor_y = 0.0,
        canvas = canvas,
    }
    return setmetatable(self, Camera)
end

-- Dimensions (w, h) of the world region visible at the current zoom level.
function Camera:visible_world_size()
    local safe_zoom = math.max(self.zoom, 0.1)
    return Camera.VIRTUAL_WIDTH / safe_zoom, Camera.VIRTUAL_HEIGHT / safe_zoom
end

-- Computes aspect-preserving destination rect (dx, dy, dw, dh) on the window for the 640x360 canvas.
function Camera.compute_present_rect(window_w, window_h)
    local virt_w = Camera.VIRTUAL_WIDTH
    local virt_h = Camera.VIRTUAL_HEIGHT
    local scale = math.max(math.min(window_w / virt_w, window_h / virt_h), 0.01)

    local dest_w = round(virt_w * scale)
    local dest_h = round(virt_h * scale)
    local dest_x = math.floor((window_w - dest_w) * 0.5)
    local dest_y = math.floor((window_h - dest_h) * 0.5)

    return dest_x, dest_y, dest_w, dest_h
end

-- Clamps the camera center so the visible viewport does not scroll past bounds.
-- Centers the camera along any axis where the viewport exceeds bounds.
function Camera.clamp_camera_center(tx, ty, vis_w, vis_h, bounds)
    local half_w = vis_w * 0.5
    local half_h = vis_h * 0.5
    local cx, cy

    if bounds.w <= vis_w then
        cx = bounds.x + bounds.w * 0.5
    else
        cx = clamp(tx, bounds.x + half_w, bounds.x + bounds.w - half_w)
    end

    if bounds.h <= vis_h then
        cy = bounds.y + bounds.h * 0.5
    else
        cy = clamp(ty, bounds.y + half_h, bounds.y + bounds.h - half_h)
    end

    return cx, cy
end

-- Converts a window-space pixel drag delta into a Cartesian world-space displacement.
function Camera.screen_delta_to_world_delta(dx, dy, window_w, window_h, vis_w, vis_h)
    local _, _, dest_w, dest_h = Camera.compute_present_rect(window_w, window_h)
    return (dx / dest_w) * vis_w, (dy / dest_h) * vis_h
end

-- Pure helper mapping window coordinates -> virtual canvas -> Cartesian world coordinates.
function Camera.screen_to_world_pure(sx, sy, window_w, window_h, cam_tx, cam_ty, vis_w, vis_h)
    local dest_x, dest_y, dest_w, dest_h = Camera.compute_present_rect(window_w, window_h)
    local u = (sx - dest_x) / dest_w
    local v = (sy - dest_y) / dest_h

    local top_left_x = cam_tx - vis_w * 0.5
    local top_left_y = cam_ty - vis_h * 0.5

    return top_left_x + u * vis_w, top_left_y + v * vis_h
end

-- Pure, GPU-independent state transition for camera lock, right-click drag freepan,
-- left-click snap-back, and arena boundary clamping.
function Camera.step_camera_state(
    cur_x,
    cur_y,
    cur_mode,
    has_anchor,
    anchor_x,
    anchor_y,
    player_x,
    player_y,
    camera_bounds,
    vis_w,
    vis_h,
    input,
    window_w,
    window_h
)
    local pos_x = cur_x
    local pos_y = cur_y
    local mode = cur_mode
    local next_has_anchor = has_anchor
    local next_anchor_x = anchor_x
    local next_anchor_y = anchor_y

    if input.left_mouse_pressed then
        -- Left-click immediately re-locks the camera onto the player.
        mode = Camera.MODE_FOLLOW
        next_has_anchor = false
    elseif input.right_mouse_down then
        if next_has_anchor then
            local sdx = input.mouse_x - next_anchor_x
            local sdy = input.mouse_y - next_anchor_y
            if sdx ~= 0.0 or sdy ~= 0.0 then
                mode = Camera.MODE_FREEPAN
                local wdx, wdy = Camera.screen_delta_to_world_delta(
                    sdx,
                    sdy,
                    window_w,
                    window_h,
                    vis_w,
                    vis_h
                )
                -- Subtract world delta so dragging grabs and pulls the courtyard 1:1 with cursor.
                pos_x = pos_x - wdx
                pos_y = pos_y - wdy
            end
        end
        next_has_anchor = true
        next_anchor_x = input.mouse_x
        next_anchor_y = input.mouse_y
    else
        next_has_anchor = false
    end

    if mode == Camera.MODE_FOLLOW then
        pos_x = player_x
        pos_y = player_y
    end

    local clamped_x, clamped_y = Camera.clamp_camera_center(
        pos_x,
        pos_y,
        vis_w,
        vis_h,
        camera_bounds
    )

    return clamped_x, clamped_y, mode, next_has_anchor, next_anchor_x, next_anchor_y
end

function Camera:update(player_x, player_y, camera_bounds, input, window_w, window_h)
    local vis_w, vis_h = self:visible_world_size()
    local nx, ny, nmode, nhas, nax, nay = Camera.step_camera_state(
        self.x,
        self.y,
        self.mode,
        self.has_drag_anchor,
        self.drag_anchor_x,
        self.drag_anchor_y,
        player_x,
        player_y,
        camera_bounds,
        vis_w,
        vis_h,
        input,
        window_w,
        window_h
    )

    self.x = nx
    self.y = ny
    self.mode = nmode
    self.has_drag_anchor = nhas
    self.drag_anchor_x = nax
    self.drag_anchor_y = nay
end

function Camera:screen_to_world(sx, sy, window_w, window_h)
    local vis_w, vis_h = self:visible_world_size()
    return Camera.screen_to_world_pure(
        sx,
        sy,
        window_w,
        window_h,
        round(self.x),
        round(self.y),
        vis_w,
        vis_h
    )
end

-- Activates the 640x360 pixel canvas and pushes the pixel-snapped world camera transform.
function Camera:begin_world_pass()
    love.graphics.setCanvas(self.canvas)
    love.graphics.clear(18 / 255, 22 / 255, 32 / 255, 1.0)

    love.graphics.push()
    love.graphics.translate(Camera.VIRTUAL_WIDTH * 0.5, Camera.VIRTUAL_HEIGHT * 0.5)
    love.graphics.scale(self.zoom, self.zoom)
    love.graphics.translate(-round(self.x), -round(self.y))
end

-- Pops the camera transform, unbinds the canvas, presents it scaled to the window,
-- and leaves transforms cleanly reset at screen origin for HUD / debug rendering.
function Camera:end_world_pass_and_present()
    love.graphics.pop()
    love.graphics.setCanvas()
    love.graphics.origin()

    love.graphics.clear(16 / 255, 18 / 255, 24 / 255, 1.0)

    local win_w, win_h = love.graphics.getDimensions()
    local dx, dy, dw, dh = Camera.compute_present_rect(win_w, win_h)

    love.graphics.setColor(1.0, 1.0, 1.0, 1.0)
    love.graphics.draw(
        self.canvas,
        dx,
        dy,
        0.0,
        dw / Camera.VIRTUAL_WIDTH,
        dh / Camera.VIRTUAL_HEIGHT
    )
end

return Camera
