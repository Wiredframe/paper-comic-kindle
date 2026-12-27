-- Details eines Hefts: Cover, Angaben, Lesen/Von vorn/Gelesen und das Inhaltsverzeichnis
-- aus ComicInfo (Geschichten mit Art, Code und Mitwirkenden). Davor die Lesezeichen
-- als Raster mit Vorschaubildern; Geschichten mit Lesezeichen öffnen das Heft an dessen Seite.
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Library = require("pc/library")
local T = require("pc/ui/theme")

local MONATE = { "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember" }

local DetailView = InputContainer:extend{
    library = nil, comic = nil, on_open = nil, on_close = nil,
    covers_fullscreen = true,
}

function DetailView:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.dithered = true
    self.page = 1
    self.thumbs = {}
end

function DetailView:hit(x, y, w, h, fn) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn } end

function DetailView:button(bb, x, y, label, primary, fn)
    local s = T.s
    local tw = T.text(bb, -10000, 0, label, 14, { bold = true }) -- nur messen
    local w, h = tw + s(36), s(48)
    if primary then
        bb:paintRoundedRect(x, y, w, h, T.black, s(8))
        T.text(bb, x + s(18), y + math.floor((h - T.textHeight(14, true)) / 2), label, 14, { bold = true, color = T.white })
    else
        bb:paintBorder(x, y, w, h, s(2), T.black, s(8))
        T.text(bb, x + s(18), y + math.floor((h - T.textHeight(14, true)) / 2), label, 14, { bold = true })
    end
    self:hit(x, y, w, h, fn)
    return w
end

local function dateLabel(c)
    if not c.year then return nil end
    if c.month and MONATE[c.month] then return (c.day and (c.day .. ". ") or "") .. MONATE[c.month] .. " " .. c.year end
    return tostring(c.year)
end

