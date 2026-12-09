-- Controllable player state, movement, dash, Mega Evolution state machine, and warrior rendering.
-- Keeps player state flat and readable rather than deeply nested sub-tables.

local Collision = require("src.collision")

local Player = {}
Player.__index = Player

local WALK_SPEED = 175.0
local DASH_SPEED = 580.0
local DASH_DURATION = 0.14
local DASH_COOLDOWN = 0.75
-- Maximum displacement per collision solver sub-step so fast dashes never tunnel through walls.
local MAX_COLLISION_STEP = 8.0

local MEGA_GATHER_DURATION = 0.42
local MEGA_SPHERE_DURATION = 0.34
local MEGA_ACTIVE_DURATION = 30.0
local FOOTSTEP_STRIDE_DIST = 11.0

Player.MEGA_INACTIVE = "inactive"
Player.MEGA_GATHERING = "gathering"
Player.MEGA_COCOON = "cocoon_sphere"
Player.MEGA_ACTIVE = "active"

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

local function try_normalize(vx, vy)
    local len_sq = vx * vx + vy * vy
    if len_sq > 1e-8 then
        local inv = 1.0 / math.sqrt(len_sq)
        return vx * inv, vy * inv
    end
    return nil, nil
end

local function move_with_collisions(start_x, start_y, disp_x, disp_y, radius, bounds, obstacles)
    local dist = math.sqrt(disp_x * disp_x + disp_y * disp_y)
    if dist <= 1e-6 then
        return Collision.resolve_world_collisions(start_x, start_y, radius, bounds, obstacles)
    end

    local steps = math.ceil(dist / MAX_COLLISION_STEP)
    local step_dx = disp_x / steps
    local step_dy = disp_y / steps
    local px = start_x
    local py = start_y

    for _ = 1, steps do
        px, py = Collision.resolve_world_collisions(
            px + step_dx,
            py + step_dy,
            radius,
            bounds,
            obstacles
        )
    end

    return px, py
end

local function fill_rect(x, y, w, h, c)
    love.graphics.setColor(c[1], c[2], c[3], c[4] or 1.0)
    love.graphics.rectangle("fill", x, y, w, h)
end

function Player.new(spawn_x, spawn_y)
    local self = {
        is_player = true,
        x = spawn_x,
        y = spawn_y,
        radius = 10.0,
        speed = WALK_SPEED,
        facing_x = 0.0,
        facing_y = 1.0,
        is_moving = false,
        -- Once the player aims with a mouse click, WASD movement no longer overwrites facing.
        has_manual_aim = false,

        -- Flat dash state
        dash_active_timer = 0.0,
        dash_cooldown_timer = 0.0,
        dash_dir_x = 0.0,
        dash_dir_y = 1.0,

        -- Aura & Mega Evolution state
        aura_style = "base_light_blue",
        mega_phase = Player.MEGA_INACTIVE,
        mega_timer = 0.0,
        step_dist_accum = 0.0,
        left_foot_next = true,
        -- Unhooded in base form; puts hood on during Mega Evolution and drops it when Mega ends.
        hood_on = false,
    }
    return setmetatable(self, Player)
end

function Player:sort_y()
    return self.y
end

function Player:core_center()
    return self.x, self.y - 16.0
end

function Player:is_dashing()
    return self.dash_active_timer > 0.0
end

function Player:can_dash()
    return self.dash_cooldown_timer <= 0.0 and not self:is_dashing()
end

function Player:dash_cooldown_fraction()
    if self.dash_cooldown_timer > 0.0 then
        return clamp(1.0 - self.dash_cooldown_timer / DASH_COOLDOWN, 0.0, 1.0)
    end
    return nil
end

function Player:mega_intensity()
    if self.mega_phase == Player.MEGA_ACTIVE then
        return clamp(self.mega_timer / MEGA_ACTIVE_DURATION, 0.0, 1.0)
    end
    return 0.0
