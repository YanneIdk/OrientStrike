-- Particle effects, Mega Evolution choreography, fading footsteps, and spiritual auras.
--
-- Architecture:
-- 1. Native LÖVE emitters (love.graphics.newParticleSystem) handle high-volume streams & bursts:
--    - Vertical 1px straight-up spiritual aura streaks (Behind + Front layers)
--    - Tiny 1x1 white swarming sparks during Active Mega Mode (Behind + Front layers)
--    - 360-degree prismatic rainbow detonation burst + white core shards (Front layer)
--    - Directional dash burst trail (Behind layer)
--    - Drifting cherry-blossom petals across the courtyard viewport (Front layer)
-- 2. Simple Lua lists handle the 4 choreographed effects not natively modeled by ParticleSystem:
--    - Expanding geometric shockwave rings (circle outlines with quadratic ease-out)
--    - Alternating left/right directional boot footsteps on the Ground layer
--    - Inward-converging white gather motes aimed at a moving core point
--    - Fluttering falling hood cloth piece with horizontal sine-wave sway

local Particles = {}
Particles.__index = Particles

Particles.LAYER_GROUND = "ground"
Particles.LAYER_BEHIND = "behind"
Particles.LAYER_FRONT = "front"

local TAU = math.pi * 2.0
local atan2 = math.atan2 or math.atan

-- Pre-battle Path aura profiles (matches Inspiration.md roadmap).
local AURA_PROFILES = {
    base_light_blue = {
        core = { 115 / 255, 222 / 255, 1.0, 245 / 255 },
        accent = { 205 / 255, 248 / 255, 1.0, 1.0 },
        idle_rate = 18.0,
        move_rate = 30.0,
        rise_min = 23.0,
        rise_max = 42.0,
    },
    ultra_instinct = {
        core = { 42 / 255, 46 / 255, 58 / 255, 245 / 255 },
        accent = { 210 / 255, 220 / 255, 238 / 255, 1.0 },
        idle_rate = 28.0,
        move_rate = 45.0,
        rise_min = 30.0,
        rise_max = 54.0,
    },
    hyper_speed = {
        core = { 95 / 255, 232 / 255, 1.0, 1.0 },
        accent = { 1.0, 226 / 255, 92 / 255, 1.0 },
        idle_rate = 36.0,
        move_rate = 60.0,
        rise_min = 36.0,
        rise_max = 66.0,
    },
    crimson_tank = {
        core = { 224 / 255, 48 / 255, 58 / 255, 245 / 255 },
        accent = { 1.0, 138 / 255, 92 / 255, 1.0 },
        idle_rate = 24.0,
        move_rate = 38.0,
        rise_min = 22.0,
        rise_max = 40.0,
    },
}

local RAINBOW_PALETTE = {
    { 1.00, 0.28, 0.38 }, -- Ruby Crimson
    { 1.00, 0.60, 0.22 }, -- Solar Tangerine
    { 1.00, 0.91, 0.31 }, -- Imperial Gold
    { 0.30, 0.96, 0.60 }, -- Jade Emerald
    { 0.32, 0.89, 1.00 }, -- Sky Cyan
    { 0.54, 0.50, 1.00 }, -- Astral Indigo
    { 0.94, 0.42, 1.00 }, -- Prismatic Violet
}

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

-- Lightweight deterministic LCG fallback when love.math is unavailable (e.g. CLI unit tests).
local function make_rng()
    if love and love.math and love.math.newRandomGenerator then
        local gen = love.math.newRandomGenerator(0xA51CE042)
        return function(min_v, max_v)
            local r = gen:random()
            if min_v then
                return min_v + (max_v - min_v) * r
            end
            return r
        end
    else
        local state = 2770133058
        return function(min_v, max_v)
            state = (state * 1664525 + 1013904223) % 4294967296
            local r = state / 4294967296
            if min_v then
                return min_v + (max_v - min_v) * r
            end
            return r
        end
    end
end

-- Builds tiny procedural pixel-art Image textures so ParticleSystems need no external PNGs.
local function make_pixel_texture(w, h, pixel_fn)
    local data = love.image.newImageData(w, h)
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local r, g, b, a = pixel_fn(x, y)
            data:setPixel(x, y, r, g, b, a)
        end
    end
    local img = love.graphics.newImage(data)
    img:setFilter("nearest", "nearest")
    return img
end

