-- Automated unit test suite for OrientStrike logic modules.
-- Compatible with both LuaJIT 2.1 (inside LÖVE 11.4) and standalone Lua 5.1-5.5.

local Arena = require("src.arena")
local Camera = require("src.camera")
local Collision = require("src.collision")
local Input = require("src.input")
local Particles = require("src.particles")
local Player = require("src.player")

local Tests = {}

local function assert_near(actual, expected, eps, label)
    eps = eps or 1e-4
    if math.abs(actual - expected) > eps then
        error(string.format(
            "%s: expected %.6f, got %.6f (diff %.6f)",
            label or "assert_near",
            expected,
            actual,
            math.abs(actual - expected)
        ))
    end
end

local function test_input_normalization()
    local x0, y0 = Input.compute_move_dir(false, false, false, false)
    assert(x0 == 0.0 and y0 == 0.0, "Idle input must produce zero vector")

    local xc1, yc1 = Input.compute_move_dir(true, true, false, false)
    local xc2, yc2 = Input.compute_move_dir(false, false, true, true)
    assert(xc1 == 0.0 and yc1 == 0.0, "Opposing vertical keys must cancel")
    assert(xc2 == 0.0 and yc2 == 0.0, "Opposing horizontal keys must cancel")

    local dx, dy = Input.compute_move_dir(true, false, false, true)
    local len = math.sqrt(dx * dx + dy * dy)
    assert_near(len, 1.0, 1e-6, "Diagonal vector length")
    assert(dx > 0.0 and dy < 0.0, "North-East diagonal signs")
end

local function test_collision_resolution()
    local rect = { x = 100.0, y = 100.0, w = 50.0, h = 50.0 }

    -- 1. Non-overlapping circle unchanged
    local rx, ry = Collision.resolve_circle_vs_rect(50.0, 125.0, 10.0, rect)
    assert_near(rx, 50.0, 1e-5, "Non-overlapping X")
    assert_near(ry, 125.0, 1e-5, "Non-overlapping Y")

    -- 2. Left face push-out
    rx, ry = Collision.resolve_circle_vs_rect(94.0, 125.0, 10.0, rect)
    assert_near(rx, 90.0, 1e-4, "Left face push X")
    assert_near(ry, 125.0, 1e-4, "Left face push Y")

    -- 3. Smooth corner slide
    rx, ry = Collision.resolve_circle_vs_rect(95.0, 95.0, 10.0, rect)
    local dist_to_corner = math.sqrt((rx - 100.0) ^ 2 + (ry - 100.0) ^ 2)
    assert_near(dist_to_corner, 10.0, 1e-4, "Corner slide radial distance")
    assert(rx < 100.0 and ry < 100.0, "Corner slide quadrant")

    -- 4. Center inside rect ejects cleanly
    local big_rect = { x = 100.0, y = 100.0, w = 60.0, h = 60.0 }
    rx, ry = Collision.resolve_circle_vs_rect(105.0, 130.0, 10.0, big_rect)
    assert_near(rx, 90.0, 1e-4, "Interior eject X")
    assert_near(ry, 130.0, 1e-4, "Interior eject Y")

    -- 5. Arena bounds clamping
    local bounds = { x = 0.0, y = 0.0, w = 1600.0, h = 1200.0 }
    rx, ry = Collision.clamp_circle_to_bounds(-20.0, 1205.0, 12.0, bounds)
    assert_near(rx, 12.0, 1e-5, "Bounds clamp min X")
    assert_near(ry, 1188.0, 1e-5, "Bounds clamp max Y")
end