end

function Player:is_mega_transforming()
    return self.mega_phase == Player.MEGA_GATHERING or self.mega_phase == Player.MEGA_COCOON
end

-- Advances movement, dash, Mega Evolution phases, and collision resolution.
function Player:update(input, has_aim_world, aim_world_x, aim_world_y, arena, dt)
    local events = {
        triggered_dash = false,
        mega_sphere_exploded = false,
        hood_fell_off = false,
        spawned_footstep = false,
        footstep_x = 0.0,
        footstep_y = 0.0,
        footstep_dir_x = 0.0,
        footstep_dir_y = 0.0,
        footstep_is_left = true,
        footstep_intensity = 0.0,
    }

    -- 1. Handle Z key toggle for Mega Evolution preview mode.
    if input.toggle_mega then
        if self.mega_phase == Player.MEGA_INACTIVE then
            self.mega_phase = Player.MEGA_GATHERING
            self.mega_timer = 0.0
        elseif self.mega_phase == Player.MEGA_ACTIVE then
            if self.hood_on then
                self.hood_on = false
                events.hood_fell_off = true
            end
            self.mega_phase = Player.MEGA_INACTIVE
            self.mega_timer = 0.0
        else
            self.mega_phase = Player.MEGA_INACTIVE
            self.mega_timer = 0.0
        end
    end

    -- 2. Step the Mega Evolution state machine.
    if self.mega_phase == Player.MEGA_GATHERING then
        local next_t = self.mega_timer + dt
        if next_t >= MEGA_GATHER_DURATION then
            self.mega_phase = Player.MEGA_COCOON
            self.mega_timer = next_t - MEGA_GATHER_DURATION
        else
            self.mega_timer = next_t
        end
    elseif self.mega_phase == Player.MEGA_COCOON then
        local next_t = self.mega_timer + dt
        if next_t >= MEGA_SPHERE_DURATION then
            events.mega_sphere_exploded = true
            self.hood_on = true
            self.mega_phase = Player.MEGA_ACTIVE
            self.mega_timer = MEGA_ACTIVE_DURATION
            self.step_dist_accum = 0.0
            self.left_foot_next = true
        else
            self.mega_timer = next_t
        end
    elseif self.mega_phase == Player.MEGA_ACTIVE then
        local next_rem = self.mega_timer - dt
        if next_rem <= 0.0 then
            if self.hood_on then
                self.hood_on = false
                events.hood_fell_off = true
            end
            self.mega_phase = Player.MEGA_INACTIVE
            self.mega_timer = 0.0
        else
            self.mega_timer = next_rem
        end
    end

    -- 3. Tick dash timers. Pause movement briefly while encased inside the cocoon transformation.
    self.dash_active_timer = math.max(self.dash_active_timer - dt, 0.0)
    self.dash_cooldown_timer = math.max(self.dash_cooldown_timer - dt, 0.0)

    local prev_x = self.x
    local prev_y = self.y

    if self:is_mega_transforming() then
        self.is_moving = false
    else
        if input.dash_pressed and self:can_dash() then
            local raw_dx = input.move_x
            local raw_dy = input.move_y
            if raw_dx == 0.0 and raw_dy == 0.0 then
                raw_dx = self.facing_x
                raw_dy = self.facing_y
            end

            local ux, uy = try_normalize(raw_dx, raw_dy)
            if ux then
                self.dash_dir_x = ux
                self.dash_dir_y = uy
                self.dash_active_timer = DASH_DURATION
                self.dash_cooldown_timer = DASH_COOLDOWN
                events.triggered_dash = true
                if not self.has_manual_aim then
                    self.facing_x = ux
                    self.facing_y = uy
                end
            end
        end

        -- Slight agility boost (up to +15%) at peak Mega Mode that tapers off over 30s.
        local speed_mult = 1.0 + 0.15 * self:mega_intensity()
        local vel_x, vel_y
        if self:is_dashing() then
            vel_x = self.dash_dir_x * DASH_SPEED
            vel_y = self.dash_dir_y * DASH_SPEED
        else
            local move_speed = self.speed * speed_mult
            vel_x = input.move_x * move_speed
            vel_y = input.move_y * move_speed
        end

        local disp_x = vel_x * dt
        local disp_y = vel_y * dt
        self.is_moving = (disp_x * disp_x + disp_y * disp_y) > 1e-6

        self.x, self.y = move_with_collisions(
            self.x,
            self.y,
            disp_x,
            disp_y,
            self.radius,
            arena.bounds,
            arena:obstacle_footprints()
        )
    end

    -- 4. Emit alternating fading footsteps when moving during Active Mega Mode.
    local trav_x = self.x - prev_x
    local trav_y = self.y - prev_y
    local trav_dist = math.sqrt(trav_x * trav_x + trav_y * trav_y)

    if self.mega_phase == Player.MEGA_ACTIVE and trav_dist > 1e-4 then
        self.step_dist_accum = self.step_dist_accum + trav_dist
        if self.step_dist_accum >= FOOTSTEP_STRIDE_DIST then
            self.step_dist_accum = self.step_dist_accum % FOOTSTEP_STRIDE_DIST
            events.spawned_footstep = true
            events.footstep_x = self.x
            events.footstep_y = self.y
            events.footstep_dir_x = trav_x / trav_dist
            events.footstep_dir_y = trav_y / trav_dist
            events.footstep_is_left = self.left_foot_next
            events.footstep_intensity = self:mega_intensity()
            self.left_foot_next = not self.left_foot_next
        end
    end

    -- 5. Update facing from mouse-click aim (or movement before first click).
    if has_aim_world then
        local ax, ay = try_normalize(aim_world_x - self.x, aim_world_y - self.y)
        if ax then
            self.facing_x = ax
            self.facing_y = ay
            self.has_manual_aim = true
        end
    elseif not self.has_manual_aim and (input.move_x ~= 0.0 or input.move_y ~= 0.0) then
        self.facing_x = input.move_x
        self.facing_y = input.move_y
    end

    return events
