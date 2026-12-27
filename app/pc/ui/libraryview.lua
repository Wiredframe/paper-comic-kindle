-- Startbildschirm mit drei Tabs wie in Paper Comic Reader: Zuletzt, Bibliothek, Lesezeichen.
-- E-Ink-gerecht wird seitenweise geblättert (Wischen oder Pfeile), nicht gescrollt.
-- Tippen öffnet, Halten auf einem Heft zeigt die Details.
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Library = require("pc/library")
local T = require("pc/ui/theme")

local TABS = { { id = "recents", label = "Zuletzt" }, { id = "library", label = "Bibliothek" }, { id = "bookmarks", label = "Lesezeichen" } }

local LibraryView = InputContainer:extend{
    library = nil,
    covers_fullscreen = true,
}

function LibraryView:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.images = {}
    self.dithered = true
    self.tab = G_reader_settings:readSetting("pc_tab") or (#self.library:recents() > 0 and "recents" or "library")
    self.pages = { recents = 1, library = 1, bookmarks = 1 }
    self.queries = {} -- Suche je Tab (Bibliothek, Lesezeichen), nicht gespeichert
end

-- Bilder (Cover, Vorschauen) einmal dekodieren und bis zum Seitenwechsel behalten.
function LibraryView:cached(key, make)
    local look = self.library.config:look()
    key = key .. "|" .. look.saturation .. "|" .. look.gamma -- nach geänderter Einstellung neu
    if self.images[key] == nil then self.images[key] = make() or false end
    return self.images[key] or nil
end

function LibraryView:freeCovers()
    for _, bb in pairs(self.images) do if bb then bb:free() end end
    self.images = {}
end

function LibraryView:drawCover(bb, c, x, y, w, h, valign)
    return T.fitImage(bb, function(iw, ih)
        return self:cached(c.id .. (c.coverName or "") .. iw .. "x" .. ih, function() return self.library:coverImage(c, iw, ih) end)
    end, c.coverAspect, x, y, w, h, valign)
end

function LibraryView:hit(x, y, w, h, tap, hold)
    self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, tap = tap, hold = hold }
end

