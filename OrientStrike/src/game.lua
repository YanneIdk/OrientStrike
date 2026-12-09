-- Top-level game state orchestration.
-- Coordinates input, player movement/dash/Mega state, camera tracking, particles,
-- Y-sorted 3/4 world rendering inside the 640x360 pixel canvas, and screen-space HUD.

local Arena = require("src.arena")
local Camera = require("src.camera")
local Input = require("src.input")
local Particles = require("src.particles")
local Player = require("src.player")

local Game = {}
Game.__index = Game

local function item_sort_y(item)
    if item.is_player then
        return item.y
    end
    return item.sort_y
end

local function compare_depth(a, b)
    local ay = item_sort_y(a)
    local by = item_sort_y(b)
    if ay == by then
        return a.sort_id < b.sort_id
    end
    return ay < by
end

function Game.new()
    local arena = Arena.new_prototype()
    local spawn_x, spawn_y = arena:spawn_point()
    local player = Player.new(spawn_x, spawn_y)
    local particles = Particles.new()
    local camera = Camera.new(spawn_x, spawn_y)

    -- Assign deterministic tie-breaker IDs so Lua's table.sort is strictly well-ordered.
    for i = 1, #arena.obstacles do
        arena.obstacles[i].sort_id = i
    end
    player.sort_id = #arena.obstacles + 1

    local hud_font = nil
    if love and love.graphics and love.graphics.newFont then
        hud_font = love.graphics.newFont(14)
    end

    local self = {
        arena = arena,
        player = player,
        particles = particles,
        camera = camera,
        elapsed_time = 0.0,
        show_debug = false,
        draw_list = {},
        hud_font = hud_font,
    }
    return setmetatable(self, Game)
end

-- Advances one simulation step in deterministic order:
-- Input -> Player movement/dash/Mega -> Camera -> Particles.
function Game:update(dt)
    self.elapsed_time = self.elapsed_time + dt

    local input = Input.poll()
    if input.toggle_debug then
        self.show_debug = not self.show_debug
    end

    local win_w, win_h = love.graphics.getDimensions()
    local has_aim_world = false
    local aim_world_x, aim_world_y = 0.0, 0.0

    if input.has_aim_click then
        has_aim_world = true
        aim_world_x, aim_world_y = self.camera:screen_to_world(
            input.aim_screen_x,
            input.aim_screen_y,
            win_w,
            win_h
        )
    end

    local pre_x = self.player.x
    local pre_y = self.player.y
    local events = self.player:update(
        input,
        has_aim_world,
        aim_world_x,
        aim_world_y,
        self.arena,
        dt
    )

    self.camera:update(
        self.player.x,
        self.player.y,
        self.arena:camera_bounds(),
        input,
        win_w,
        win_h
    )

    local mega_intensity = self.player:mega_intensity()

    if events.mega_sphere_exploded then
        local cx, cy = self.player:core_center()
        self.particles:spawn_rainbow_explosion(cx, cy)
    end

    if events.hood_fell_off then
        local cx, cy = self.player:core_center()
        self.particles:spawn_falling_hood(cx, cy - 10.0)
    end

    if events.triggered_dash then
        self.particles:spawn_dash_burst(
            pre_x,
            pre_y,
            self.player.dash_dir_x,
            self.player.dash_dir_y,
            self.player.aura_style,
            mega_intensity
        )
    end

    if events.spawned_footstep then
        self.particles:spawn_footstep(
            events.footstep_x,
            events.footstep_y,
            events.footstep_dir_x,
            events.footstep_dir_y,
            events.footstep_is_left,
            events.footstep_intensity
        )
    end

    local vis_w, vis_h = self.camera:visible_world_size()
    local camera_view = {
        x = self.camera.x - vis_w * 0.5,
        y = self.camera.y - vis_h * 0.5,
        w = vis_w,
        h = vis_h,
    }
    local emitter = {
        foot_x = self.player.x,
        foot_y = self.player.y,
        is_moving = self.player.is_moving,
        is_dashing = self.player:is_dashing(),
        style = self.player.aura_style,
        mega_intensity = mega_intensity,
        is_gathering_mega = self.player:is_mega_transforming(),
    }

    self.particles:update(dt, emitter, camera_view)
end

