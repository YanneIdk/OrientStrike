-- Entry point for OrientStrike (LÖVE 11.4 / Lua 5.1 compatible).

local Game = require("src.game")
local Input = require("src.input")

local game = nil

function love.load(args)
    -- Enforce crisp nearest-neighbor pixel filtering and un-antialiased 1px lines globally.
    love.graphics.setDefaultFilter("nearest", "nearest")
    love.graphics.setLineStyle("rough")

    game = Game.new()

    if args and args[1] == "--self-test" then
        require("tests.smoke_runner").attach(game)
    end
end

function love.update(dt)
    -- Clamp delta time so OS window drags or pauses cannot cause wall tunneling.
    local clamped_dt = math.min(dt, 0.05)
    game:update(clamped_dt)
end

function love.draw()
    game:draw()
end

function love.keypressed(key)
    Input.keypressed(key)
end

function love.mousepressed(x, y, button)
    Input.mousepressed(x, y, button)
end
