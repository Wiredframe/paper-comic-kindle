-- Schnellmenü für Gerätefunktionen: Licht aus/an/automatisch, Helligkeit und Farbwärme (KOReaders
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

-- Amazons automatische Helligkeit (Lichtsensor der Signature Edition) über powerd:
-- flAuto schaltet sie, alsLux gibt es nur mit Sensor. nil, wenn das Gerät sie nicht hat.
local function lipc() local p = Device:getPowerDevice() return p and p.lipc_handle end

function Quick.autoBrightness()
    local h = lipc()
    if not h then return nil end
    local ok_lux, lux = pcall(h.get_int_property, h, "com.lab126.powerd", "alsLux")
    if not ok_lux or type(lux) ~= "number" then return nil end
    local ok, v = pcall(h.get_int_property, h, "com.lab126.powerd", "flAuto")
    if not ok or type(v) ~= "number" then return nil end
    return v == 1
end

function Quick.setAutoBrightness(on)
    local h = lipc()
    if h then pcall(h.set_int_property, h, "com.lab126.powerd", "flAuto", on and 1 or 0) end
end

function Quick.show(extra, on_change)
    local ButtonDialog = require("ui/widget/buttondialog")
    local powerd = Device:getPowerDevice()
    local dialog
    local buttons = {}
    if Device:hasFrontlight() then
        -- Licht ist ein Zustand aus drei: aus, an (von Hand) oder automatisch. Amazons
        -- Automatik hebt ein ausgeschaltetes Licht wieder an, also schaltet "Aus" und "An"
        -- sie immer mit ab. Den Zustand vorher frisch von der Hardware lesen, weil die
        -- Automatik die Helligkeit an KOReader vorbei verstellt.
        local auto = Quick.autoBrightness()
        local function sync()
            if not lipc() then return end  -- nur Kindle: dort liest isFrontlightOnHW die echte Hardware
            powerd:_decideFrontlightState()
            if powerd:isFrontlightOn() then
                local ok, hw = pcall(powerd.frontlightIntensityHW, powerd)
                if ok and type(hw) == "number" and hw > powerd.fl_min then powerd.fl_intensity = hw end
            end
        end
        sync()
        local state = auto and "auto" or (powerd:isFrontlightOn() and "on" or "off")
        local function choice(key, label, apply)
            return { text = (state == key and "✓ " or "") .. label, callback = function()
                UIManager:close(dialog)
                if state ~= key then
                    apply()
                    if on_change then on_change() end
                end
            end }
        end
        local row = {
            choice("off", "Aus", function()
                if auto then Quick.setAutoBrightness(false) end
                sync()
                powerd:turnOffFrontlight()
            end),
            choice("on", "An", function()
                if auto then Quick.setAutoBrightness(false) end
                sync()
                powerd:turnOnFrontlight()
            end),
        }
        if auto ~= nil then
            row[#row + 1] = choice("auto", "Automatisch", function()
                powerd:turnOnFrontlight()
                Quick.setAutoBrightness(true)
            end)
        end
        buttons[#buttons + 1] = row
        buttons[#buttons + 1] = {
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