-- Configures a vertical 1px-wide spiritual aura emitter that rises strictly straight upward
-- (zero angular spread, zero horizontal acceleration, no bubble-like horizontal wobble).
local function create_aura_streak_ps(streak_img)
    local ps = love.graphics.newParticleSystem(streak_img, 256)
    ps:setEmissionArea("uniform", 8.0, 12.0, 0.0, false)
    ps:setDirection(-math.pi * 0.5)
    ps:setSpread(0.0)
    ps:setSpeed(23.0, 42.0)
    ps:setLinearAcceleration(0.0, 0.0, 0.0, 0.0)
    ps:setParticleLifetime(0.38, 0.70)
    ps:setSizes(1.0)
    ps:setOffset(0.0, 0.0)
    ps:setRotation(0.0, 0.0)
    ps:setSpin(0.0, 0.0)
    ps:setEmissionRate(9.0)
    return ps
end

-- Configures a tiny 1x1 white swarming emitter active only during Mega Mode.
local function create_mega_swarmer_ps(pixel_1x1)
    local ps = love.graphics.newParticleSystem(pixel_1x1, 192)
    ps:setEmissionArea("uniform", 10.0, 13.0, 0.0, false)
    ps:setDirection(-math.pi * 0.5)
    ps:setSpread(math.pi * 0.9)
    ps:setSpeed(8.0, 26.0)
    ps:setTangentialAcceleration(-42.0, 42.0)
    ps:setRadialAcceleration(-28.0, -6.0)
    ps:setParticleLifetime(0.40, 0.75)
    ps:setSizes(1.0)
    ps:setOffset(0.0, 0.0)
    ps:setColors(
        1.0, 1.0, 1.0, 0.0,
        1.0, 1.0, 1.0, 0.92,
        1.0, 1.0, 1.0, 0.65,
        1.0, 1.0, 1.0, 0.0
    )
    ps:setEmissionRate(0.0)
    return ps
end

-- Configures one color channel of the 360-degree Mega Aura Sphere detonation burst.
local function create_explosion_ps(pixel_2x2, r, g, b)
    local ps = love.graphics.newParticleSystem(pixel_2x2, 64)
    ps:setEmissionArea("uniform", 4.0, 4.0, 0.0, false)
    ps:setDirection(0.0)
    ps:setSpread(TAU)
    ps:setSpeed(65.0, 255.0)
    ps:setLinearDamping(3.4, 4.2)
    ps:setParticleLifetime(0.38, 0.82)
    ps:setSizes(1.4, 1.0, 0.5)
    ps:setOffset(0.0, 0.0)
    ps:setColors(
        r, g, b, 1.0,
        r, g, b, 0.88,
        r, g, b, 0.0
    )
    ps:setEmissionRate(0.0)
    return ps
end

local function create_dash_burst_ps(pixel_1x1)
    local ps = love.graphics.newParticleSystem(pixel_1x1, 128)
    ps:setEmissionArea("uniform", 6.0, 12.0, 0.0, false)
    ps:setSpread(0.75)
    ps:setSpeed(45.0, 125.0)
    ps:setLinearDamping(1.5, 2.4)
    ps:setParticleLifetime(0.22, 0.44)
    ps:setSizes(2.0, 1.5, 1.0)
    ps:setOffset(0.0, 0.0)
    ps:setEmissionRate(0.0)
    return ps
end

local function create_cherry_petal_ps(pixel_2x2)
    local ps = love.graphics.newParticleSystem(pixel_2x2, 128)
    ps:setDirection(0.82)
    ps:setSpread(0.28)
    ps:setSpeed(22.0, 40.0)
    ps:setLinearAcceleration(-6.0, -1.0, 8.0, 3.0)
    ps:setTangentialAcceleration(-10.0, 10.0)
    ps:setParticleLifetime(3.2, 5.0)
    ps:setSizes(1.0)
    ps:setOffset(0.0, 0.0)
    ps:setColors(
        1.00, 0.71, 0.80, 0.82,
        0.96, 0.57, 0.70, 0.76,
        0.96, 0.57, 0.70, 0.0
    )
    ps:setEmissionRate(5.5)
    return ps
end

