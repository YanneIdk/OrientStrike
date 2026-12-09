-- LÖVE 11.4 window and runtime configuration.
-- Default window (1280x720) is an exact 2x integer multiple of the 640x360 pixel-art canvas.

function love.conf(t)
    t.version = "11.4"
    t.identity = "orient_strike"

    t.window.title = "OrientStrike"
    t.window.width = 1280
    t.window.height = 720
    t.window.minwidth = 640
    t.window.minheight = 360
    t.window.resizable = true
    t.window.highdpi = false
    t.window.vsync = 1
end