local function test_camera_clamp_and_freepan()
    local bounds = { x = 0.0, y = 0.0, w = 1600.0, h = 1200.0 }
    local cx, cy = Camera.clamp_camera_center(10.0, 10.0, 640.0, 360.0, bounds)
    assert_near(cx, 320.0, 1e-4, "Top-left clamp X")
    assert_near(cy, 180.0, 1e-4, "Top-left clamp Y")

    cx, cy = Camera.clamp_camera_center(1590.0, 1190.0, 640.0, 360.0, bounds)
    assert_near(cx, 1280.0, 1e-4, "Bottom-right clamp X")
    assert_near(cy, 1020.0, 1e-4, "Bottom-right clamp Y")

    local small = { x = 0.0, y = 0.0, w = 400.0, h = 200.0 }
    cx, cy = Camera.clamp_camera_center(50.0, 50.0, 640.0, 360.0, small)
    assert_near(cx, 200.0, 1e-4, "Small bounds center X")
    assert_near(cy, 100.0, 1e-4, "Small bounds center Y")

    local wx, wy = Camera.screen_to_world_pure(640.0, 360.0, 1280.0, 720.0, 800.0, 600.0, 640.0, 360.0)
    assert_near(wx, 800.0, 1e-4, "Screen center -> camera target X")
    assert_near(wy, 600.0, 1e-4, "Screen center -> camera target Y")

    -- Right-click drag freepan + left-click snap-back
    local inp1 = Input.default_state()
    inp1.right_mouse_down = true
    inp1.mouse_x, inp1.mouse_y = 640.0, 360.0
    local px, py, mode, has_a, ax, ay = Camera.step_camera_state(
        800.0, 600.0, Camera.MODE_FOLLOW, false, 0.0, 0.0,
        800.0, 600.0, bounds, 640.0, 360.0, inp1, 1280.0, 720.0
    )
    assert(mode == Camera.MODE_FOLLOW and has_a, "RMB press anchors drag")

    local inp2 = Input.default_state()
    inp2.right_mouse_down = true
    inp2.mouse_x, inp2.mouse_y = 440.0, 360.0 -- 200px left at 2x scale = +100 world X
    px, py, mode, has_a, ax, ay = Camera.step_camera_state(
        px, py, mode, has_a, ax, ay,
        800.0, 600.0, bounds, 640.0, 360.0, inp2, 1280.0, 720.0
    )
    assert(mode == Camera.MODE_FREEPAN, "Dragging enters FreePan")
    assert_near(px, 900.0, 1e-4, "Panned camera X")

    -- Release RMB: stays in FreePan while player moves
    px, py, mode, has_a, ax, ay = Camera.step_camera_state(
        px, py, mode, has_a, ax, ay,
        750.0, 600.0, bounds, 640.0, 360.0, Input.default_state(), 1280.0, 720.0
    )
    assert(mode == Camera.MODE_FREEPAN and not has_a, "Stays in FreePan on release")
    assert_near(px, 900.0, 1e-4, "FreePan holds world position")

    -- Left-click snaps immediately back to player
    local inp4 = Input.default_state()
    inp4.left_mouse_pressed = true
    px, py, mode = Camera.step_camera_state(
        px, py, mode, has_a, ax, ay,
        750.0, 600.0, bounds, 640.0, 360.0, inp4, 1280.0, 720.0
    )
    assert(mode == Camera.MODE_FOLLOW, "LMB re-locks FollowPlayer")
    assert_near(px, 750.0, 1e-4, "Snapped to player X")
end