-- Renders the world into the 640x360 pixel canvas, presents it letterboxed to the window,
-- and draws crisp screen-space HUD overlays.
function Game:draw()
    -- 1. World pass inside the 640x360 pixel-art canvas.
    self.camera:begin_world_pass()

    self.arena:draw_ground(self.show_debug)

    -- Ground decals (fading Mega footsteps) sit directly on the flagstones under everything.
    self.particles:draw_layer(Particles.LAYER_GROUND)

    -- 2. Y-sorted pass (painter's algorithm by ground-contact Y).
    local list = self.draw_list
    for i = 1, #self.arena.obstacles do
        list[i] = self.arena.obstacles[i]
    end
    list[#self.arena.obstacles + 1] = self.player
    for i = #self.arena.obstacles + 2, #list do
        list[i] = nil
    end

    table.sort(list, compare_depth)

    for i = 1, #list do
        local item = list[i]
        if item.is_player then
            self.particles:draw_layer(Particles.LAYER_BEHIND)
            self.player:draw(self.elapsed_time, self.show_debug)
        else
            Arena.draw_obstacle(item, self.show_debug)
        end
    end

    -- Foreground aura streaks, Mega swarmers, inward gather, rainbow burst, shockwaves & petals.
    self.particles:draw_layer(Particles.LAYER_FRONT)

    -- 3. Pop camera transform, unbind canvas, reset transform, and upscale to window.
    self.camera:end_world_pass_and_present()

    -- 4. Screen-space HUD overlay.
    self:draw_hud()
end

function Game:draw_hud()
    if self.hud_font then
        love.graphics.setFont(self.hud_font)
    end

    love.graphics.setColor(0.0, 0.0, 0.0, 0.55)
    love.graphics.rectangle("fill", 10.0, 10.0, 760.0, 28.0)

    love.graphics.setColor(0.82, 0.84, 0.88, 1.0)
    love.graphics.print(
        "WASD: Move | Space: Dash | Z: Mega Mode | LMB: Aim/Lock | RMB Drag: Scout | F3: Debug",
        18.0,
        16.0
    )

    local next_y = 44.0

    if self.player.mega_phase == Player.MEGA_ACTIVE then
        local ratio = self.player:mega_intensity()
        love.graphics.setColor(0.05, 0.08, 0.14, 0.78)
        love.graphics.rectangle("fill", 10.0, next_y, 260.0, 28.0)

        love.graphics.setColor(120 / 255, 232 / 255, 1.0, 1.0)
        love.graphics.rectangle("fill", 14.0, next_y + 21.0, 252.0 * ratio, 4.0)

        love.graphics.setColor(0.45, 0.82, 1.0, 1.0)
        love.graphics.print(
            string.format("MEGA AURA: %.1fs (Z to end)", self.player.mega_timer),
            18.0,
            next_y + 4.0
        )
        next_y = next_y + 34.0
    elseif self.player:is_mega_transforming() then
        love.graphics.setColor(0.15, 0.15, 0.22, 0.80)
        love.graphics.rectangle("fill", 10.0, next_y, 220.0, 26.0)

        love.graphics.setColor(1.0, 1.0, 1.0, 1.0)
        love.graphics.print("MEGA AWAKENING...", 18.0, next_y + 5.0)
        next_y = next_y + 32.0
    end

    if self.camera.mode == Camera.MODE_FREEPAN then
        love.graphics.setColor(0.12, 0.08, 0.02, 0.75)
        love.graphics.rectangle("fill", 10.0, next_y, 260.0, 26.0)

        love.graphics.setColor(1.0, 0.80, 0.0, 1.0)
        love.graphics.print("FREE CAM (Left-Click to Lock)", 18.0, next_y + 5.0)
        next_y = next_y + 32.0
    end

    if self.show_debug then
        love.graphics.setColor(0.0, 0.0, 0.0, 0.65)
        love.graphics.rectangle("fill", 10.0, next_y, 370.0, 96.0)

        love.graphics.setColor(0.20, 0.92, 0.35, 1.0)
        love.graphics.print(string.format("FPS: %d", love.timer.getFPS()), 18.0, next_y + 6.0)

        love.graphics.setColor(0.45, 0.82, 1.0, 1.0)
        love.graphics.print(
            string.format("Player pos: (%.1f, %.1f)", self.player.x, self.player.y),
            18.0,
            next_y + 28.0
        )

        love.graphics.setColor(0.99, 0.94, 0.25, 1.0)
        love.graphics.print(
            string.format(
                "Cam (%s): (%.1f, %.1f) | %.1fx",
                self.camera.mode,
                self.camera.x,
                self.camera.y,
                self.camera.zoom
            ),
            18.0,
            next_y + 50.0
        )

        love.graphics.setColor(0.85, 0.75, 1.0, 1.0)
        love.graphics.print(
            string.format("Active particles: %d", self.particles:active_count()),
            18.0,
            next_y + 72.0
        )
    end

    love.graphics.setColor(1.0, 1.0, 1.0, 1.0)
end

return Game
