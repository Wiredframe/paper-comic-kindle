-- Kleines Fenster beim Öffnen eines Samba-Hefts: Titel, Fortschritt, Abbrechen.
-- Schaltet bei Bedarf das WLAN ein (pc/wifi) und öffnet nach dem Laden das Heft.
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Library = require("pc/library")
local T = require("pc/ui/theme")

local Download = InputContainer:extend{ library = nil, comic = nil, on_ready = nil }

function Download:init()
    local s = T.s
    local W, H = Screen:getWidth(), Screen:getHeight()
    local w, h = math.floor(W * 0.8), s(210)
    self.dimen = Geom:new{ x = math.floor((W - w) / 2), y = math.floor((H - h) / 2), w = w, h = h }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = Geom:new{ x = 0, y = 0, w = W, h = H } } } }
    self.status = "Verbinde …"
end

function Download:paintTo(bb)
    local s = T.s
    local d = self.dimen
    local m = s(20)
    bb:paintRect(d.x, d.y, d.w, d.h, T.white)
    bb:paintBorder(d.x, d.y, d.w, d.h, s(2), T.black, s(10))
    local y = d.y + m
    local _, th = T.text(bb, d.x + m, y, Library.displayTitle(self.comic), 16, { bold = true, max_width = d.w - 2 * m })
    y = y + th + s(10)
    T.text(bb, d.x + m, y, self.status, 13, { color = T.gray, max_width = d.w - 2 * m })
    y = y + T.textHeight(13) + s(14)
    T.progressBar(bb, d.x + m, y, d.w - 2 * m, s(6), self.fraction or 0)
    local by = d.y + d.h - m - T.textHeight(14, true)
    T.text(bb, d.x + d.w / 2, by, self.failed and "Schließen" or "Abbrechen", 14, { bold = true, align = "center" })
end

local function mb(n) return string.format("%.0f", n / 1048576) end

function Download:update(status, fraction)
    self.status, self.fraction = status, fraction or self.fraction
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

function Download:onShow()
    local function start()
        if self.closed then return end
        self.cancel = nil
        self:update("Lade vom Server …")
        self.cancel = self.library:ensureLocal(self.comic, function(done, total)
            self:update(mb(done) .. " von " .. mb(total) .. " MB", total > 0 and done / total or 0)
        end, function(ok, err)
            self.cancel = nil
            require("pc/wifi").release()
            if self.closed then return end
            if ok then
                UIManager:close(self)
                if self.on_ready then self.on_ready() end
            else
                self.failed = true
                self:update("Fehler: " .. tostring(err))
            end
        end)
    end
    local stop = require("pc/wifi").whenConnected(start, function(err)
        self.cancel = nil
        self.failed = true
        self:update(err)
    end, function(text) self:update(text) end)
    if not self.cancel and not self.failed then self.cancel = stop end
end

function Download:onTap()
    if self.cancel then self.cancel() self.cancel = nil end
    require("pc/wifi").release()
    self.closed = true
    UIManager:close(self)
    return true
end

return Download