-- Lesezeichen je Geschichte (Nummer in c.stories -> Liste). Der Code ist eindeutig,
-- der Titel nur Ersatz (Geschichten ohne Code).
local function marksByStory(c)
    local marks, by_code, by_title = {}, {}, {}
    for i, st in ipairs(c.stories or {}) do
        marks[i] = {}
        if st.code and not by_code[st.code] then by_code[st.code] = marks[i] end
        if not by_title[st.title] then by_title[st.title] = marks[i] end
    end
    for _, b in ipairs(c.bookmarks or {}) do
        local list = (b.storyCode and by_code[b.storyCode]) or (b.storyTitle and by_title[b.storyTitle])
        if list then list[#list + 1] = b end
    end
    return marks
end

-- Seiten der Lesezeichen rechts in der Zeile, jede einzeln antippbar. Gibt die Breite zurück.
function DetailView:paintMarks(bb, marks, right, y, h, min_x)
    local s = T.s
    local x = right
    for i = #marks, 1, -1 do
        local b = marks[i]
        local label = "S. " .. (b.pageIndex + 1)
        local w = T.text(bb, -10000, 0, label, 13, { bold = true }) + s(18)
        if x - w < min_x then break end
        T.ribbon(bb, x - w, y + math.floor((h - s(18)) / 2), s(12), s(18), true)
        T.text(bb, x, y + math.floor((h - T.textHeight(13, true)) / 2), label, 13, { bold = true, align = "right" })
        self:hit(x - w - s(8), y, w + s(16), h, function() self:openAt(b.pageIndex) end)
        x = x - w - s(16)
    end
    return right - x
end

local COLS = 4

-- Eine Rasterzeile Lesezeichen ab Nummer first: Vorschau, Seite, Geschichte.
function DetailView:paintThumbs(bb, first, x, y, cell_w, cover_h, gap)
    local s = T.s
    local c = self.comic
    for i = first, math.min(#c.bookmarks, first + COLS - 1) do
        local b = c.bookmarks[i]
        T.fitImage(bb, function(iw, ih)
            local key = b.pageIndex .. "/" .. iw .. "x" .. ih
            if self.thumbs[key] == nil then self.thumbs[key] = self.library:thumbImage(c, b.pageIndex, iw, ih) or false end
            return self.thumbs[key] or nil
        end, b.pageAspect or self.library:thumbAspect(c, b.pageIndex), x, y, cell_w, cover_h)
        local ty = y + cover_h + s(6)
        T.text(bb, x, ty, "S. " .. (b.pageIndex + 1), 13, { bold = true, max_width = cell_w })
        if b.storyTitle then T.text(bb, x, ty + T.textHeight(13, true), b.storyTitle, 11, { max_width = cell_w }) end
        self:hit(x, y, cell_w, cover_h + s(6) + T.textHeight(13, true) + T.textHeight(11), function() self:openAt(b.pageIndex) end)
        x = x + cell_w + gap
    end
end

function DetailView:paintStory(bb, st, i, marks, y, row_h)
    local s = T.s
    local W, m = self.dimen.w, s(16)
    local h1, h2 = T.textHeight(14, true), T.textHeight(11)
    bb:paintRect(m, y, W - 2 * m, 1, T.light)
    local ry = y + s(8)
    local nw = T.text(bb, m, ry, (st.number or i) .. ".", 14, { bold = true, color = T.gray })
    local lx = m + math.max(nw, s(40)) + s(6)
    local kw = 0
    if st.kind ~= "" then
        kw = T.text(bb, W - m, ry + s(2), st.kind, 11, { color = T.gray, align = "right" }) + s(12)
    end
    T.text(bb, lx, ry, st.title, 14, { bold = true, max_width = W - m - lx - kw })
    local mw = self:paintMarks(bb, marks, W - m, ry + h1, h2 * 2, W / 2)
    if st.code then T.text(bb, lx, ry + h1, st.code, 11, { color = T.gray, max_width = W - m - lx - mw }) end
    if #st.credits > 0 then
        local parts = {}
        for _, cr in ipairs(st.credits) do parts[#parts + 1] = cr.role .. ": " .. cr.name end
        T.text(bb, lx, ry + h1 + h2, table.concat(parts, "  ·  "), 11, { max_width = W - m - lx - mw })
    end
    -- Ganze Zeile führt zum ersten Lesezeichen (einzelne Seiten rechts haben Vorrang)
    if marks[1] then self:hit(0, y, W, row_h, function() self:openAt(marks[1].pageIndex) end) end
end

function DetailView:paintTo(bb, x0, y0)
    local s = T.s
    local W, H = self.dimen.w, self.dimen.h
    local m = s(16)
    local c = self.comic
    self.hits = {}
    bb:paintRect(0, 0, W, H, T.white)

    local bar = s(52)
    T.text(bb, m, math.floor((bar - T.textHeight(14, true)) / 2), "‹ Zurück", 14, { bold = true })
    self:hit(0, 0, W / 3, bar, function() self:close() end)
    bb:paintRect(0, bar, W, 1, T.line)

    -- Kopf: Cover links, Angaben rechts
    local y = bar + s(18)
    local ch = math.floor(H * 0.3)
    local cw = math.floor(ch * (c.coverAspect or 2 / 3))
    if not self.cover then self.cover = self.library:coverImage(c, cw, ch) or false end
    T.fitImage(bb, function() return self.cover or nil end, c.coverAspect, m, y, cw, ch, "top")
    local tx, tw = m + cw + s(20), W - (m + cw + s(20)) - m
    local ty = y
    ty = ty + select(2, T.text(bb, tx, ty, Library.displayTitle(c), 22, { bold = true, max_width = tw }))
    local sub = Library.displaySubtitle(c)
    if sub then ty = ty + select(2, T.text(bb, tx, ty, sub, 15, { max_width = tw })) end
    ty = ty + s(10)
    local facts = {}
    for _, v in ipairs({ c.publisher, dateLabel(c), c.pageCount > 0 and (c.pageCount .. " Seiten") or nil }) do facts[#facts + 1] = v end
    if #facts > 0 then ty = ty + select(2, T.text(bb, tx, ty, table.concat(facts, " · "), 12, { color = T.gray, max_width = tw })) end
    -- Wo liegt das Heft? Samba-Hefte werden beim Öffnen geladen.
    local src = self.library.sources[c.sourceId]
    if src and src.fetch then
        local size = c.fileSize and string.format(" (%.0f MB)", c.fileSize / 1048576) or ""
        local where = self.library:isLocal(c) and "Vom Server geladen, liegt auf dem Kindle" or ("Auf dem Server, wird beim Öffnen geladen" .. size)
        ty = ty + select(2, T.text(bb, tx, ty, where, 12, { color = T.gray, max_width = tw }))
    end
    local status = c.isRead and "Gelesen" or (c.dateOpened and string.format("Seite %d von %d", c.lastReadPage + 1, c.pageCount) or "Noch nicht gelesen")
    ty = ty + s(6) + select(2, T.text(bb, tx, ty + s(6), status, 12, { color = T.gray }))
    if c.dateOpened and not c.isRead then
        T.progressBar(bb, tx, ty + s(6), math.floor(tw * 0.6), s(4), Library.progress(c))
        ty = ty + s(14)
    end
    ty = ty + s(18)
    -- Knöpfe fließend, bei Bedarf in die nächste Zeile
    local lib = self.library
    local started = c.dateOpened and c.lastReadPage > 0 and not c.isRead
    local function changed() lib.dirty = true lib:save() UIManager:setDirty(self, "ui") end
    local buttons = {
        { started and "Weiterlesen" or "Lesen", true, function() self:openAt(nil) end },
        (started or c.isRead) and { "Von vorn", false, function() self:openAt(0) end } or false,
        { c.isRead and "Ungelesen" or "Gelesen", false, function() lib:setRead(c, not c.isRead) changed() end },
        { c.isFavorite and "Favorit entfernen" or "Favorit", false, function() c.isFavorite = not c.isFavorite changed() end },
        c.dateOpened and { "Aus Zuletzt entfernen", false, function() c.dateOpened = nil changed() end } or false,
        (lib.sources[c.sourceId] and lib.sources[c.sourceId].fetch and lib:isLocal(c))
            and { "Vom Kindle löschen", false, function() lib.sources[c.sourceId]:evict(c.sourceRelativePath) changed() end } or false,
    }
    local bx, bh, gap = tx, s(48), s(12)
    for _, b in ipairs(buttons) do
        if b then
            local w = T.text(bb, -10000, 0, b[1], 14, { bold = true }) + s(36)
            if bx > tx and bx + w > W - m then bx, ty = tx, ty + bh + gap end
            bx = bx + self:button(bb, bx, ty, b[1], b[2], b[3]) + gap
        end
    end
    ty = ty + bh

    -- Inhalt
    y = math.max(y + ch, ty) + s(24)
    local stories = c.stories or {}
    if #stories == 0 and c.summary then
        y = y + select(2, T.text(bb, m, y, c.summary, 12, { max_width = W - 2 * m })) + s(18)
    end
    -- Erst alle Blöcke mit ihrer Höhe sammeln, dann auf Seiten verteilen.
    local blocks = {}
    local head_h = T.textHeight(18, true) + s(8)
    local function add(h, paint) blocks[#blocks + 1] = { h = h, paint = paint } end
    -- Die Überschrift gehört zum ersten Block, sonst stünde sie allein am Seitenende.
    local function titled(title, h, paint)
        add(head_h + h, function(by)
            T.text(bb, m, by, title, 18, { bold = true })
            paint(by + head_h)
        end)
    end
    local gap = s(14)
    local cell_w = math.floor((W - 2 * m - (COLS - 1) * gap) / COLS)
    local cover_h = math.floor(cell_w * 1.45)
    local thumbs_h = cover_h + s(6) + T.textHeight(13, true) + T.textHeight(11) + s(16)
    for i = 1, #c.bookmarks, COLS do
        local function paint(by) self:paintThumbs(bb, i, m, by, cell_w, cover_h, gap) end
        if i == 1 then titled("Lesezeichen", thumbs_h, paint) else add(thumbs_h, paint) end
    end
    local row_h = T.textHeight(14, true) + T.textHeight(11) * 2 + s(14)
    local marks = marksByStory(c)
    for i, st in ipairs(stories) do
        local function paint(by) self:paintStory(bb, st, i, marks[i], by, row_h) end
        if i == 1 then titled("Inhalt", row_h, paint) else add(row_h, paint) end
    end
    if #blocks == 0 then return end
    local count, by = 1, y
    for _, b in ipairs(blocks) do
        if by > y and by + b.h > H - s(50) then count, by = count + 1, y end
        b.page, b.y = count, by
        by = by + b.h
    end
    self.page = math.max(1, math.min(self.page, count))
    for _, b in ipairs(blocks) do if b.page == self.page then b.paint(b.y) end end
    T.pager(bb, W, H - s(48), s(48), self.page, count, function(...) self:hit(...) end, function(d)
        self.page = self.page + d
        UIManager:setDirty(self, "partial")
    end)
end

function DetailView:openAt(page)
    local on_open = self.on_open
    self.on_close = nil
    UIManager:close(self)
    if on_open then on_open(page) end
end

function DetailView:onTap(_, ges)
    for _, h in ipairs(self.hits or {}) do
        if ges.pos.x >= h.x and ges.pos.x < h.x + h.w and ges.pos.y >= h.y and ges.pos.y < h.y + h.h then
            h.fn()
            return true
        end
    end
    return true
end

function DetailView:onSwipe(_, ges)
    if ges.direction == "east" and self.page == 1 then self:close() return true end
    local d = (ges.direction == "west" or ges.direction == "north") and 1 or -1
    self.page = math.max(1, self.page + d)
    UIManager:setDirty(self, "partial")
    return true
end

function DetailView:close()
    UIManager:close(self, "full")
end

function DetailView:onCloseWidget()
    if self.cover then self.cover:free() self.cover = nil end
    for _, img in pairs(self.thumbs) do if img then img:free() end end
    self.thumbs = {}
    if self.on_close then self.on_close() end
end

return DetailView
