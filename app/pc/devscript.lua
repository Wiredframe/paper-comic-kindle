-- Nur für die Entwicklung am Mac: steuert die App per Skript aus PC_SCRIPT,
-- z. B. "wait 2; shot /tmp/a.png; tap 0.5 0.3; wait 1; shot /tmp/b.png; quit".
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen

local M = {}

local function gesture(ges, x, y, direction)
    local pos = Geom:new{ x = math.floor(x * Screen:getWidth()), y = math.floor(y * Screen:getHeight()), w = 0, h = 0 }
    UIManager:sendEvent(Event:new("Gesture", { ges = ges, pos = pos, direction = direction, time = require("ui/time").now() }))
end

function M.run(script)
    local steps = {}
    for step in script:gmatch("[^;]+") do steps[#steps + 1] = step:match("^%s*(.-)%s*$") end
    local i = 0
    local function nextStep()
        i = i + 1
        local step = steps[i]
        if not step then return end
        local cmd, a, b = step:match("^(%S+)%s*(%S*)%s*(%S*)")
        local delay = 0.1
        if cmd == "wait" then delay = tonumber(a)
        elseif cmd == "tap" then gesture("tap", tonumber(a), tonumber(b))
        elseif cmd == "hold" then gesture("hold", tonumber(a), tonumber(b))
        elseif cmd == "swipe" then gesture("swipe", 0.5, 0.5, a)
        elseif cmd == "type" then
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            if top.addTextToInput then top:addTextToInput(a) end
        elseif cmd == "shot" then UIManager:forceRePaint() Screen:shot(a)
        elseif cmd == "query" then
            for _, w in ipairs(UIManager._window_stack) do if w.widget.search then w.widget.queries[w.widget.tab] = a w.widget.pages[w.widget.tab] = 1 UIManager:setDirty(w.widget, "full") end end
        elseif cmd == "settings" then
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            UIManager:show(require("pc/ui/settingsview"):new{ library = top.library })
        elseif cmd == "sleep" then require("ui/screensaver"):show()
        elseif cmd == "wake" then require("ui/screensaver"):close()
        elseif cmd == "quit" then UIManager:quit(0) return end
        UIManager:scheduleIn(delay, nextStep)
    end
    UIManager:scheduleIn(0.5, nextStep)
end

return M