local function test_player_movement_dash_and_mega()
    local arena = Arena.new_prototype()
    local sx, sy = arena:spawn_point()

    -- Spawn point clear of obstacles
    local p0 = Player.new(sx, sy)
    local rx, ry = Collision.resolve_world_collisions(
        p0.x, p0.y, p0.radius, arena.bounds, arena:obstacle_footprints()
    )
    assert_near(rx, sx, 1e-5, "Spawn clear X")
    assert_near(ry, sy, 1e-5, "Spawn clear Y")

    -- Diagonal vs cardinal step speed equality
    local dt = 1.0 / 60.0
    local p_card = Player.new(sx, sy)
    local i_card = Input.default_state()
    i_card.move_x, i_card.move_y = Input.compute_move_dir(false, false, false, true)
    p_card:update(i_card, false, 0, 0, arena, dt)

    local p_diag = Player.new(sx, sy)
    local i_diag = Input.default_state()
    i_diag.move_x, i_diag.move_y = Input.compute_move_dir(true, false, false, true)
    p_diag:update(i_diag, false, 0, 0, arena, dt)

    local d_card = math.sqrt((p_card.x - sx) ^ 2 + (p_card.y - sy) ^ 2)
    local d_diag = math.sqrt((p_diag.x - sx) ^ 2 + (p_diag.y - sy) ^ 2)
    assert_near(d_card, d_diag, 1e-4, "Cardinal vs diagonal displacement")

    -- Click aim independence from WASD
    local p_aim = Player.new(800.0, 600.0)
    local move_e = Input.default_state()
    move_e.move_x = 1.0
    p_aim:update(move_e, true, 800.0, 400.0, arena, dt)
    assert(p_aim.x > 800.0 and p_aim.facing_y < -0.99, "Aim North while walking East")
    local saved_fy = p_aim.facing_y
    local move_w = Input.default_state()
    move_w.move_x = -1.0
    p_aim:update(move_w, false, 0, 0, arena, dt)
    assert_near(p_aim.facing_y, saved_fy, 1e-6, "Manual aim persists during WASD")

    -- Dash direction, cooldown, and anti-tunneling
    local p_dash = Player.new(sx, sy)
    p_dash.has_manual_aim = true
    local dash_in = Input.default_state()
    dash_in.move_x = -1.0
    dash_in.dash_pressed = true
    local ev = p_dash:update(dash_in, false, 0, 0, arena, 0.05)
    assert(ev.triggered_dash, "Dash triggered")
    assert((sx - p_dash.x) > 175.0 * 0.05 * 2.0, "Dash speed exceeds walk speed")
    assert(not p_dash:can_dash(), "Cooldown blocks immediate re-dash")

    local wall = arena.obstacles[1]
    local p_wall = Player.new(wall.x + wall.w + 10.0, 560.0)
    for _ = 1, 5 do
        p_wall:update(dash_in, false, 0, 0, arena, 0.05)
    end
    assert(p_wall.x >= wall.x + wall.w + p_wall.radius - 1e-3, "Anti-tunneling stops dash at wall face")

    -- Mega Evolution lifecycle + reversed hood mechanic
    local p_mega = Player.new(sx, sy)
    assert(not p_mega.hood_on, "Base form starts unhooded")

    local press_z = Input.default_state()
    press_z.toggle_mega = true
    p_mega:update(press_z, false, 0, 0, arena, 0.01)
    assert(p_mega.mega_phase == Player.MEGA_GATHERING, "Enters Gathering")

    p_mega:update(Input.default_state(), false, 0, 0, arena, 0.45)
    assert(p_mega.mega_phase == Player.MEGA_COCOON, "Enters CocoonSphere")

    local burst_ev = p_mega:update(Input.default_state(), false, 0, 0, arena, 0.35)
    assert(burst_ev.mega_sphere_exploded, "Cocoon detonates")
    assert(p_mega.hood_on, "Mega Evolution puts hood ON")
    assert(p_mega:mega_intensity() > 0.98, "Peak Mega intensity")

    local walk_e = Input.default_state()
    walk_e.move_x = 1.0
    local saw_footstep = false
    for _ = 1, 5 do
        local step_ev = p_mega:update(walk_e, false, 0, 0, arena, 0.05)
        if step_ev.spawned_footstep then
            saw_footstep = true
        end
    end
    assert(saw_footstep, "Walking in Mega Mode stamps footsteps")

    p_mega:update(Input.default_state(), false, 0, 0, arena, 15.0)
    local mid = p_mega:mega_intensity()
    assert(mid > 0.40 and mid < 0.60, "Mega intensity decays smoothly at 15s")

    local end_ev = p_mega:update(Input.default_state(), false, 0, 0, arena, 16.0)
    assert(p_mega.mega_phase == Player.MEGA_INACTIVE, "Mega expires after 30s")
    assert(end_ev.hood_fell_off and not p_mega.hood_on, "Hood falls off when Mega expires")
end

local function test_particles_special_effects()
    local ps = Particles.new()
    ps:spawn_rainbow_explosion(800.0, 584.0)
    ps:spawn_footstep(800.0, 600.0, 1.0, 0.0, true, 1.0)
    ps:spawn_falling_hood(800.0, 574.0)
    assert(#ps.rings == 2, "Two shockwave rings spawned")
    assert(#ps.footsteps == 1, "Footstep recorded")
    assert(#ps.cloth_pieces == 1, "Falling hood recorded")

    local view = { x = 480.0, y = 420.0, w = 640.0, h = 360.0 }
    local emitter = {
        foot_x = 800.0,
        foot_y = 600.0,
        is_moving = false,
        is_dashing = false,
        style = "base_light_blue",
        mega_intensity = 0.0,
        is_gathering_mega = true,
    }
    ps:update(0.05, emitter, view)
    assert(#ps.gather_motes >= 6, "Gathering spawns inward motes")

    emitter.is_gathering_mega = false
    for _ = 1, 20 do
        ps:update(0.05, emitter, view)
    end
    assert(#ps.rings == 0 and #ps.footsteps == 0 and #ps.cloth_pieces == 0, "Transient bursts expire cleanly")
end

function Tests.run_all()
    test_input_normalization()
    test_collision_resolution()
    test_camera_clamp_and_freepan()
    test_player_movement_dash_and_mega()
    test_particles_special_effects()
    return 5
end

-- Allow running directly via standalone lua.exe: `lua tests/run_tests.lua`
if not love then
    local count = Tests.run_all()
    print(string.format("OK: %d/5 Lua unit test suites passed.", count))
end

return Tests
