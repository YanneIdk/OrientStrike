-- Pure 2D Cartesian collision detection and resolution.
-- All functions operate strictly in ground-plane world coordinates (+X right, +Y down)
-- using flat scalar pairs (x, y) to avoid per-frame temporary table allocations.

local Collision = {}

local SOLVER_ITERATIONS = 3

local function clamp(val, min_v, max_v)
    if val < min_v then
        return min_v
    elseif val > max_v then
        return max_v
    end
    return val
end

-- Pushes a circle (cx, cy, radius) out of an axis-aligned rectangle (rect = {x, y, w, h})
-- along the shortest penetration path. Returns resolved (rx, ry).
function Collision.resolve_circle_vs_rect(cx, cy, radius, rect)
    local right = rect.x + rect.w
    local bottom = rect.y + rect.h

    local closest_x = clamp(cx, rect.x, right)
    local closest_y = clamp(cy, rect.y, bottom)

    local dx = cx - closest_x
    local dy = cy - closest_y
    local dist_sq = dx * dx + dy * dy

    if dist_sq >= radius * radius then
        return cx, cy
    end

    if dist_sq > 1e-8 then
        -- Circle center is outside the rectangle: push out radially for smooth corner sliding.
        local dist = math.sqrt(dist_sq)
        return closest_x + (dx / dist) * radius, closest_y + (dy / dist) * radius
    else
        -- Degenerate case: circle center penetrated inside the rectangle.
        -- Eject to the nearest of the four edges.
        local dist_left = math.abs(cx - rect.x)
        local dist_right = math.abs(right - cx)
        local dist_top = math.abs(cy - rect.y)
        local dist_bottom = math.abs(bottom - cy)

        local min_dist = math.min(
            math.min(dist_left, dist_right),
            math.min(dist_top, dist_bottom)
        )

        if min_dist == dist_left then
            return rect.x - radius, cy
        elseif min_dist == dist_right then
            return right + radius, cy
        elseif min_dist == dist_top then
            return cx, rect.y - radius
        else
            return cx, bottom + radius
        end
    end
end

-- Clamps a circle (cx, cy, radius) so it stays fully inside bounds ({x, y, w, h}).
function Collision.clamp_circle_to_bounds(cx, cy, radius, bounds)
    local min_x = bounds.x + radius
    local max_x = math.max(bounds.x + bounds.w - radius, min_x)
    local min_y = bounds.y + radius
    local max_y = math.max(bounds.y + bounds.h - radius, min_y)

    return clamp(cx, min_x, max_x), clamp(cy, min_y, max_y)
end

-- Resolves a circular entity against all obstacle footprint rects and arena boundaries.
-- Runs multiple passes so tight corners between adjacent obstacles resolve cleanly.
function Collision.resolve_world_collisions(ix, iy, radius, arena_bounds, obstacle_footprints)
    local px = ix
    local py = iy

    for _ = 1, SOLVER_ITERATIONS do
        for i = 1, #obstacle_footprints do
            px, py = Collision.resolve_circle_vs_rect(px, py, radius, obstacle_footprints[i])
        end
        px, py = Collision.clamp_circle_to_bounds(px, py, radius, arena_bounds)
    end

    return px, py
end

return Collision