end

local BASE_PALETTE = {
    outline = { 14 / 255, 16 / 255, 24 / 255, 1.0 },
    robe_dark = { 28 / 255, 36 / 255, 54 / 255, 1.0 },
    robe_mid = { 44 / 255, 58 / 255, 84 / 255, 1.0 },
    silk_ivory = { 226 / 255, 238 / 255, 245 / 255, 1.0 },
    jade_trim = { 68 / 255, 196 / 255, 204 / 255, 1.0 },
    armor_silver = { 186 / 255, 198 / 255, 216 / 255, 1.0 },
    sash_crimson = { 186 / 255, 46 / 255, 62 / 255, 1.0 },
    gold_clasp = { 236 / 255, 196 / 255, 98 / 255, 1.0 },
    qi_cyan = { 145 / 255, 238 / 255, 255 / 255, 1.0 },
    armor_shade = { 116 / 255, 128 / 150 * (150 / 255), 150 / 255, 1.0 },
    skin = { 246 / 255, 214 / 255, 188 / 255, 1.0 },
    hair_ink = { 22 / 255, 24 / 255, 34 / 255, 1.0 },
    white = { 1.0, 1.0, 1.0, 1.0 },
}
BASE_PALETTE.armor_shade = { 116 / 255, 128 / 255, 150 / 255, 1.0 }

