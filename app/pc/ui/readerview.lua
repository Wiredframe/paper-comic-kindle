-- Leser: eine Seite im Vollbild, sonst nichts. Tippen links/rechts blättert,
-- Tippen in die Mitte zeigt eine schmale Leiste mit Zurück und Seitenzahl.
-- Langes Drücken vergrößert die Stelle, Wischen verschiebt sie, Tippen zeigt wieder die ganze Seite.
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Library = require("pc/library")
local Pages = require("pc/pages")
local T = require("pc/ui/theme")

local ZOOM = 1.5
local ZOOM_STEP = 0.5 -- Weg je Wischen, Anteil des Bildschirms

local ReaderView = InputContainer:extend{
    library = nil,
    comic = nil,
    on_close = nil,
    covers_fullscreen = true,
}

function ReaderView:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.dithered = true
    self.cache = {}
    self.turns = 0
    self.pages = Pages.open(self.library:localPath(self.comic))
    if self.pages and self.pages.count ~= self.comic.pageCount then self.comic.pageCount = self.pages.count end
    self.index = math.max(0, math.min(self.start_page or self.comic.lastReadPage or 0, (self.comic.pageCount or 1) - 1))
    if not self.start_page and self.comic.isRead and self.index >= self.comic.pageCount - 1 then self.index = 0 end
    self.library:markOpened(self.comic)
end

function ReaderView:render(i, detail)
    local config = self.library.config
    return self.pages:render(i + 1, self.dimen.w, self.dimen.h, config:look(), config:get("fill_margin"), config:get("crop"), detail)
end

function ReaderView:pageImage(i)
    if not self.pages or i < 0 or i >= self.pages.count then return nil end
    if not self.cache[i] then self.cache[i] = self:render(i) or false end
    return self.cache[i] or nil
end

-- Zeigt den vergrößerten Ausschnitt um x, y (Anteile des Seitenbilds). Neu gerendert, also scharf;
-- das normale Seitenbild bleibt im Cache, damit es beim Zurückzoomen sofort da ist.
function ReaderView:zoomTo(x, y)
    local bb, cx, cy = self:render(self.index, { factor = ZOOM, x = x, y = y })
    if not bb then return end
    self:freeZoom()
    self.zoom = { bb = bb, x = cx, y = cy }
    UIManager:setDirty(self, "partial")
end

function ReaderView:freeZoom()
    if self.zoom then self.zoom.bb:free() end
    self.zoom = nil
end

-- Nur die aktuelle Seite und ihre Nachbarn behalten.
function ReaderView:trimCache()
    for i, bb in pairs(self.cache) do
        if math.abs(i - self.index) > 1 then
            if bb then bb:free() end
            self.cache[i] = nil
        end
    end
end

function ReaderView:paintTo(bb, x0, y0)
    local W, H = self.dimen.w, self.dimen.h
    bb:paintRect(x0, y0, W, H, T.white)
    local img = self.zoom and self.zoom.bb or self:pageImage(self.index)
    if img then
        local iw, ih = img:getWidth(), img:getHeight()
        bb:blitFrom(img, x0 + math.floor((W - iw) / 2), y0 + math.floor((H - ih) / 2), 0, 0, iw, ih)
    else
        T.text(bb, W / 2, H / 2, "Seite konnte nicht geladen werden", 14, { align = "center", color = T.gray })
    end
    if self.chrome then self:paintChrome(bb) end
end

