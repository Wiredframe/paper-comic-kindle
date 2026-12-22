-- Schnellmenü für Gerätefunktionen: Licht an/aus, Helligkeit und Farbwärme (KOReaders
-- Lichtregler, steckt ohnehin in der Laufzeit), Akkustand. extra: weitere Knopfzeilen.
local Device = require("device")
local UIManager = require("ui/uimanager")

local Quick = {}

function Quick.battery()
    local powerd = Device:getPowerDevice()
    if not Device:hasBattery() then return nil end
    local cap = powerd:getCapacity()
    return cap .. " %" .. (powerd:isCharging() and ", lädt" or "")
end

function Quick.show(extra, on_change)
    local ButtonDialog = require("ui/widget/buttondialog")
    local powerd = Device:getPowerDevice()
    local dialog
    local buttons = {}
    if Device:hasFrontlight() then
        buttons[#buttons + 1] = {
            { text = powerd:isFrontlightOn() and "Licht aus" or "Licht an", callback = function()
                UIManager:close(dialog)
                powerd:toggleFrontlight()
                if on_change then on_change() end
            end },
            { text = "Helligkeit und Wärme", callback = function()
                UIManager:close(dialog)
                UIManager:show(require("ui/widget/frontlightwidget"):new{})
            end },
        }
    end
    for _, row in ipairs(extra or {}) do
        buttons[#buttons + 1] = {{ text = row.text, callback = function() UIManager:close(dialog) row.callback() end }}
    end
    local bat = Quick.battery()
    dialog = ButtonDialog:new{ title = bat and ("Akku " .. bat) or nil, buttons = buttons }
    UIManager:show(dialog)
end

return Quick
