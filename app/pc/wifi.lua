-- WLAN für Samba: auf dem Kindle direkt über lipc einschalten und warten, bis das
-- Gerät mit einem bekannten Netz verbunden ist. KOReaders NetworkMgr braucht dafür seine
-- eigene Oberfläche (Rückfragen, Netzliste), die es in Paper Comic nicht gibt.
local Device = require("device")
local UIManager = require("ui/uimanager")

local Wifi = {}

local function lipc(cmd)
    local p = io.popen(cmd .. " 2>/dev/null")
    if not p then return "" end
    local out = p:read("*a") or ""
    p:close()
    return (out:gsub("%s+$", ""))
end

function Wifi.connected()
    if not Device:isKindle() then return true end
    return lipc("lipc-get-prop com.lab126.wifid cmState") == "CONNECTED"
end

-- on_ready() sobald verbunden, on_fail(text) nach 45 s ohne Verbindung.
-- on_status(text) für einen Hinweis während des Wartens. Gibt eine Abbruchfunktion zurück.
function Wifi.whenConnected(on_ready, on_fail, on_status)
    if Wifi.off_task then UIManager:unschedule(Wifi.off_task) Wifi.off_task = nil end
    if Wifi.connected() then on_ready() return function() end end
    if on_status then on_status("WLAN wird eingeschaltet …") end
    lipc("lipc-set-prop com.lab126.cmd wirelessEnable 1")
    Wifi.ours = true
    local tries, stopped = 0, false
    local function poll()
        if stopped then return end
        tries = tries + 1
        if Wifi.connected() then
            if on_status then on_status("WLAN verbunden") end
            -- kurz warten, bis die IP-Adresse steht
            UIManager:scheduleIn(1.5, function() if not stopped then on_ready() end end)
        elseif tries >= 45 then
            on_fail("Kein WLAN. Ist ein bekanntes Netz in Reichweite?")
        else
            UIManager:scheduleIn(1, poll)
        end
    end
    UIManager:scheduleIn(1, poll)
    return function() stopped = true end
end

-- Nach getaner Arbeit: Hat die App das WLAN eingeschaltet, schaltet sie es nach
-- kurzer Pause wieder aus (folgt gleich der nächste Download, bleibt es an).
function Wifi.release()
    if not Wifi.ours or not Device:isKindle() then return end
    if Wifi.off_task then UIManager:unschedule(Wifi.off_task) end
    Wifi.off_task = function()
        Wifi.off_task, Wifi.ours = nil, false
        lipc("lipc-set-prop com.lab126.cmd wirelessEnable 0")
    end
    UIManager:scheduleIn(20, Wifi.off_task)
end

return Wifi