-- Leiste oben: Zurück und Lesezeichen. Leiste unten: Seitenübersicht, Titel, Seitenzahl (Tippen springt zu einer Seite), Fortschritt.
function ReaderView:paintChrome(bb)
    local s = T.s
    local W, H = self.dimen.w, self.dimen.h
    local bar, m = s(52), s(14)
    self.hits = {}
    local hit = function(x, y, w, h, fn) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn } end

    bb:paintRect(0, 0, W, bar, T.white)
    bb:paintRect(0, bar, W, 1, T.line)
    local ty = math.floor((bar - T.textHeight(14, true)) / 2)
    T.text(bb, m, ty, "‹ Bibliothek", 14, { bold = true })
    hit(0, 0, W / 3, bar, function() self:close() end)
    local marked = self.library:bookmarkAt(self.comic, self.index)
    local lw = T.text(bb, W - m, ty, marked and "Gemerkt" or "Merken", 14, { bold = marked, align = "right" })
    T.ribbon(bb, W - m - lw - s(22), math.floor((bar - s(22)) / 2), s(14), s(22), marked)
    hit(W * 2 / 3, 0, W / 3, bar, function() self:toggleBookmark() end)
    local Quick = require("pc/ui/quickmenu")
    local bat = Quick.battery()
    T.text(bb, W / 2, ty, "Licht" .. (bat and ("  ·  " .. bat) or ""), 13, { align = "center", color = T.gray })
    hit(W / 3, 0, W / 3, bar, function()
        Quick.show({ { text = "Einstellungen", callback = function()
            UIManager:show(require("pc/ui/settingsview"):new{ library = self.library, on_close = function()
                -- neu rendern mit Sättigung, Kontrast und Rändern
                for _, img in pairs(self.cache) do if img then img:free() end end
                self.cache = {}
                UIManager:setDirty(self, "full")
            end }, "full")
        end } }, function() UIManager:setDirty(self, "ui") end)
    end)

    local by = H - bar - s(16)
    bb:paintRect(0, by, W, H - by, T.white)
    bb:paintRect(0, by, W, 1, T.line)
    local iy = by + math.floor((bar - s(20)) / 2)
    T.gridIcon(bb, m, iy, s(20))
    T.text(bb, m + s(28), by + ty, "Übersicht", 14, { bold = true })
    hit(0, by, W / 3, H - by, function() self:showGrid() end)
    T.text(bb, W / 2, by + ty, Library.displayTitle(self.comic), 13, { align = "center", color = T.gray, max_width = W / 3 })
    T.text(bb, W - m, by + ty, string.format("%d / %d", self.index + 1, self.pages and self.pages.count or 0), 14, { bold = true, align = "right" })
    hit(W * 2 / 3, by, W / 3, H - by, function() self:jumpPage() end)
    local frac = self.pages and self.pages.count > 1 and self.index / (self.pages.count - 1) or 0
    T.progressBar(bb, m, H - s(12), W - 2 * m, s(3), frac)
end