function Particles.new()
    local has_gpu = (love ~= nil and love.graphics ~= nil and love.image ~= nil)
    local self = {
        has_gpu = has_gpu,
        has_synced_pos = false,
        last_style = nil,
        last_mega_bucket = -1,
        rng = make_rng(),
        gather_accumulator = 0.0,

        -- 4 non-native special effect lists:
        rings = {},
        footsteps = {},
        gather_motes = {},
        cloth_pieces = {},
    }

    if has_gpu then
        -- 1x6 vertical aura streak texture with a bright 1x1 top leading tip pixel
        local streak_img = make_pixel_texture(1, 6, function(_x, y)
            if y == 0 then
                return 1.0, 1.0, 1.0, 1.0
            elseif y <= 3 then
                return 0.86, 0.97, 1.0, 0.95
            elseif y == 4 then
                return 0.80, 0.95, 1.0, 0.78
            else
                return 0.72, 0.92, 1.0, 0.45
            end
        end)

        local pixel_1x1 = make_pixel_texture(1, 1, function()
            return 1.0, 1.0, 1.0, 1.0
        end)

        local pixel_2x2 = make_pixel_texture(2, 2, function()
            return 1.0, 1.0, 1.0, 1.0
        end)

        self.aura_behind_ps = create_aura_streak_ps(streak_img)
        self.aura_front_ps = create_aura_streak_ps(streak_img)
        self.swarm_behind_ps = create_mega_swarmer_ps(pixel_1x1)
        self.swarm_front_ps = create_mega_swarmer_ps(pixel_1x1)
        self.dash_ps = create_dash_burst_ps(pixel_1x1)
        self.petal_ps = create_cherry_petal_ps(pixel_2x2)

        -- 7 rainbow burst channels + 1 pure white shard channel so all hues scatter simultaneously
        self.explosion_emitters = {}
        for i = 1, #RAINBOW_PALETTE do
            local c = RAINBOW_PALETTE[i]
            self.explosion_emitters[#self.explosion_emitters + 1] =
                create_explosion_ps(pixel_2x2, c[1], c[2], c[3])
        end
        self.explosion_emitters[#self.explosion_emitters + 1] =
            create_explosion_ps(pixel_2x2, 1.0, 1.0, 1.0)
    end

    return setmetatable(self, Particles)
end

-- Updates ParticleSystem colors/speeds when AuraStyle or Mega intensity changes meaningfully.
function Particles:sync_aura_parameters(profile, mega_intensity, is_dashing)
    local bucket = math.floor(mega_intensity * 20.0 + 0.5)
    local boost = 1.0 + mega_intensity * 0.85

    if self.last_style ~= profile or self.last_mega_bucket ~= bucket then
        self.last_style = profile
        self.last_mega_bucket = bucket

        local c = profile.core
        local a = profile.accent
        -- Blend streak tint slightly brighter toward luminous cyan-white at peak Mega Mode
        local mr = clamp(c[1] + mega_intensity * 0.30, 0.0, 1.0)
        local mg = clamp(c[2] + mega_intensity * 0.12, 0.0, 1.0)
        local mb = clamp(c[3] + mega_intensity * 0.10, 0.0, 1.0)

        for _, ps in ipairs({ self.aura_behind_ps, self.aura_front_ps }) do
            ps:setColors(
                a[1], a[2], a[3], 0.15,
                a[1], a[2], a[3], 0.98,
                mr, mg, mb, 0.85,
                mr, mg, mb, 0.0
            )
            ps:setSpeed(profile.rise_min * boost, profile.rise_max * boost)
            ps:setEmissionArea("uniform", 8.0 + mega_intensity * 4.0, 12.0 + mega_intensity * 2.0, 0.0, false)
        end

        self.dash_ps:setColors(
            a[1], a[2], a[3], 1.0,
            mr, mg, mb, 0.85,
            mr, mg, mb, 0.0
        )
    end

    local life_min = is_dashing and 0.22 or 0.38
    local life_max = is_dashing and 0.40 or (0.70 + 0.15 * mega_intensity)
    self.aura_behind_ps:setParticleLifetime(life_min, life_max)
    self.aura_front_ps:setParticleLifetime(life_min, life_max)
end

-- Advances native LÖVE ParticleSystems and the 4 custom special-effect lists.
-- emitter = { foot_x, foot_y, is_moving, is_dashing, style, mega_intensity, is_gathering_mega }
-- camera_view = { x, y, w, h }
function Particles:update(dt, emitter, camera_view)
    local profile = AURA_PROFILES[emitter.style] or AURA_PROFILES.base_light_blue
    local base_rate
    if emitter.is_dashing then
        base_rate = profile.move_rate * 2.6
    elseif emitter.is_moving then
        base_rate = profile.move_rate
    else
        base_rate = profile.idle_rate
    end

    local mega_mult = 1.0 + emitter.mega_intensity * 2.4
    local total_aura_rate = base_rate * mega_mult

    if self.has_gpu then
        self:sync_aura_parameters(profile, emitter.mega_intensity, emitter.is_dashing)

        local emit_x = emitter.foot_x
        local emit_y = emitter.foot_y - 14.0

        if not self.has_synced_pos then
            self.aura_behind_ps:setPosition(emit_x, emit_y)
            self.aura_front_ps:setPosition(emit_x, emit_y)
            self.swarm_behind_ps:setPosition(emit_x, emit_y - 1.0)
            self.swarm_front_ps:setPosition(emit_x, emit_y - 1.0)
            self.has_synced_pos = true
        else
            self.aura_behind_ps:moveTo(emit_x, emit_y)
            self.aura_front_ps:moveTo(emit_x, emit_y)
            self.swarm_behind_ps:moveTo(emit_x, emit_y - 1.0)
            self.swarm_front_ps:moveTo(emit_x, emit_y - 1.0)
        end

        self.aura_behind_ps:setEmissionRate(total_aura_rate * 0.5)
        self.aura_front_ps:setEmissionRate(total_aura_rate * 0.5)

        -- Tiny 1x1 white swarmers weave around the warrior only during Active Mega Mode
        local swarm_half_rate = (emitter.mega_intensity > 0.0) and (14.0 * emitter.mega_intensity) or 0.0
        self.swarm_behind_ps:setEmissionRate(swarm_half_rate)
        self.swarm_front_ps:setEmissionRate(swarm_half_rate)

        -- Anchor cherry-blossom emitter along the top edge of the current camera view
        self.petal_ps:setPosition(camera_view.x + camera_view.w * 0.5, camera_view.y - 12.0)
        self.petal_ps:setEmissionArea("uniform", camera_view.w * 0.55, 8.0, 0.0, false)

        self.aura_behind_ps:update(dt)
        self.aura_front_ps:update(dt)
        self.swarm_behind_ps:update(dt)
        self.swarm_front_ps:update(dt)
        self.dash_ps:update(dt)
        self.petal_ps:update(dt)

        for i = 1, #self.explosion_emitters do
            self.explosion_emitters[i]:update(dt)
        end
    end

    -- Special Effect 1: Inward-converging white gather motes during Mega transformation build-up
    if emitter.is_gathering_mega then
        local GATHER_RATE = 165.0
        local core_x = emitter.foot_x
        local core_y = emitter.foot_y - 16.0
        self.gather_accumulator = self.gather_accumulator + GATHER_RATE * dt
        while self.gather_accumulator >= 1.0 do
            self.gather_accumulator = self.gather_accumulator - 1.0
            self:spawn_inward_gather_mote(core_x, core_y)
        end
    else
        self.gather_accumulator = 0.0
    end

    -- Advance and prune the 4 special-effect lists in-place (backwards loop avoids table shifts)
    for i = #self.gather_motes, 1, -1 do
        local m = self.gather_motes[i]
        m.age = m.age + dt
        if m.age >= m.lifetime then
            table.remove(self.gather_motes, i)
        else
            m.x = m.x + m.vx * dt
            m.y = m.y + m.vy * dt
        end
    end

    for i = #self.footsteps, 1, -1 do
        local f = self.footsteps[i]
        f.age = f.age + dt
        if f.age >= f.lifetime then
            table.remove(self.footsteps, i)
        end
    end

    for i = #self.cloth_pieces, 1, -1 do
        local c = self.cloth_pieces[i]
        c.age = c.age + dt
        if c.age >= c.lifetime then
            table.remove(self.cloth_pieces, i)
        else
            local damp = math.max(1.0 - c.drag * dt, 0.0)
            c.vx = c.vx * damp
            c.vy = c.vy * damp
            local wave = math.sin(c.age * 7.5) * c.sway_amp
            c.x = c.x + (c.vx + wave) * dt
            c.y = c.y + c.vy * dt
        end
    end

    for i = #self.rings, 1, -1 do
        local r = self.rings[i]
        r.age = r.age + dt
        if r.age >= r.lifetime then
            table.remove(self.rings, i)
        end
    end
end

-- Spawns expanding shockwave rings and triggers the 360-degree rainbow ParticleSystem burst.
function Particles:spawn_rainbow_explosion(cx, cy)
    self.rings[#self.rings + 1] = {
        x = cx,
        y = cy,
        age = 0.0,
        lifetime = 0.30,
        start_radius = 10.0,
        end_radius = 92.0,
        r = 1.0,
        g = 1.0,
        b = 1.0,
    }
    self.rings[#self.rings + 1] = {
        x = cx,
        y = cy,
        age = 0.0,
        lifetime = 0.42,
        start_radius = 6.0,
        end_radius = 68.0,
        r = 135 / 255,
        g = 238 / 255,
        b = 1.0,
    }

    if self.has_gpu then
        -- 8 emitters x 14 shards = 112 vibrant rainbow + white-core shards bursting in 360 degrees
        for i = 1, #self.explosion_emitters do
            local ps = self.explosion_emitters[i]
            ps:setPosition(cx, cy)
            ps:emit(14)
        end
    end
end

-- Spawns a directional dash trail burst via dash_ps (plus rainbow sparks if Mega Mode is active).
function Particles:spawn_dash_burst(foot_x, foot_y, dash_dir_x, dash_dir_y, _aura_style, mega_intensity)
    if not self.has_gpu then
        return
    end

    local count = 16 + round(mega_intensity * 14.0)
    local opposite_angle = atan2(-dash_dir_y, -dash_dir_x)
    self.dash_ps:setPosition(foot_x, foot_y - 14.0)
    self.dash_ps:setDirection(opposite_angle)
    self.dash_ps:emit(count)
end

-- Special Effect 2: Alternating left/right glowing boot imprints on the Ground layer.
function Particles:spawn_footstep(foot_x, foot_y, dir_x, dir_y, is_left_foot, mega_intensity)
    local len = math.sqrt(dir_x * dir_x + dir_y * dir_y)
    local side_x, side_y = 1.0, 0.0
    if len > 1e-6 then
        -- Perpendicular vector (-dy, dx) offsets alternating left and right boot marks
        side_x = -(dir_y / len)
        side_y = dir_x / len
    end

    local lateral = is_left_foot and -3.0 or 3.0
    local alpha = clamp(0.35 + 0.60 * mega_intensity, 0.0, 0.95)
    local r, g, b = 0.58, 0.93, 1.0

    if self.rng() < 0.28 * mega_intensity then
        local idx = math.floor(self.rng() * #RAINBOW_PALETTE) + 1
        local rc = RAINBOW_PALETTE[clamp(idx, 1, #RAINBOW_PALETTE)]
        r, g, b = rc[1], rc[2], rc[3]
        alpha = alpha * 0.85
    end

    self.footsteps[#self.footsteps + 1] = {
        x = foot_x + side_x * lateral,
        y = foot_y + side_y * lateral,
        age = 0.0,
        lifetime = 0.65,
        r = r,
        g = g,
        b = b,
        a = alpha,
    }
end

-- Special Effect 3: Dark hood cloth piece fluttering down when Mega Evolution ends.
function Particles:spawn_falling_hood(head_x, head_y)
    self.cloth_pieces[#self.cloth_pieces + 1] = {
        x = head_x,
        y = head_y,
        vx = self.rng(-28.0, -14.0),
        vy = -22.0,
        drag = 2.2,
        age = 0.0,
        lifetime = 0.65,
        w = 6.0,
        h = 4.0,
        sway_amp = 16.0,
        r = 28 / 255,
        g = 36 / 255,
        b = 54 / 255,
    }
end

-- Special Effect 4: White spiritual energy motes converging straight inward into core_center.
function Particles:spawn_inward_gather_mote(core_x, core_y)
    local angle = self.rng(0.0, TAU)
    local dist = self.rng(42.0, 82.0)
    local ox = math.cos(angle) * dist
    local oy = math.sin(angle) * dist
    local travel_time = self.rng(0.20, 0.34)
    local is_pure_white = self.rng() < 0.65

    self.gather_motes[#self.gather_motes + 1] = {
        x = core_x + ox,
        y = core_y + oy,
        vx = -ox / travel_time,
        vy = -oy / travel_time,
        age = 0.0,
        lifetime = travel_time,
        size = (self.rng() < 0.5) and 2.0 or 1.0,
        r = is_pure_white and 1.0 or (205 / 255),
        g = is_pure_white and 1.0 or (245 / 255),
        b = 1.0,
    }
end

-- Returns total active particle count across LÖVE ParticleSystems and special-effect lists.
function Particles:active_count()
    local total = #self.footsteps + #self.gather_motes + #self.cloth_pieces + #self.rings
    if self.has_gpu then
        total = total
            + self.aura_behind_ps:getCount()
            + self.aura_front_ps:getCount()
            + self.swarm_behind_ps:getCount()
            + self.swarm_front_ps:getCount()
            + self.dash_ps:getCount()
            + self.petal_ps:getCount()
        for i = 1, #self.explosion_emitters do
            total = total + self.explosion_emitters[i]:getCount()
        end
    end
    return total
end

-- Draws the requested depth layer ("ground", "behind", or "front").
function Particles:draw_layer(layer)
    if layer == Particles.LAYER_GROUND then
        for i = 1, #self.footsteps do
            local f = self.footsteps[i]
            local life_ratio = clamp(1.0 - f.age / f.lifetime, 0.0, 1.0)
            local fade = life_ratio * life_ratio
            local px = round(f.x)
            local py = round(f.y)

            -- Soft ground glow + crisp 3x2 boot mark
            love.graphics.setColor(f.r, f.g, f.b, f.a * fade * 0.25)
            love.graphics.rectangle("fill", px - 1.0, py - 1.0, 5.0, 4.0)
            love.graphics.setColor(f.r, f.g, f.b, f.a * fade)
            love.graphics.rectangle("fill", px, py, 3.0, 2.0)
        end
        return
    end

    if layer == Particles.LAYER_BEHIND then
        if self.has_gpu then
            love.graphics.setColor(1.0, 1.0, 1.0, 1.0)
            love.graphics.draw(self.dash_ps, 0.0, 0.0)
            love.graphics.draw(self.aura_behind_ps, 0.0, 0.0)
            love.graphics.draw(self.swarm_behind_ps, 0.0, 0.0)
        end

        for i = 1, #self.cloth_pieces do
            local c = self.cloth_pieces[i]
            local fade = clamp(1.0 - c.age / c.lifetime, 0.0, 1.0)
            love.graphics.setColor(c.r, c.g, c.b, fade)
            love.graphics.rectangle("fill", round(c.x), round(c.y), c.w, c.h)
        end
        return
    end

    if layer == Particles.LAYER_FRONT then
        if self.has_gpu then
            love.graphics.setColor(1.0, 1.0, 1.0, 1.0)
            love.graphics.draw(self.aura_front_ps, 0.0, 0.0)
            love.graphics.draw(self.swarm_front_ps, 0.0, 0.0)
            for i = 1, #self.explosion_emitters do
                love.graphics.draw(self.explosion_emitters[i], 0.0, 0.0)
            end
            love.graphics.draw(self.petal_ps, 0.0, 0.0)
        end

        for i = 1, #self.gather_motes do
            local m = self.gather_motes[i]
            local life_ratio = clamp(1.0 - m.age / m.lifetime, 0.0, 1.0)
            local fade = (m.age < m.lifetime * 0.15)
                and clamp(m.age / (m.lifetime * 0.15), 0.0, 1.0)
                or life_ratio
            local px = round(m.x)
            local py = round(m.y)

            love.graphics.setColor(m.r, m.g, m.b, fade * 0.25)
            love.graphics.rectangle("fill", px - 1.0, py - 1.0, m.size + 2.0, m.size + 2.0)
            love.graphics.setColor(m.r, m.g, m.b, fade)
            love.graphics.rectangle("fill", px, py, m.size, m.size)
        end

        for i = 1, #self.rings do
            local r = self.rings[i]
            local t = clamp(r.age / r.lifetime, 0.0, 1.0)
            -- Quadratic ease-out expansion: 1 - (1 - t)^2
            local eased = 1.0 - (1.0 - t) * (1.0 - t)
            local radius = r.start_radius + (r.end_radius - r.start_radius) * eased
            local alpha = (1.0 - t) * 0.85

            love.graphics.setColor(r.r, r.g, r.b, alpha)
            love.graphics.setLineWidth(2.0)
            love.graphics.circle("line", round(r.x), round(r.y), radius)
            love.graphics.setLineWidth(1.0)
        end
    end
end

return Particles