function LibraryView:paintTo(bb, x0, y0)
    local s = T.s
    local W, H = self.dimen.w, self.dimen.h
    local m = s(14)
    self.hits = {}
    bb:paintRect(0, 0, W, H, T.white)

    local _, th = T.text(bb, m, m, "Paper Comic", 24, { bold = true })
    local mw = T.text(bb, W - m, m + s(2), "•••", 20, { bold = true, align = "right" })
    local bat = require("pc/ui/quickmenu").battery()
    if bat then T.text(bb, W - m - mw - s(16), m + s(8), bat, 13, { color = T.gray, align = "right" }) end
    self:hit(W - s(220), 0, s(220), th + 2 * m, function() self:showMenu() end)
    local top = m + th + s(12)

    -- Tab-Leiste unten
    local tab_h = s(56)
    local tab_y = H - tab_h
    bb:paintRect(0, tab_y, W, 1, T.line)
    local tw = math.floor(W / #TABS)
    for i, t in ipairs(TABS) do
        local active = t.id == self.tab
        local tx = (i - 1) * tw
        if active then bb:paintRect(tx + s(24), tab_y, tw - s(48), s(4), T.black) end
        T.text(bb, tx + tw / 2, tab_y + math.floor((tab_h - T.textHeight(14, true)) / 2), t.label, 14,
            { bold = active, color = active and T.black or T.gray, align = "center" })
        self:hit(tx, tab_y, tw, tab_h, function() self:setTab(t.id) end)
    end

    local pager_h = s(44)
    local area = { x = m, y = top, w = W - 2 * m, h = tab_y - pager_h - top }
    local page, count = self["paint_" .. self.tab](self, bb, area)
    T.pager(bb, W, tab_y - pager_h, pager_h, page, count,
        function(...) self:hit(...) end, function(d) self:turn(d) end, function() self:jumpPage(count) end)
end

-- Raster mit cols Spalten in area; cell(bb, item, x, y, w, h) zeichnet eine Zelle.
-- Gibt die Rasterseite und die Seitenzahl zurück.
function LibraryView:grid(bb, area, items, cols, cover_ratio, text_h, cell)
    local s = T.s
    local gap = s(14)
    local cell_w = math.floor((area.w - (cols - 1) * gap) / cols)
    local rows = math.max(1, math.floor(area.h / (cell_w * cover_ratio + text_h) + 0.75))
    local cover_h = math.min(math.floor(cell_w * cover_ratio), math.floor(area.h / rows) - text_h)
    local per_page = rows * cols
    local count = math.max(1, math.ceil(#items / per_page))
    if self.reveal then -- Seite mit diesem Eintrag aufschlagen
        local target = math.ceil(self.reveal / per_page)
        if target ~= self.pages[self.tab] then self:freeCovers() end
        self.pages[self.tab], self.reveal = target, nil
    end
    local page = math.max(1, math.min(self.pages[self.tab], count))
    self.pages[self.tab] = page
    for i = 1, per_page do
        local item = items[(page - 1) * per_page + i]
        if not item then break end
        local x = area.x + ((i - 1) % cols) * (cell_w + gap)
        local y = area.y + math.floor((i - 1) / cols) * (cover_h + text_h)
        cell(bb, item, x, y, cell_w, cover_h)
    end
    return page, count
end

function LibraryView:empty(bb, area, text)
    T.text(bb, area.x, area.y + T.s(20), text, 13, { color = T.gray, max_width = area.w })
    return 1, 1
end

-- Titel eines Tabs; right: Liste von { text, fn } rechtsbündig, mit fn antippbar (fett).
function LibraryView:sectionTitle(bb, area, title, right, count)
    local s = T.s
    local tw, h = T.text(bb, area.x, area.y, title, 18, { bold = true })
    if count then T.text(bb, area.x + tw + s(12), area.y + s(4), count, 13, { color = T.gray }) end
    local x = area.x + area.w
    for _, r in ipairs(right or {}) do
        local w = T.text(bb, x, area.y + s(4), r[1], 13, { bold = r[2] ~= nil, color = r[2] and T.black or T.gray, align = "right" })
        if r[2] then self:hit(x - w - s(12), area.y - s(10), w + s(24), h + s(20), r[2]) end
        x = x - w - s(32)
    end
    local d = h + T.s(10)
    area.y, area.h = area.y + d, area.h - d
end

-- Filter und Sortierung der Bibliothek, wie in Paper Comic Reader (Nur Favoriten,
-- Nur geladen, Discover-Filter), für E-Ink als Chips über dem Raster.
local FILTERS = {
    { id = "all", label = "Alle" },
    { id = "new", label = "Nie geöffnet", match = function(c) return (c.openCount or 0) == 0 and not c.dateOpened and not c.isRead end },
    { id = "started", label = "Angefangen", match = function(c) return c.dateOpened ~= nil and not c.isRead and (c.lastReadPage or 0) > 0 end },
    { id = "fav", label = "Favoriten", match = function(c) return c.isFavorite end },
    { id = "local", label = "Auf dem Kindle", match = function(c, lib) return lib:isLocal(c) end },
}
local SORTS = {
    { id = "series", label = "Reihe" },
    { id = "added", label = "Neu hinzugefügt", short = "Neueste", before = function(a, b) return (a.dateAdded or 0) > (b.dateAdded or 0) end },
    { id = "opened", label = "Oft geöffnet", short = "Beliebt", before = function(a, b) return (a.openCount or 0) > (b.openCount or 0) end },
    { id = "random", label = "Gemischt" },
}
local function byId(list, id) for _, x in ipairs(list) do if x.id == id then return x end end return list[1] end

function LibraryView:libraryItems()
    local f = byId(FILTERS, G_reader_settings:readSetting("pc_filter"))
    local so = byId(SORTS, G_reader_settings:readSetting("pc_sort"))
    local out = {}
    for _, c in ipairs(self.library:visible()) do
        if (not f.match or f.match(c, self.library)) and (not self.queries.library or self:matches(c, self.queries.library)) then out[#out + 1] = c end
    end
    if so.before then
        -- stabil: bei Gleichstand die Reihenfolge der Reihe behalten
        local pos = {}
        for i, c in ipairs(out) do pos[c] = i end
        table.sort(out, function(a, b)
            if so.before(a, b) then return true end
            if so.before(b, a) then return false end
            return pos[a] < pos[b]
        end)
    elseif so.id == "random" then
        -- je Sitzung gleich gemischt, damit Blättern stabil bleibt
        self.shuffle_seed = self.shuffle_seed or os.time()
        local key = {}
        for _, c in ipairs(out) do key[c] = tonumber((c.id or ""):gsub("%X", ""):sub(1, 7), 16) or 0 end
        local seed = self.shuffle_seed % 1000003
        table.sort(out, function(a, b) return (key[a] * 31 + seed) % 1000003 < (key[b] * 31 + seed) % 1000003 end)
    end
    return out, f, so
end

-- Suche: eine Zahl trifft die Heftnummer genau (2957 findet Topolino 2957), sonst
-- Teilwörter in Titel, Untertitel, Dateiname und den Titeln der Geschichten.
function LibraryView:matches(c, q)
    if q:match("^%d+$") then
        if c.issueNumber then return tostring(c.issueNumber) == q end
        return (c.title or ""):match("%f[%d]" .. q .. "%f[%D]") ~= nil
    end
    local function has(v) return v and tostring(v):lower():find(q, 1, true) end
    if has(Library.displayTitle(c)) or has(c.title) or has(c.issueTitle) or has(c.fileName) then return true end
    for _, st in ipairs(c.stories or {}) do if has(st.title) then return true end end
    return false
end

function LibraryView:search()
    local InputDialog = require("ui/widget/inputdialog")
    local d
    d = InputDialog:new{
        title = self.tab == "bookmarks" and "Lesezeichen suchen" or "Heft suchen",
        input = self.queries[self.tab] or "",
        input_hint = self.tab == "bookmarks" and "Titel der Geschichte" or "Nummer oder Titel, z. B. 2957",
        buttons = {{
            { text = "Abbrechen", id = "close", callback = function() UIManager:close(d) end },
            { text = "Suchen", is_enter_default = true, callback = function()
                local q = d:getInputText():gsub("^%s+", ""):gsub("%s+$", ""):lower()
                UIManager:close(d)
                self.queries[self.tab] = q ~= "" and q or nil
                self.pages[self.tab] = 1
                self:freeCovers()
                UIManager:setDirty(self, "full")
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

function LibraryView:jumpPage(count)
    local InputDialog = require("ui/widget/inputdialog")
    local d
    d = InputDialog:new{
        title = "Zu Seite springen (1 bis " .. count .. ")", input_type = "number",
        buttons = {{
            { text = "Abbrechen", id = "close", callback = function() UIManager:close(d) end },
            { text = "Springen", is_enter_default = true, callback = function()
                local n = tonumber(d:getInputText())
                UIManager:close(d)
                if not n then return end
                self.pages[self.tab] = math.max(1, math.min(count, math.floor(n)))
                self:freeCovers()
                UIManager:setDirty(self, "full")
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

function LibraryView:chooseFilter()
    local ButtonDialog = require("ui/widget/buttondialog")
    local current = byId(FILTERS, G_reader_settings:readSetting("pc_filter")).id
    local dialog
    local buttons = {}
    for _, f in ipairs(FILTERS) do
        buttons[#buttons + 1] = {{ text = (f.id == current and "✓ " or "") .. f.label, callback = function()
            UIManager:close(dialog)
            G_reader_settings:saveSetting("pc_filter", f.id)
            self.pages.library = 1
            self:freeCovers()
            UIManager:setDirty(self, "partial")
        end }}
    end
    dialog = ButtonDialog:new{ title = "Filter", buttons = buttons }
    UIManager:show(dialog)
end

-- Aktive Suche als Chip mit ×, Tippen auf den Chip ändert sie, × beendet sie.
function LibraryView:searchChip(bb, area)
    local s = T.s
    local x, y, h = area.x, area.y, s(40)
    local label = "Suche: „" .. self.queries[self.tab] .. "“"
    local w = T.text(bb, -10000, 0, label, 12, { bold = true }) + s(28)
    bb:paintRoundedRect(x, y, w, h, T.black, s(20))
    T.text(bb, x + s(14), y + math.floor((h - T.textHeight(12, true)) / 2), label, 12, { bold = true, color = T.white })
    self:hit(x, y - s(6), w, h + s(12), function() self:search() end)
    local cx = x + w + s(10)
    local cw = T.text(bb, -10000, 0, "× Alle zeigen", 12, { bold = true }) + s(28)
    bb:paintBorder(cx, y, cw, h, s(1), T.line, s(20))
    T.text(bb, cx + s(14), y + math.floor((h - T.textHeight(12, true)) / 2), "× Alle zeigen", 12, { bold = true })
    self:hit(cx, y - s(6), cw, h + s(12), function()
        self.queries[self.tab] = nil
        self.pages[self.tab] = 1
        self:freeCovers()
        UIManager:setDirty(self, "full")
    end)
    local d = h + s(16)
    area.y, area.h = area.y + d, area.h - d
end

function LibraryView:chooseSort()
    local ButtonDialog = require("ui/widget/buttondialog")
    local current = byId(SORTS, G_reader_settings:readSetting("pc_sort")).id
    local dialog
    local buttons = {}
    for _, so in ipairs(SORTS) do
        buttons[#buttons + 1] = {{ text = (so.id == current and "✓ " or "") .. so.label, callback = function()
            UIManager:close(dialog)
            G_reader_settings:saveSetting("pc_sort", so.id)
            if so.id == "random" then self.shuffle_seed = os.time() end
            self.pages.library = 1
            self:freeCovers()
            UIManager:setDirty(self, "partial")
        end }}
    end
    dialog = ButtonDialog:new{ title = "Sortieren", buttons = buttons }
    UIManager:show(dialog)
end

-- Zufall wie in Paper Comic Reader: zeigt ein Heft (Details), öffnet nichts ungefragt.
function LibraryView:randomComic()
    local items = self:libraryItems()
    if #items == 0 then return end
    local pick = items[math.random(#items)]
    if #items > 1 and pick == self.last_random then pick = items[math.random(#items)] end
    self.last_random = pick
    self:showDetail(pick)
end

-- Lesezeichen, bei aktiver Suche nur die, deren Geschichte passt.
function LibraryView:bookmarkItems(all)
    all = all or self.library:allBookmarks()
    local q = self.queries.bookmarks
    if not q then return all end
    local out = {}
    for _, e in ipairs(all) do
        if e.bookmark.storyTitle and e.bookmark.storyTitle:lower():find(q, 1, true) then out[#out + 1] = e end
    end
    return out
end

-- Zufall markiert ein Lesezeichen und schlägt seine Seite auf, geöffnet wird erst mit Tippen.
function LibraryView:randomBookmark()
    local marks = self:bookmarkItems()
    if #marks == 0 then return end
    local i = math.random(#marks)
    if #marks > 1 and marks[i].bookmark == self.selected then i = i % #marks + 1 end
    self.selected, self.reveal = marks[i].bookmark, i
    UIManager:setDirty(self, "partial")
end

function LibraryView:clearRecents()
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = "Die Liste „Zuletzt“ leeren?\nFortschritt und Lesezeichen bleiben erhalten.",
        ok_text = "Leeren", cancel_text = "Abbrechen",
        ok_callback = function()
            for _, c in ipairs(self.library.comics) do c.dateOpened = nil end
            self.library.dirty = true
            self.library:save()
            self.pages.recents = 1
            self:refreshAfter()
        end,
    })
end

-- Bibliothek: drei Spalten, große Cover.
function LibraryView:paint_library(bb, area)
    local s = T.s
    local comics, filter, sort = self:libraryItems()
    self:sectionTitle(bb, area, "Bibliothek", {
        { "Suchen", function() self:search() end },
        { "Zufall", #comics > 0 and function() self:randomComic() end or nil },
        { filter.id == "all" and "Filter" or filter.label, function() self:chooseFilter() end },
        { sort.short or sort.label, function() self:chooseSort() end },
    }, tostring(#comics))
    if #self.library:visible() == 0 then
        return self:empty(bb, area, "Noch keine Hefte. CBZ-Dateien nach " .. self.library.config.sources[1].root
            .. " kopieren oder unter Einstellungen einen Samba-Server eintragen.")
    end
    if self.queries.library then
        self:searchChip(bb, area)
        if #comics == 0 then return self:empty(bb, area, "Nichts gefunden für „" .. self.queries.library .. "“.") end
    elseif #comics == 0 then
        return self:empty(bb, area, "Keine Hefte für den Filter „" .. filter.label .. "“.")
    end
    return self:comicGrid(bb, area, comics)
end

-- Drei Spalten mit Cover, Fortschritt, Titel und Untertitel (Bibliothek und Zuletzt).
function LibraryView:comicGrid(bb, area, comics)
    local s = T.s
    local t1, t2 = T.textHeight(13, true), T.textHeight(11)
    local text_h = s(6) + s(3) + s(5) + t1 + t2 + s(16)
    return self:grid(bb, area, comics, 3, 1.5, text_h, function(bb_, c, x, y, w, h)
        self:drawCover(bb_, c, x, y, w, h)
        local ty = y + h + s(6)
        local p = Library.progress(c)
        if c.isRead then T.progressBar(bb_, x, ty, w, s(3), 1, T.gray)
        elseif p > 0 then T.progressBar(bb_, x, ty, w, s(3), p) end
        ty = ty + s(8)
        local cloud = self.library:isRemote(c) and T.cloud(bb_, x + w, ty, t1) or 0
        T.text(bb_, x, ty, Library.displayTitle(c), 13, { bold = true, max_width = w - cloud })
        local sub = Library.displaySubtitle(c) or (c.pageCount > 0 and (c.pageCount .. " Seiten")) or ""
        if sub ~= "" then T.text(bb_, x, ty + t1, sub, 11, { color = T.gray, max_width = w }) end
        self:hit(x, y, w, h + text_h - s(10), function() self:open(c) end, function() self:showDetail(c) end)
    end)
end

-- Weiterlesen: die zuletzt geöffneten Hefte, neueste zuerst, im selben Raster wie die Bibliothek.
function LibraryView:paint_recents(bb, area)
    local recents = self.library:recents()
    self:sectionTitle(bb, area, "Weiterlesen", #recents > 0 and {
        { "Leeren", function() self:clearRecents() end },
    } or nil, #recents > 0 and tostring(#recents) or nil)
    if #recents == 0 then return self:empty(bb, area, "Noch nichts gelesen. Ein Heft aus der Bibliothek öffnen.") end
    return self:comicGrid(bb, area, recents)
end

-- Lesezeichen: Seitenvorschauen in drei Spalten, neueste zuerst.
function LibraryView:paint_bookmarks(bb, area)
    local s = T.s
    local all = self.library:allBookmarks()
    local marks = self:bookmarkItems(all)
    self:sectionTitle(bb, area, "Lesezeichen", #all > 0 and {
        { "Suchen", function() self:search() end },
        { "Zufall", #marks > 0 and function() self:randomBookmark() end or nil },
    } or nil, #all > 0 and tostring(#marks) or nil)
    if #all == 0 then return self:empty(bb, area, "Noch keine Lesezeichen. Im Leser in die Mitte tippen und „Merken“ wählen.") end
    if self.queries.bookmarks then
        self:searchChip(bb, area)
        if #marks == 0 then return self:empty(bb, area, "Kein Lesezeichen zu „" .. self.queries.bookmarks .. "“.") end
    end
    local t1, t2 = T.textHeight(13, true), T.textHeight(11)
    local text_h = s(8) + t1 + t2 + s(16)
    return self:grid(bb, area, marks, 3, 1.5, text_h, function(bb_, e, x, y, w, h)
        local c, b = e.comic, e.bookmark
        local ix, iy, iw_, ih_ = T.fitImage(bb_, function(iw, ih)
            return self:cached(c.id .. b.pageIndex .. iw .. "x" .. ih, function() return self.library:thumbImage(c, b.pageIndex, iw, ih) end)
        end, b.pageAspect or self.library:thumbAspect(c, b.pageIndex), x, y, w, h)
        if b == self.selected then bb_:paintBorder(ix - s(5), iy - s(5), iw_ + s(10), ih_ + s(10), s(5), T.black) end
        local ty = y + h + s(8)
        local cloud = self.library:isRemote(c) and T.cloud(bb_, x + w, ty, t1) or 0
        -- Zeile 1: Heft und Seite ("Topolino 1867 · S. 43"), Zeile 2 ganz für die Geschichte
        local suffix = " · S. " .. (b.pageIndex + 1)
        local pw = T.text(bb_, -10000, 0, suffix, 13)
        local tw = T.text(bb_, x, ty, Library.displayTitle(c), 13, { bold = true, max_width = w - pw - cloud })
        T.text(bb_, x + tw, ty, suffix, 13, { color = T.gray })
        if b.storyTitle then T.text(bb_, x, ty + t1, b.storyTitle, 11, { max_width = w }) end
        self:hit(x, y, w, h + text_h - s(10), function() self:open(c, b.pageIndex) end, function() self:bookmarkMenu(c, b) end)
    end)
end

function LibraryView:setTab(id)
    if id == self.tab then return end
    self.tab = id
    self.selected = nil
    G_reader_settings:saveSetting("pc_tab", id)
    self:freeCovers()
    UIManager:setDirty(self, "partial")
end

function LibraryView:turn(d)
    local p = math.max(1, self.pages[self.tab] + d)
    if p == self.pages[self.tab] then return end
    self.pages[self.tab] = p
    self:freeCovers()
    UIManager:setDirty(self, "partial")
end

function LibraryView:findHit(ges)
    for _, h in ipairs(self.hits or {}) do
        if ges.pos.x >= h.x and ges.pos.x < h.x + h.w and ges.pos.y >= h.y and ges.pos.y < h.y + h.h then return h end
    end
end

function LibraryView:onTap(_, ges)
    local h = self:findHit(ges)
    if h and h.tap then h.tap() end
    return true
end

function LibraryView:onHold(_, ges)
    local h = self:findHit(ges)
    if h and h.hold then h.hold() end
    return true
end

function LibraryView:onSwipe(_, ges)
    if ges.direction == "west" or ges.direction == "north" then self:turn(1)
    elseif ges.direction == "east" or ges.direction == "south" then self:turn(-1) end
    return true
end

function LibraryView:refreshAfter()
    self:freeCovers()
    UIManager:setDirty(self, "full")
end

function LibraryView:open(c, page)
    self.selected = nil
    if not self.library:isLocal(c) then
        UIManager:show(require("pc/ui/download"):new{
            library = self.library, comic = c,
            on_ready = function() self:freeCovers() self:open(c, page) end,
        })
        return
    end
    local ReaderView = require("pc/ui/readerview")
    UIManager:show(ReaderView:new{
        library = self.library, comic = c, start_page = page,
        on_close = function() self:refreshAfter() end,
        on_open_other = function(other) self:open(other) end,
    }, "full")
end

function LibraryView:showDetail(c)
    local DetailView = require("pc/ui/detailview")
    UIManager:show(DetailView:new{
        library = self.library, comic = c,
        on_open = function(page) self:open(c, page) end,
        on_close = function() self:refreshAfter() end,
    }, "full")
end

function LibraryView:bookmarkMenu(c, b)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        title = Library.displayTitle(c) .. ", Seite " .. (b.pageIndex + 1),
        buttons = {
            {{ text = "Öffnen", callback = function() UIManager:close(dialog) self:open(c, b.pageIndex) end }},
            {{ text = "Lesezeichen löschen", callback = function()
                UIManager:close(dialog)
                self.library:removeBookmark(c, b)
                self.library:save()
                self:refreshAfter()
            end }},
        },
    }
    UIManager:show(dialog)
end

function LibraryView:showMenu()
    local rows = {
        { text = "Einstellungen", callback = function()
            UIManager:show(require("pc/ui/settingsview"):new{
                library = self.library, on_close = function() self:refreshAfter() end,
            }, "full")
        end },
        { text = "Bibliothek neu einlesen", callback = function() self:rescan() end },
    }
    if require("pc/backup").find(self.library.config) then
        rows[#rows + 1] = { text = "Backup importieren", callback = function() self:importBackup() end }
    end
    rows[#rows + 1] = { text = "Paper Comic beenden", callback = function() UIManager:quit(0) end }
    require("pc/ui/quickmenu").show(rows, function() UIManager:setDirty(self, "ui") end)
end

-- Lokale Quellen sofort, Samba danach (blockiert kurz, deshalb mit Hinweis).
function LibraryView:rescan()
    local InfoMessage = require("ui/widget/infomessage")
    self.library:refresh()
    local has_remote = false
    for _, src in pairs(self.library.sources) do if src.fetch then has_remote = true end end
    local function done(err)
        require("pc/wifi").release()
        self.library:save()
        self.library:scanPending(function() self:freeCovers() UIManager:setDirty(self, "ui") end)
        self:refreshAfter()
        if err then UIManager:show(InfoMessage:new{ text = "Samba: " .. err }) end
    end
    if not has_remote then return done() end
    local msg = InfoMessage:new{ text = "Lese den Server …" }
    UIManager:show(msg)
    UIManager:forceRePaint()
    local function go()
        local err = self.library:refreshRemote()
        UIManager:close(msg)
        done(err)
    end
    require("pc/wifi").whenConnected(function() UIManager:nextTick(go) end, function(err)
        UIManager:close(msg)
        done(err)
    end)
end

function LibraryView:importBackup()
    local InfoMessage = require("ui/widget/infomessage")
    local Backup = require("pc/backup")
    local path = Backup.find(self.library.config)
    local msg = InfoMessage:new{ text = "Importiere das Backup …" }
    UIManager:show(msg)
    UIManager:forceRePaint()
    UIManager:nextTick(function()
        local ok, stats, err = pcall(Backup.import, self.library, path)
        UIManager:close(msg)
        local text
        if ok and stats then
            os.rename(path, path .. ".importiert")
            text = string.format("Backup importiert: %d Hefte zugeordnet, %d neu vom Server, %d Lesezeichen.",
                stats.matched, stats.added, stats.bookmarks)
            if not self.library.sources.smb then text = text .. "\nHefte vom Server erscheinen, sobald Samba eingerichtet ist." end
        else
            text = "Import fehlgeschlagen: " .. tostring(ok and err or stats)
        end
        self:refreshAfter()
        UIManager:show(InfoMessage:new{ text = text })
    end)
end

function LibraryView:onCloseWidget()
    self:freeCovers()
end

return LibraryView