function ReaderView:toggleBookmark()
    local b = self.library:bookmarkAt(self.comic, self.index)
    if b then
        self.library:removeBookmark(self.comic, b)
        UIManager:setDirty(self, "ui")
        return
    end
    b = self.library:addBookmark(self.comic, self.index, self.pages)
    self.library:save()
    UIManager:setDirty(self, "ui")
    local stories = self.comic.stories or {}
    if b and #stories > 0 then
        local ButtonDialog = require("ui/widget/buttondialog")
        local dialog
        local buttons = {}
        for i, st in ipairs(stories) do
            buttons[#buttons + 1] = {{ text = st.title, callback = function()
                UIManager:close(dialog)
                self.library:setBookmarkStory(b, st, i)
            end }}
        end
        buttons[#buttons + 1] = {{ text = "Ohne Geschichte", callback = function() UIManager:close(dialog) end }}
        dialog = ButtonDialog:new{ title = "Zu welcher Geschichte gehört die Seite?", buttons = buttons }
        UIManager:show(dialog)
    end
end

function ReaderView:jumpPage()
    if not self.pages then return end
    require("pc/ui/jumpdialog")(self.pages.count, function(n)
        self.chrome = false
        self:goTo(n - 1, "full")
    end)
end

function ReaderView:showGrid()
    if not self.pages then return end
    local PageGrid = require("pc/ui/pagegrid")
    UIManager:show(PageGrid:new{
        library = self.library, comic = self.comic, pages = self.pages, current = self.index,
        on_select = function(i)
            self.chrome = false
            self:goTo(i, "full")
        end,
    }, "full")
end

function ReaderView:goTo(i, refresh)
    if not self.pages then return end
    i = math.max(0, math.min(self.pages.count - 1, i))
    if i == self.index then
        if refresh then UIManager:setDirty(self, refresh) end
        return
    end
    self.index = i
    self.library:setPage(self.comic, i)
    self:trimCache()
    self.turns = self.turns + 1
    local every = self.library.config:get("full_refresh_every")
    local full = every > 0 and self.turns % every == 0
    UIManager:setDirty(self, refresh or (full and "full" or "partial"))
    -- Nächste Seite vorbereiten, sobald diese angezeigt ist.
    UIManager:scheduleIn(0.3, function() self:pageImage(self.index + 1) end)
    if self.turns % 5 == 0 then self.library:save() end
end

function ReaderView:onHold(_, ges)
    if self.zoom then return true end
    local img = self:pageImage(self.index)
    if not img then return true end
    self.chrome = false
    local iw, ih = img:getWidth(), img:getHeight()
    self:zoomTo((ges.pos.x - (self.dimen.w - iw) / 2) / iw, (ges.pos.y - (self.dimen.h - ih) / 2) / ih)
    return true
end

-- Ausschnitt verschieben: Der Inhalt folgt dem Finger, auch schräg.
function ReaderView:panZoom(direction)
    local img = self:pageImage(self.index)
    if not img then return end
    local dx = direction:find("west") and 1 or direction:find("east") and -1 or 0
    local dy = direction:find("north") and 1 or direction:find("south") and -1 or 0
    local z = self.zoom
    local x = z.x + dx * ZOOM_STEP * self.dimen.w / (img:getWidth() * ZOOM)
    local y = z.y + dy * ZOOM_STEP * self.dimen.h / (img:getHeight() * ZOOM)
    -- Am Rand angekommen: kein unnötiger Bildaufbau
    local function limit(v, size, screen)
        local half = math.min(0.5, screen / (size * ZOOM) / 2)
        return math.max(half, math.min(1 - half, v))
    end
    x, y = limit(x, img:getWidth(), self.dimen.w), limit(y, img:getHeight(), self.dimen.h)
    if math.abs(x - z.x) < 0.005 and math.abs(y - z.y) < 0.005 then return end
    self:zoomTo(x, y)
end

function ReaderView:onTap(_, ges)
    if self.zoom then
        self:freeZoom()
        UIManager:setDirty(self, "partial")
        return true
    end
    local x, y, W = ges.pos.x, ges.pos.y, self.dimen.w
    if self.chrome then
        for _, h in ipairs(self.hits or {}) do
            if x >= h.x and x < h.x + h.w and y >= h.y and y < h.y + h.h then
                h.fn()
                return true
            end
        end
    end
    if x < W * 0.3 then
        self:goTo(self.index - 1)
    elseif x > W * 0.7 then
        self:forward()
    else
        self.chrome = not self.chrome
        UIManager:setDirty(self, "ui")
    end
    return true
end

-- Weiterblättern; auf der letzten Seite fragen, ob es mit dem nächsten Heft weitergeht.
function ReaderView:forward()
    if not self.pages or self.index < self.pages.count - 1 then return self:goTo(self.index + 1) end
    local Library = require("pc/library")
    local ButtonDialog = require("ui/widget/buttondialog")
    local nxt = self.library:nextComic(self.comic)
    local dialog
    local buttons = {}
    if nxt and self.on_open_other then
        buttons[#buttons + 1] = {{ text = "Weiter mit " .. Library.displayTitle(nxt), callback = function()
            UIManager:close(dialog)
            local open = self.on_open_other
            self:close()
            open(nxt)
        end }}
    end
    buttons[#buttons + 1] = {{ text = "Zur Bibliothek", callback = function() UIManager:close(dialog) self:close() end }}
    dialog = ButtonDialog:new{ title = "Ende von " .. Library.displayTitle(self.comic), buttons = buttons }
    UIManager:show(dialog)
end

function ReaderView:onSwipe(_, ges)
    if self.zoom then self:panZoom(ges.direction) return true end
    if ges.direction == "west" then self:forward()
    elseif ges.direction == "east" then self:goTo(self.index - 1)
    elseif ges.direction == "south" and ges.pos.y < self.dimen.h * 0.2 then self:close() end
    return true
end

function ReaderView:close()
    UIManager:close(self, "full")
end

function ReaderView:onCloseWidget()
    self:freeZoom()
    for _, bb in pairs(self.cache) do if bb then bb:free() end end
    self.cache = {}
    if self.pages then self.pages:close() self.pages = nil end
    self.library:save()
    if self.on_close then self.on_close() end
end

return ReaderView