local MEGA_PALETTE = {
    outline = BASE_PALETTE.outline,
    robe_dark = { 218 / 255, 226 / 255, 238 / 255, 1.0 },
    robe_mid = { 238 / 255, 242 / 255, 248 / 255, 1.0 },
    silk_ivory = { 252 / 255, 252 / 255, 1.0, 1.0 },
    jade_trim = { 128 / 255, 244 / 255, 1.0, 1.0 },
    armor_silver = { 246 / 255, 248 / 255, 252 / 255, 1.0 },
    sash_crimson = { 1.0, 118 / 255, 138 / 255, 1.0 },
    gold_clasp = { 1.0, 234 / 255, 140 / 255, 1.0 },
    qi_cyan = BASE_PALETTE.qi_cyan,
    armor_shade = BASE_PALETTE.armor_shade,
    skin = BASE_PALETTE.skin,
    hair_ink = BASE_PALETTE.hair_ink,
    white = BASE_PALETTE.white,
}

local DASH_GHOSTS = {
    { dist = 18.0, alpha = 0.16 },
    { dist = 12.0, alpha = 0.28 },
    { dist = 6.0, alpha = 0.44 },
}

-- Draws the Pokémon Mega Evolution-style radiant White Aura Sphere cocoon right before detonation.
function Player:draw_cocoon_sphere(foot_x, foot_y, elapsed)
    local t = clamp(elapsed / MEGA_SPHERE_DURATION, 0.0, 1.0)
    local jitter_x = 0.0
    if t > 0.55 then
        jitter_x = round(math.sin(elapsed * 65.0) * 1.4)
    end
    local cx = foot_x + jitter_x
    local cy = foot_y - 16.0
    local pulse = math.sin(elapsed * 32.0) * 1.8

    -- Ground light reflection pool beneath the levitating sphere
    love.graphics.setColor(0.85, 0.97, 1.0, 0.48)
    love.graphics.ellipse("fill", foot_x, foot_y, 16.0 + t * 5.0, 6.0 + t * 2.0)

    -- Layered concentric aura sphere: outer prismatic rim -> ice-cyan shell -> blinding white core
    love.graphics.setColor(0.65, 0.92, 1.0, 0.30 + 0.25 * t)
    love.graphics.circle("fill", cx, cy, 21.0 + pulse)

    love.graphics.setColor(0.88, 0.98, 1.0, 0.78)
    love.graphics.circle("fill", cx, cy, 16.5 + pulse * 0.5)

    love.graphics.setColor(1.0, 1.0, 1.0, 1.0)
    love.graphics.circle("fill", cx, cy, 13.0 + t * 2.0)

    -- Cross-gleam starflare stretching out just before the rainbow explosion
    if t > 0.45 then
        local flare_t = (t - 0.45) / 0.55
        local span = round(18.0 + flare_t * 26.0)
        love.graphics.rectangle("fill", cx - span, cy - 1.0, span * 2.0, 2.0)
        love.graphics.rectangle("fill", cx - 1.0, cy - span, 2.0, span * 2.0)
    end
end

