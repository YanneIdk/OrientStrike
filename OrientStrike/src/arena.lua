-- Arena layout, obstacle definitions, and three-quarter pagoda courtyard rendering.
-- Simulation data (arena.bounds and each obstacle's x, y, w, h footprint) uses ordinary
-- 2D Cartesian ground coordinates. Visual height extrusion is strictly cosmetic.

local Arena = {}
Arena.__index = Arena

local TILE_SIZE = 32.0
local BORDER_THICKNESS = 24.0

Arena.KIND_STONE_WALL = "stone_wall"
Arena.KIND_WOODEN_CRATE = "wooden_crate"
Arena.KIND_PILLAR = "pillar"

local VISUAL_HEIGHTS = {
    stone_wall = 26.0,
    wooden_crate = 16.0,
    pillar = 36.0,
}

local function round(v)
    if v >= 0.0 then
        return math.floor(v + 0.5)
    else
        return math.ceil(v - 0.5)
    end
end

local function fill_rect(x, y, w, h, r, g, b, a)
    love.graphics.setColor(r, g, b, a or 1.0)
    love.graphics.rectangle("fill", x, y, w, h)
end

-- Draws a crisp pixel-exact inset rectangle outline (matching Macroquad's draw_rectangle_lines)
-- without sub-pixel GL line boundary shifts on the 640x360 canvas.
local function stroke_rect(x, y, w, h, t, r, g, b, a)
    love.graphics.setColor(r, g, b, a or 1.0)
    love.graphics.rectangle("fill", x, y, w, t)
    love.graphics.rectangle("fill", x, y + h - t, w, t)
    if h > t * 2.0 then
        love.graphics.rectangle("fill", x, y + t, t, h - t * 2.0)
        love.graphics.rectangle("fill", x + w - t, y + t, t, h - t * 2.0)
    end
end

local function stroke_circle(cx, cy, radius, line_w, r, g, b, a)
    love.graphics.setColor(r, g, b, a or 1.0)
    love.graphics.setLineWidth(line_w)
    love.graphics.circle("line", cx, cy, radius, 48)
    love.graphics.setLineWidth(1.0)
end

local function stroke_regular_poly(cx, cy, sides, radius, rot_deg, line_w, r, g, b, a)
    local verts = {}
    local base_rad = math.rad(rot_deg)
    local step = (math.pi * 2.0) / sides
    for i = 0, sides - 1 do
        local ang = base_rad + i * step
        verts[#verts + 1] = cx + math.cos(ang) * radius
        verts[#verts + 1] = cy + math.sin(ang) * radius
    end

    love.graphics.setColor(r, g, b, a or 1.0)
    love.graphics.setLineWidth(line_w)
    love.graphics.polygon("line", verts)
    love.graphics.setLineWidth(1.0)
end

local function make_obstacle(x, y, w, h, kind)
    return {
        is_obstacle = true,
        x = x,
        y = y,
        w = w,
        h = h,
        kind = kind,
        sort_y = y + h,
    }
end

-- Builds the default 1600x1200 pagoda courtyard arena.
-- Player spawns near the center (800, 600) inside the ceremonial Bagua array.
function Arena.new_prototype()
    local bounds = { x = 0.0, y = 0.0, w = 1600.0, h = 1200.0 }

    local obstacles = {
        -- Center-left & center-right pagoda walls flanking the middle courtyard
        make_obstacle(544.0, 480.0, 64.0, 160.0, Arena.KIND_STONE_WALL),
        make_obstacle(992.0, 560.0, 64.0, 160.0, Arena.KIND_STONE_WALL),
        -- North & south mid-lane pagoda walls
        make_obstacle(704.0, 320.0, 192.0, 48.0, Arena.KIND_STONE_WALL),
        make_obstacle(704.0, 832.0, 192.0, 48.0, Arena.KIND_STONE_WALL),
        -- Bronze-bound chest clusters for corner peeks
        make_obstacle(352.0, 288.0, 64.0, 64.0, Arena.KIND_WOODEN_CRATE),
        make_obstacle(416.0, 288.0, 48.0, 48.0, Arena.KIND_WOODEN_CRATE),
        make_obstacle(1184.0, 848.0, 64.0, 64.0, Arena.KIND_WOODEN_CRATE),
        make_obstacle(1136.0, 864.0, 48.0, 48.0, Arena.KIND_WOODEN_CRATE),
        -- Outer lane pagoda walls
        make_obstacle(224.0, 640.0, 160.0, 64.0, Arena.KIND_STONE_WALL),
        make_obstacle(1216.0, 496.0, 160.0, 64.0, Arena.KIND_STONE_WALL),
        -- Vermilion temple pillars
        make_obstacle(448.0, 896.0, 48.0, 48.0, Arena.KIND_PILLAR),
        make_obstacle(1104.0, 256.0, 48.0, 48.0, Arena.KIND_PILLAR),
    }

    local self = {
        bounds = bounds,
        obstacles = obstacles,
    }
    return setmetatable(self, Arena)
end

function Arena:spawn_point()
    return self.bounds.x + self.bounds.w * 0.5, self.bounds.y + self.bounds.h * 0.5
end

-- World rectangle that the camera is allowed to view (playable interior + outer border walls).
function Arena:camera_bounds()
    return {
        x = self.bounds.x - BORDER_THICKNESS,
        y = self.bounds.y - BORDER_THICKNESS - 16.0,
        w = self.bounds.w + BORDER_THICKNESS * 2.0,
        h = self.bounds.h + BORDER_THICKNESS * 2.0 + 16.0,
    }
end

function Arena:obstacle_footprints()
    -- Each obstacle table carries flat {x, y, w, h} fields directly, requiring zero extra copies.
    return self.obstacles
end

-- Draws the twilight slate courtyard tiles, ceremonial center Bagua array, and fortress walls.
function Arena:draw_ground(show_debug_bounds)
    local b = self.bounds

    -- Outer fortress wall with crimson-gold pagoda parapet trim
    local wx = b.x - BORDER_THICKNESS
    local wy = b.y - BORDER_THICKNESS - 16.0
    local ww = b.w + BORDER_THICKNESS * 2.0
    local wh = b.h + BORDER_THICKNESS * 2.0 + 16.0
    fill_rect(wx, wy, ww, wh, 26 / 255, 30 / 255, 42 / 255, 1.0)

    -- Glazed jade-slate north parapet roof cap & crimson frieze
    fill_rect(wx, wy, ww, BORDER_THICKNESS, 38 / 255, 76 / 255, 86 / 255, 1.0)
    fill_rect(wx, b.y - 16.0, ww, 4.0, 148 / 255, 42 / 255, 52 / 255, 1.0)

    -- Deep twilight slate courtyard flagstones
    fill_rect(b.x, b.y, b.w, b.h, 38 / 255, 44 / 255, 58 / 255, 1.0)

    local cols = math.floor(b.w / TILE_SIZE)
    local rows = math.floor(b.h / TILE_SIZE)
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            local tx = b.x + col * TILE_SIZE
            local ty = b.y + row * TILE_SIZE
            if (row + col) % 2 == 1 then
                fill_rect(tx, ty, TILE_SIZE, TILE_SIZE, 43 / 255, 50 / 255, 65 / 255, 1.0)
            end
            -- Subtle stone slab mortar seam on tile top/left edges
            fill_rect(tx, ty, TILE_SIZE, 1.0, 30 / 255, 35 / 255, 46 / 255, 1.0)
            fill_rect(tx, ty, 1.0, TILE_SIZE, 30 / 255, 35 / 255, 46 / 255, 1.0)
        end
    end

    -- Ceremonial Oriental Jade & Bronze Bagua Array in the center courtyard
    local cx = b.x + b.w * 0.5
    local cy = b.y + b.h * 0.5
    stroke_circle(cx, cy, 108.0, 2.0, 112 / 255, 96 / 255, 68 / 255, 1.0)
    stroke_circle(cx, cy, 98.0, 1.0, 52 / 255, 118 / 255, 128 / 255, 1.0)
    stroke_regular_poly(cx, cy, 8, 74.0, 22.5, 1.5, 112 / 255, 96 / 255, 68 / 255, 1.0)
    stroke_circle(cx, cy, 28.0, 2.0, 52 / 255, 118 / 255, 128 / 255, 1.0)

    -- Deep shadow along the north fortress wall interior edge
    fill_rect(b.x, b.y, b.w, 10.0, 0.0, 0.0, 0.0, 0.35)

    -- Crisp crimson-gold courtyard border trim
    stroke_rect(b.x, b.y, b.w, b.h, 2.0, 156 / 255, 124 / 255, 68 / 255, 1.0)

    if show_debug_bounds then
        stroke_rect(b.x, b.y, b.w, b.h, 1.0, 0.0, 0.90, 0.19, 1.0)
    end
end

-- Draws a single obstacle in three-quarter oriental pagoda style above its ground footprint.
function Arena.draw_obstacle(obs, show_debug_collider)
    local fx = round(obs.x)
    local fy = round(obs.y)
    local fw = round(obs.w)
    local fh = round(obs.h)
    local f_right = fx + fw
    local f_bottom = fy + fh
    local height = VISUAL_HEIGHTS[obs.kind] or 24.0

    -- Ground contact shadow along the southern base
    fill_rect(fx + 2.0, f_bottom, fw, 6.0, 0.0, 0.0, 0.0, 0.42)

    local or_c, og_c, ob_c = 14 / 255, 16 / 255, 24 / 255
    local total_y = fy - height
    local total_h = fh + height

    -- 1px dark silhouette frame
    fill_rect(fx - 1.0, total_y - 1.0, fw + 2.0, total_h + 2.0, or_c, og_c, ob_c, 1.0)

    local front_y = f_bottom - height
    local roof_y = fy - height

    if obs.kind == Arena.KIND_STONE_WALL then
        -- Pagoda courtyard wall: dark slate masonry + crimson frieze + glazed jade roof eaves
        fill_rect(fx, front_y, fw, height, 52 / 255, 58 / 255, 76 / 255, 1.0)
        fill_rect(fx, front_y + 1.0, fw, 4.0, 142 / 255, 38 / 255, 48 / 255, 1.0)

        -- Glazed pagoda roof cap with tile ribbing
        fill_rect(fx, roof_y, fw, fh, 38 / 255, 82 / 255, 92 / 255, 1.0)
        local rib_x = fx + 8.0
        while rib_x < f_right - 4.0 do
            fill_rect(rib_x, roof_y + 2.0, 1.0, fh - 4.0, 0.0, 0.0, 0.0, 0.22)
            rib_x = rib_x + 8.0
        end

        -- Upturned gold corner eaves & jade southern ridge
        fill_rect(fx, roof_y + fh - 2.0, fw, 2.0, 74 / 255, 146 / 255, 156 / 255, 1.0)
        fill_rect(fx, roof_y + fh - 3.0, 4.0, 3.0, 218 / 255, 178 / 255, 86 / 255, 1.0)
        fill_rect(f_right - 4.0, roof_y + fh - 3.0, 4.0, 3.0, 218 / 255, 178 / 255, 86 / 255, 1.0)
        fill_rect(fx, front_y, fw, 1.0, or_c, og_c, ob_c, 1.0)
    elseif obs.kind == Arena.KIND_WOODEN_CRATE then
        -- Dark rosewood spirit chest with bronze-gold corner brackets
        fill_rect(fx, front_y, fw, height, 68 / 255, 38 / 255, 32 / 255, 1.0)
        fill_rect(fx, roof_y, fw, fh, 98 / 255, 56 / 255, 46 / 255, 1.0)
        fill_rect(fx, front_y, fw, 1.0, or_c, og_c, ob_c, 1.0)

        local br, bg, bb = 206 / 255, 162 / 255, 78 / 255
        fill_rect(fx, roof_y, 4.0, 4.0, br, bg, bb, 1.0)
        fill_rect(f_right - 4.0, roof_y, 4.0, 4.0, br, bg, bb, 1.0)
        fill_rect(fx, roof_y + fh - 4.0, 4.0, 4.0, br, bg, bb, 1.0)
        fill_rect(f_right - 4.0, roof_y + fh - 4.0, 4.0, 4.0, br, bg, bb, 1.0)
        fill_rect(fx + fw * 0.5 - 3.0, front_y + 3.0, 6.0, 5.0, br, bg, bb, 1.0)
    else
        -- Tall vermilion-lacquered temple pillar with imperial gold bands
        fill_rect(fx, front_y, fw, height, 168 / 255, 42 / 255, 50 / 255, 1.0)
        fill_rect(fx + 5.0, front_y + 4.0, 4.0, height - 8.0, 204 / 255, 62 / 255, 68 / 255, 1.0)

        local gr, gg, gb = 228 / 255, 184 / 255, 82 / 255
        fill_rect(fx, f_bottom - 4.0, fw, 3.0, gr, gg, gb, 1.0)
        fill_rect(fx, front_y + 2.0, fw, 3.0, gr, gg, gb, 1.0)

        fill_rect(fx, roof_y, fw, fh, 46 / 255, 56 / 255, 74 / 255, 1.0)
        stroke_rect(fx + 3.0, roof_y + 3.0, fw - 6.0, fh - 6.0, 2.0, gr, gg, gb, 1.0)
        fill_rect(fx, front_y, fw, 1.0, or_c, og_c, ob_c, 1.0)
    end

    if show_debug_collider then
        stroke_rect(fx, fy, fw, fh, 1.0, 0.92, 0.22, 0.22, 1.0)
    end
end

return Arena
