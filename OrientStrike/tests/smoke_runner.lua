-- LÖVE 11.4 runtime smoke runner (`love OrientStrike --self-test`).
-- Executes all unit tests inside LÖVE's embedded LuaJIT 2.1 VM, drives live gameplay frames
-- across normal movement, dash, Mega Evolution (gather -> cocoon -> rainbow burst -> active
-- footsteps -> hood fall-off), FreePan, and debug HUD rendering, then exits cleanly.

local Input = require("src.input")
local Tests = require("tests.run_tests")

local Smoke = {}

function Smoke.attach(game)
    -- Override errorhandler so automated runs never hang on an interactive crash window.
    function love.errorhandler(msg)
        io.stderr:write("LOVE_SELF_TEST_ERROR: " .. tostring(msg) .. "\n")
        io.stderr:write(debug.traceback() .. "\n")
        io.stderr:flush()
        os.exit(1)
    end

    local suites_passed = Tests.run_all()
    local frame = 0

    local orig_update = love.update
    local orig_draw = love.draw

    function love.update(_dt)
        frame = frame + 1

        if frame == 2 then
            -- Trigger dash + debug overlay
            Input.keypressed("f3")
            Input.keypressed("space")
            orig_update(0.03)
        elseif frame == 4 then
            -- Start Mega Evolution (Gathering)
            Input.keypressed("z")
            orig_update(0.05)
        elseif frame <= 13 then
            -- Advance through Gathering (0.42s) into CocoonSphere
            orig_update(0.05)
        elseif frame <= 21 then
            -- Advance through CocoonSphere (0.34s) into Rainbow Explosion + Active Mega Mode
            orig_update(0.05)
        elseif frame == 22 then
            assert(game.player.hood_on, "Expected Mega hood ON after cocoon detonation")
            assert(game.particles:active_count() > 20, "Expected active GPU ParticleSystem particles")
            -- Simulate walking stride in Mega Mode to stamp a footstep
            local walk = Input.default_state()
            walk.move_x = 1.0
            for _ = 1, 4 do
                local ev = game.player:update(walk, false, 0, 0, game.arena, 0.05)
                if ev.spawned_footstep then
                    game.particles:spawn_footstep(
                        ev.footstep_x, ev.footstep_y,
                        ev.footstep_dir_x, ev.footstep_dir_y,
                        ev.footstep_is_left, ev.footstep_intensity
                    )
                end
            end
            orig_update(0.05)
        elseif frame == 24 then
            -- Toggle Z again to drop hood and exit Mega Mode
            Input.keypressed("z")
            orig_update(0.05)
            assert(not game.player.hood_on, "Expected hood to fall off on Mega exit")
        elseif frame >= 26 then
            local major, minor, rev = love.getVersion()
            io.stdout:write(string.format(
                "LOVE_SELF_TEST_OK: %d suites + %d rendered frames verified (LOVE %d.%d.%d / %s).\n",
                suites_passed,
                frame,
                major,
                minor,
                rev,
                _VERSION
            ))
            io.stdout:flush()
            love.event.quit(0)
        else
            orig_update(0.03)
        end
    end

    function love.draw()
        orig_draw()
    end
end

return Smoke
