-- Seitenübersicht im Leser: 4 x 4 Vorschauen je Rasterseite, die aktuelle Seite umrandet,
-- Seiten mit Lesezeichen markiert. Fehlende Vorschauen entstehen reihenweise; jede fertige
-- Reihe wird einzeln sauber aufgefrischt (kein schneller Schwarzweiß-Modus, der Farbbilder
-- halb zeichnet). Danach liegen sie als JPEG in Zellengröße im Cache und öffnen sofort.
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Library = require("pc/library")
local T = require("pc/ui/theme")

local COLS, ROWS = 4, 4

local PageGrid = InputContainer:extend{
    library = nil, comic = nil, pages = nil, current = 0, on_select = nil,
    covers_fullscreen = true,
}

function PageGrid:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.dithered = true
    self.images = {}
    self.count = self.pages.count
    self.page = math.floor(self.current / (COLS * ROWS)) + 1
    self.page_count = math.ceil(self.count / (COLS * ROWS))
    self:layout()
    self:generate()
end

function PageGrid:layout()
    local s = T.s
    local W, H = self.dimen.w, self.dimen.h
    local L = { m = s(14), bar = s(48), footer = s(44), gap = s(10), label = T.textHeight(11) + s(4) }
    L.cell_w = math.floor((W - 2 * L.m - (COLS - 1) * L.gap) / COLS)
    L.top = L.bar + s(12)
    L.cell_h = math.floor((H - L.top - L.footer) / ROWS)
    L.img_h = L.cell_h - L.label - s(8)
    self.L = L
    Library.thumb_box = { w = L.cell_w, h = L.img_h }
end

function PageGrid:range()
    local first = (self.page - 1) * COLS * ROWS
    return first, math.min(self.count - 1, first + COLS * ROWS - 1)
end

-- Fehlende Vorschauen reihenweise erzeugen, jede fertige Reihe einzeln auffrischen.
function PageGrid:generate()
    local gen = {}
    self.gen = gen
    local first, last = self:range()
    local row = 0
    local function step()
        if self.gen ~= gen or self.closed then return end
        local a = first + row * COLS
        if a > last then return end
        local b = math.min(last, a + COLS - 1)
        local made = false
        for i = a, b do
            if not self.library:hasThumb(self.comic, i) then
                self.library:makeThumb(self.comic, i, self.pages)
                made = true
            end
        end
        if made then
            local L = self.L
            local region = Geom:new{ x = 0, y = L.top + row * L.cell_h - T.s(6), w = self.dimen.w, h = L.cell_h + T.s(6) }
            UIManager:setDirty(self, function() return "partial", region, true end)
        end
        row = row + 1
        UIManager:scheduleIn(made and 0.05 or 0, step)
    end
    UIManager:scheduleIn(0.15, step)
end

function PageGrid:image(i, w, h)
    local k = i .. ":" .. w .. "x" .. h
    if not self.images[k] then self.images[k] = self.library:thumbImage(self.comic, i, w, h) end
    return self.images[k]
end

function PageGrid:freeImages()
    for _, bb in pairs(self.images) do bb:free() end
    self.images = {}
end

function PageGrid:hit(x, y, w, h, fn) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn } end

function PageGrid:paintTo(bb, x0, y0)
    local s = T.s
    local W, H = self.dimen.w, self.dimen.h
    local m = s(14)
    self.hits = {}
    bb:paintRect(0, 0, W, H, T.white)

    local bar = s(48)
    local ty = math.floor((bar - T.textHeight(14, true)) / 2)
    T.text(bb, m, ty, "‹ Zurück", 14, { bold = true })
    self:hit(0, 0, W / 3, bar, function() self:close() end)
    T.text(bb, W / 2, ty, Library.displayTitle(self.comic), 14, { bold = true, align = "center", max_width = W / 2 })
    T.text(bb, W - m, ty, string.format("Seite %d / %d", self.current + 1, self.count), 14, { align = "right", color = T.gray })
    bb:paintRect(0, bar, W, 1, T.line)

    local L = self.L
    local footer, gap, cell_w, top, cell_h, img_h = L.footer, L.gap, L.cell_w, L.top, L.cell_h, L.img_h
    local first, last = self:range()
    for i = first, last do
        local k = i - first
        local cx = m + (k % COLS) * (cell_w + gap)
        local cy = top + math.floor(k / COLS) * cell_h
        local ix, iy, iw, ih = T.fitImage(bb, function(w, h) return self:image(i, w, h) end, self.library:thumbAspect(self.comic, i), cx, cy, cell_w, img_h)
        if not self.library:hasThumb(self.comic, i) then
            T.text(bb, ix + iw / 2, iy + ih / 2 - s(12), tostring(i + 1), 16, { align = "center", color = T.gray })
        end
        if i == self.current then
            bb:paintBorder(ix - s(4), iy - s(4), iw + 2 * s(4), ih + 2 * s(4), s(3), T.black)
        end
        if self.library:bookmarkAt(self.comic, i) then
            T.ribbon(bb, ix + iw - s(22), iy, s(14), s(22), true)
        end
        T.text(bb, cx + cell_w / 2, cy + img_h + s(5), tostring(i + 1), 11,
            { align = "center", bold = i == self.current, color = i == self.current and T.black or T.gray })
        self:hit(cx, cy, cell_w, cell_h, function() self:select(i) end)
    end
    T.pager(bb, W, H - footer, footer, self.page, self.page_count,
        function(...) self:hit(...) end, function(d) self:turn(d) end)
end

function PageGrid:turn(d)
    local p = math.max(1, math.min(self.page_count, self.page + d))
    if p == self.page then return end
    self.page = p
    self:freeImages()
    self:generate()
    UIManager:setDirty(self, "partial")
end

function PageGrid:select(i)
    self:close()
    if self.on_select then self.on_select(i) end
end

function PageGrid:onTap(_, ges)
    for _, h in ipairs(self.hits or {}) do
        if ges.pos.x >= h.x and ges.pos.x < h.x + h.w and ges.pos.y >= h.y and ges.pos.y < h.y + h.h then
            h.fn()
            return true
        end
    end
    return true
end

function PageGrid:onSwipe(_, ges)
    if ges.direction == "west" or ges.direction == "north" then self:turn(1)
    elseif ges.direction == "east" or ges.direction == "south" then self:turn(-1) end
    return true
end

function PageGrid:close()
    self.closed = true
    UIManager:close(self, "full")
end

function PageGrid:onCloseWidget()
    self.closed = true
    self:freeImages()
end

return PageGrid