-- Renders the tall xianxia warrior, or morphs into the glowing White Aura Sphere during cocoon phase.
function Player:draw(elapsed_time, show_debug_collider)
    local foot_x = round(self.x)
    local foot_y = round(self.y)

    if self.mega_phase == Player.MEGA_COCOON then
        self:draw_cocoon_sphere(foot_x, foot_y, self.mega_timer)
        return
    end

    local fx = self.facing_x
    local fy = self.facing_y
    local mega_intensity = self:mega_intensity()

    -- Luminous spirit afterimages trailing behind the tall silhouette during a dash
    if self:is_dashing() then
        for i = 1, #DASH_GHOSTS do
            local g_cfg = DASH_GHOSTS[i]
            local gx = round(foot_x - self.dash_dir_x * g_cfg.dist)
            local gy = round(foot_y - self.dash_dir_y * g_cfg.dist)
            love.graphics.setColor(0.42, 0.88, 1.0, g_cfg.alpha)
            love.graphics.rectangle("fill", gx - 5.0, gy - 13.0, 10.0, 11.0)
            love.graphics.rectangle("fill", gx - 6.0, gy - 22.0, 12.0, 9.0)
            love.graphics.rectangle("fill", gx - 3.0, gy - 30.0, 6.0, 8.0)
        end
    end

    -- Idle & movement animation signals
    local breath = 0.0
    if self.is_moving then
        breath = math.floor(math.abs(math.sin(elapsed_time * 12.0)) * 1.5)
    elseif math.sin(elapsed_time * 2.6) > 0.35 then
        breath = 1.0
    end

    local stride = 0.0
    if self.is_moving then
        if math.sin(elapsed_time * 12.0) >= 0.0 then
            stride = 1.0
        else
            stride = -1.0
        end
    end

    local robe_sway = round(math.sin(elapsed_time * 3.2) * 1.35)
    local sleeve_float = 0.0
    if not self.is_moving and math.sin(elapsed_time * 2.6 + 0.8) > 0.2 then
        sleeve_float = 1.0
    end

    -- Ground shadow & pulsing Qi foot halo (amplified in Mega Mode)
    local base_pulse = 0.16 + 0.08 * math.sin(elapsed_time * 3.5)
    local halo_alpha = clamp(base_pulse + mega_intensity * 0.28, 0.0, 0.65)
    love.graphics.setColor(0.45 + 0.45 * mega_intensity, 0.90, 1.0, halo_alpha)
    love.graphics.ellipse(
        "fill",
        foot_x,
        foot_y,
        11.0 + mega_intensity * 4.0,
        5.0 + mega_intensity * 1.5
    )

    love.graphics.setColor(0.0, 0.0, 0.0, 0.42)
    love.graphics.rectangle("fill", foot_x - 6.0, foot_y - 1.0, 12.0, 3.0)
    love.graphics.rectangle("fill", foot_x - 7.0, foot_y, 14.0, 1.0)

    -- Soft radiant Mega Mode body back-glow fading smoothly over 30s
    if mega_intensity > 0.01 then
        love.graphics.setColor(0.82, 0.96, 1.0, 0.22 * mega_intensity)
        love.graphics.circle(
            "fill",
            foot_x,
            foot_y - 16.0,
            13.0 + math.sin(elapsed_time * 8.0) * 1.5
        )
    end

    local pal = mega_intensity > 0.0 and MEGA_PALETTE or BASE_PALETTE
    local hem_y = foot_y - 13.0
    local waist_y = foot_y - 15.0 - breath
    local chest_y = waist_y - 7.0
    local head_y = chest_y - 7.0

    -- 0. Folded hood collar resting on the upper back when unhooded and facing North
    if not self.hood_on and fy < -0.45 then
        fill_rect(foot_x - 5.0, chest_y - 2.0, 10.0, 4.0, pal.outline)
        fill_rect(foot_x - 4.0, chest_y - 1.0, 8.0, 2.0, pal.robe_dark)
    end

    -- 1. Boots & Armored Greaves
    local left_boot_y = foot_y - 4.0 - math.max(stride, 0.0)
    local right_boot_y = foot_y - 4.0 - math.max(-stride, 0.0)
    fill_rect(foot_x - 4.0, left_boot_y - 1.0, 3.0, 5.0, pal.outline)
    fill_rect(foot_x - 4.0, left_boot_y, 3.0, 3.0, pal.robe_dark)
    fill_rect(foot_x - 4.0, left_boot_y, 2.0, 1.0, pal.armor_shade)

    fill_rect(foot_x + 1.0, right_boot_y - 1.0, 3.0, 5.0, pal.outline)
    fill_rect(foot_x + 1.0, right_boot_y, 3.0, 3.0, pal.robe_dark)
    fill_rect(foot_x + 2.0, right_boot_y, 2.0, 1.0, pal.armor_shade)

    -- 2. Long Split Martial Lower Robe
    fill_rect(foot_x - 6.0 + robe_sway * 0.5, hem_y + 4.0, 12.0, 6.0, pal.outline)
    fill_rect(foot_x - 5.0, hem_y - 1.0, 10.0, 10.0, pal.outline)
    fill_rect(foot_x - 4.0, hem_y, 8.0, 8.0, pal.robe_dark)
    fill_rect(foot_x - 5.0 + robe_sway, hem_y + 4.0, 10.0, 5.0, pal.robe_dark)

    if fy >= -0.45 then
        local pleat_x = round(foot_x - 1.0 + round(fx * 1.5) + robe_sway * 0.5)
        fill_rect(pleat_x, hem_y + 1.0, 2.0, 8.0, pal.silk_ivory)
        fill_rect(pleat_x, hem_y + 7.0, 2.0, 2.0, pal.jade_trim)
        fill_rect(round(foot_x + robe_sway), hem_y, 1.0, 6.0, pal.sash_crimson)
    else
        fill_rect(foot_x - 4.0, hem_y, 8.0, 8.0, pal.robe_mid)
        fill_rect(round(foot_x - 1.0 + robe_sway), hem_y + 1.0, 2.0, 7.0, pal.jade_trim)
    end

    -- 3. Cinched High Waist Sash
    fill_rect(foot_x - 5.0, waist_y - 1.0, 10.0, 4.0, pal.outline)
    fill_rect(foot_x - 4.0, waist_y, 8.0, 2.0, pal.sash_crimson)
    fill_rect(foot_x - 1.0 + round(fx * 1.5), waist_y, 2.0, 2.0, pal.gold_clasp)

    -- 4. Broad Armored Torso, Pauldrons & Flowing Sleeves
    fill_rect(foot_x - 6.0, chest_y - 1.0, 12.0, 9.0, pal.outline)
    fill_rect(foot_x - 5.0, chest_y, 10.0, 7.0, pal.robe_mid)

    fill_rect(foot_x - 8.0, chest_y - 1.0, 4.0, 4.0, pal.outline)
    fill_rect(foot_x + 4.0, chest_y - 1.0, 4.0, 4.0, pal.outline)
    fill_rect(foot_x - 7.0, chest_y, 3.0, 2.0, pal.armor_silver)
    fill_rect(foot_x + 4.0, chest_y, 3.0, 2.0, pal.armor_silver)

    local left_sleeve_y = chest_y + 2.0 + stride - sleeve_float
    local right_sleeve_y = chest_y + 2.0 - stride - sleeve_float
    fill_rect(foot_x - 8.0, left_sleeve_y, 3.0, 6.0, pal.outline)
    fill_rect(foot_x - 7.0, left_sleeve_y + 1.0, 2.0, 4.0, pal.robe_dark)
    fill_rect(foot_x - 7.0, left_sleeve_y + 5.0, 2.0, 1.0, pal.skin)

    fill_rect(foot_x + 5.0, right_sleeve_y, 3.0, 6.0, pal.outline)
    fill_rect(foot_x + 5.0, right_sleeve_y + 1.0, 2.0, 4.0, pal.robe_dark)
    fill_rect(foot_x + 5.0, right_sleeve_y + 5.0, 2.0, 1.0, pal.skin)

    if not self.is_moving and math.sin(elapsed_time * 4.2) > -0.2 then
        local hand_qi_x = fx >= 0.0 and (foot_x + 6.0) or (foot_x - 8.0)
        fill_rect(hand_qi_x, right_sleeve_y + 4.0, 1.0, 1.0, pal.qi_cyan)
    end

    if fy >= -0.45 then
        local collar_shift = round(fx * 1.5)
        fill_rect(foot_x - 3.0 + collar_shift, chest_y, 6.0, 2.0, pal.silk_ivory)
        fill_rect(foot_x - 2.0 + collar_shift, chest_y + 2.0, 4.0, 2.0, pal.jade_trim)
        fill_rect(foot_x - 1.0 + collar_shift, chest_y + 4.0, 2.0, 3.0, pal.armor_silver)
    else
        fill_rect(foot_x - 3.0, chest_y + 1.0, 6.0, 5.0, pal.armor_shade)
    end

    -- 5. Head: Unhooded masculine warrior hair in base form, sculpted off-white hood in Mega Mode
    if self.hood_on then
        fill_rect(foot_x - 6.0, chest_y - 2.0, 12.0, 3.0, pal.outline)
        fill_rect(foot_x - 5.0, chest_y - 1.0, 10.0, 2.0, pal.robe_dark)

        fill_rect(foot_x - 5.0, head_y - 3.0, 10.0, 11.0, pal.outline)
        fill_rect(foot_x - 4.0, head_y - 2.0, 8.0, 9.0, pal.robe_dark)
        fill_rect(foot_x - 2.0, head_y - 4.0, 4.0, 2.0, pal.outline)
        fill_rect(foot_x - 1.0, head_y - 3.0, 2.0, 2.0, pal.robe_mid)

        if fy < -0.45 then
            fill_rect(foot_x - 4.0, head_y - 1.0, 8.0, 8.0, pal.robe_mid)
            fill_rect(foot_x - 1.0, head_y, 2.0, 6.0, pal.jade_trim)
        elseif math.abs(fy) <= 0.45 then
            if fx >= 0.0 then
                fill_rect(foot_x + 1.0, head_y + 1.0, 3.0, 5.0, pal.skin)
                fill_rect(foot_x + 1.0, head_y + 1.0, 3.0, 1.0, pal.outline)
                fill_rect(foot_x + 2.0, head_y + 3.0, 2.0, 1.0, pal.outline)
                fill_rect(foot_x + 4.0, head_y - 1.0, 1.0, 7.0, pal.jade_trim)
            else
                fill_rect(foot_x - 4.0, head_y + 1.0, 3.0, 5.0, pal.skin)
                fill_rect(foot_x - 4.0, head_y + 1.0, 3.0, 1.0, pal.outline)
                fill_rect(foot_x - 4.0, head_y + 3.0, 2.0, 1.0, pal.outline)
                fill_rect(foot_x - 5.0, head_y - 1.0, 1.0, 7.0, pal.jade_trim)
            end
        else
            local look_x = round(fx * 1.2)
            fill_rect(foot_x - 3.0, head_y + 2.0, 6.0, 5.0, pal.skin)
            fill_rect(foot_x - 3.0, head_y + 1.0, 6.0, 1.0, pal.outline)
            fill_rect(foot_x - 4.0, head_y - 1.0, 1.0, 7.0, pal.jade_trim)
            fill_rect(foot_x + 3.0, head_y - 1.0, 1.0, 7.0, pal.jade_trim)
            fill_rect(foot_x - 2.0 + look_x, head_y + 3.0, 1.0, 2.0, pal.outline)
            fill_rect(foot_x + 1.0 + look_x, head_y + 3.0, 1.0, 2.0, pal.outline)
        end
    else
        fill_rect(foot_x - 4.0, head_y - 1.0, 8.0, 9.0, pal.outline)

        local knot_shift = round(-fx * 0.6)
        fill_rect(foot_x - 3.0 + knot_shift, head_y - 5.0, 6.0, 5.0, pal.outline)
        fill_rect(foot_x - 2.0 + knot_shift, head_y - 4.0, 4.0, 3.0, pal.hair_ink)
        fill_rect(foot_x - 2.0 + knot_shift, head_y - 2.0, 4.0, 1.0, pal.armor_silver)
        fill_rect(
            foot_x - 3.0 + knot_shift,
            head_y - 3.0,
            6.0,
            1.0,
            mega_intensity > 0.25 and pal.white or pal.qi_cyan
        )

        if fy < -0.45 then
            fill_rect(foot_x - 3.0, head_y, 6.0, 6.0, pal.hair_ink)
            fill_rect(foot_x - 3.0, head_y + 6.0, 6.0, 1.0, pal.skin)
        elseif math.abs(fy) <= 0.45 then
            fill_rect(foot_x - 3.0, head_y, 6.0, 7.0, pal.skin)
            fill_rect(foot_x - 3.0, head_y, 6.0, 2.0, pal.hair_ink)
            if fx >= 0.0 then
                fill_rect(foot_x - 3.0, head_y + 1.0, 2.0, 4.0, pal.hair_ink)
                fill_rect(foot_x + 1.0, head_y + 3.0, 2.0, 1.0, pal.outline)
            else
                fill_rect(foot_x + 1.0, head_y + 1.0, 2.0, 4.0, pal.hair_ink)
                fill_rect(foot_x - 3.0, head_y + 3.0, 2.0, 1.0, pal.outline)
            end
        else
            local look_x = round(fx * 1.2)
            fill_rect(foot_x - 3.0, head_y, 6.0, 7.0, pal.skin)
            fill_rect(foot_x - 3.0, head_y, 6.0, 2.0, pal.hair_ink)
            fill_rect(foot_x - 3.0, head_y + 2.0, 1.0, 3.0, pal.hair_ink)
            fill_rect(foot_x + 2.0, head_y + 2.0, 1.0, 3.0, pal.hair_ink)
            fill_rect(foot_x - 2.0 + look_x, head_y + 3.0, 1.0, 2.0, pal.outline)
            fill_rect(foot_x + 1.0 + look_x, head_y + 3.0, 1.0, 2.0, pal.outline)
        end
    end

    -- Phase 1 of Mega Evolution: tightening white light shell enveloping the warrior
    if self.mega_phase == Player.MEGA_GATHERING then
        local t = clamp(self.mega_timer / MEGA_GATHER_DURATION, 0.0, 1.0)
        local cx = foot_x
        local cy = foot_y - 16.0
        local ring_radius = 44.0 * (1.0 - t) + 14.0 * t

        love.graphics.setColor(1.0, 1.0, 1.0, 0.35 + 0.60 * t)
        love.graphics.setLineWidth(2.0)
        love.graphics.circle("line", cx, cy, ring_radius)
        love.graphics.setLineWidth(1.0)

        love.graphics.setColor(1.0, 1.0, 1.0, 0.72 * t * t)
        love.graphics.circle("fill", cx, cy, 16.0 * t)
    end

    -- Ground-plane spiritual jade aim indicator
    local pip_x = round(foot_x + fx * (self.radius + 6.0))
    local pip_y = round(foot_y + fy * (self.radius + 6.0))
    fill_rect(pip_x - 2.0, pip_y - 2.0, 5.0, 5.0, pal.outline)
    fill_rect(pip_x - 1.0, pip_y - 1.0, 3.0, 3.0, pal.jade_trim)
    fill_rect(pip_x, pip_y, 1.0, 1.0, pal.qi_cyan)

    -- Dash recovery mini-bar below boots
    local cd_progress = self:dash_cooldown_fraction()
    if cd_progress then
        local bar_w = 14.0
        local fill_w = round(bar_w * cd_progress)
        fill_rect(foot_x - 7.0, foot_y + 4.0, bar_w, 3.0, pal.outline)
        fill_rect(foot_x - 6.0, foot_y + 5.0, math.max(fill_w - 2.0, 0.0), 1.0, pal.qi_cyan)
    end

    if show_debug_collider then
        love.graphics.setColor(0.40, 0.75, 1.0, 1.0)
        love.graphics.setLineWidth(1.0)
        love.graphics.circle("line", self.x, self.y, self.radius)

        love.graphics.setColor(0.99, 0.98, 0.0, 1.0)
        love.graphics.line(
            self.x,
            self.y,
            self.x + self.facing_x * 22.0,
            self.y + self.facing_y * 22.0
        )
    end
end

return Player
