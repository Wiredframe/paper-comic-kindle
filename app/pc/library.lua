-- Die Bibliothek: ein Eintrag je Heft, Felder wie im Backup von Paper Comic Reader
-- (LibraryBackup.Comic), damit Import und Export (Stufe 4) nur noch abbilden müssen.
local lfs = require("libs/libkoreader-lfs")
local Store = require("pc/store")
local Sources = require("pc/sources")
local ComicInfo = require("pc/comicinfo")
local Pages = require("pc/pages")
local RenderImage = require("ui/renderimage")
local UIManager = require("ui/uimanager")

local Library = {}
Library.__index = Library

local COVER_W, COVER_H = 360, 540

function Library:new(o)
    o = setmetatable(o or {}, self)
    o.path = o.config.data_dir .. "/library.json"
    o.sources = {}
    o:setupSources()
    local saved = Store.read(o.path) or {}
    o.comics = saved.comics or {}
    for _, c in ipairs(o.comics) do
        c.bookmarks = c.bookmarks or {}
        if c.summary and (not c.stories or #c.stories == 0) then c.stories = ComicInfo.stories(c.summary) end
    end
    o:refresh()
    return o
end

function Library:setupSources()
    self.sources = {}
    for _, def in ipairs(self.config:allSources()) do self.sources[def.id] = Sources.create(def, self.config) end
end

function Library:save()
    if not self.dirty then return end
    Store.write(self.path, { version = 1, comics = self.comics })
    self.dirty = false
end

local function key(source_id, rel) return source_id .. ":" .. rel end

-- Gleicht die Einträge mit den Quellen ab. Neue Hefte bekommen einen Eintrag ohne
-- Metadaten (metadataScanned = false), verschwundene werden als fehlend markiert,
-- behalten aber Fortschritt und Lesezeichen. Ohne ids nur lokale Quellen (schnell);
-- Samba wird nur auf Wunsch gelistet (refreshRemote), sonst gilt der letzte Stand.
function Library:refresh(ids)
    local by_key = {}
    for _, c in ipairs(self.comics) do by_key[key(c.sourceId, c.sourceRelativePath)] = c end
    local listed, err = {}, nil
    for id, src in pairs(self.sources) do
        if (ids and ids[id]) or (not ids and not src.fetch) then
            local entries, e = src:list()
            if not entries then err = e else
                listed[id] = true
                local seen = {}
                for _, e2 in ipairs(entries) do
                    local k = key(id, e2.rel)
                    seen[k] = true
                    local c = by_key[k]
                    if not c then
                        c = self:newComic(id, e2.rel)
                        by_key[k] = c
                    elseif c.fileSize and c.fileSize ~= e2.size and src:isLocal(e2.rel) then
                        c.metadataScanned = false -- Datei ersetzt: neu einlesen
                    end
                    c.fileSize, c.missing = e2.size, nil
                end
                for _, c in ipairs(self.comics) do
                    if c.sourceId == id and not seen[key(id, c.sourceRelativePath)] then c.missing = true end
                end
            end
        end
    end
    -- Einträge ohne Quelle (Samba nicht eingerichtet) ausblenden, Stand bleibt erhalten
    for _, c in ipairs(self.comics) do c.unavailable = (self.sources[c.sourceId] == nil) or nil end
    self:sort()
    return err
end

function Library:refreshRemote()
    local ids = {}
    for id, src in pairs(self.sources) do if src.fetch then ids[id] = true end end
    return self:refresh(ids)
end

function Library:newComic(source_id, rel)
    local name = rel:match("([^/]+)$")
    local c = {
        id = require("random").uuid(true),
        sourceId = source_id, sourceRelativePath = rel, fileName = name,
        title = (name:gsub("%.[Cc][Bb][Zz]$", "")),
        pageCount = 0, dateAdded = os.time(), lastReadPage = 0, openCount = 0,
        isRead = false, isFavorite = false, metadataScanned = false,
        stories = {}, bookmarks = {},
    }
    self.comics[#self.comics + 1] = c
    self.dirty = true
    return c
end

function Library:isLocal(c)
    local src = self.sources[c.sourceId]
    return src and src:isLocal(c.sourceRelativePath)
end

-- Liegt nur auf dem Server und muss vor dem Lesen geladen werden.
function Library:isRemote(c)
    local src = self.sources[c.sourceId]
    return src ~= nil and src.fetch ~= nil and not src:isLocal(c.sourceRelativePath)
end

-- Stellt sicher, dass das Heft lesbar auf dem Gerät liegt (Samba: laden in den Cache).
-- on_done(ok, fehler). Gibt eine Abbruchfunktion zurück oder nil, wenn schon lokal.
function Library:ensureLocal(c, on_progress, on_done)
    local src = self.sources[c.sourceId]
    if not src then on_done(false, "Quelle nicht eingerichtet") return end
    if src:isLocal(c.sourceRelativePath) then on_done(true) return end
    self:trimCache(c)
    return src:fetch(c.sourceRelativePath, on_progress, function(ok, err)
        if ok and not c.metadataScanned then pcall(self.scan, self, c) self:save() end
        if ok then c.cachedAt = os.time() self.dirty = true end
        on_done(ok, err)
    end)
end

-- Geladene Samba-Hefte bleiben auf dem Gerät. Erst wenn der Speicher knapp wird
-- (unter 1 GB frei), fliegen die am längsten nicht gelesenen raus.
local MIN_FREE = 1024 * 1024 * 1024
local function freeBytes(dir)
    local p = io.popen("df -k '" .. dir .. "' 2>/dev/null")
    if not p then return nil end
    local out = p:read("*a")
    p:close()
    local avail = out:match("\n%S+%s+%d+%s+%d+%s+(%d+)")
    return avail and tonumber(avail) * 1024
end

function Library:trimCache(keep)
    local free = freeBytes(self.config.cache_dir)
    if not free or free >= MIN_FREE then return end
    local cached = {}
    for _, c in ipairs(self.comics) do
        local src = self.sources[c.sourceId]
        if src and src.fetch and c ~= keep and src:isLocal(c.sourceRelativePath) then
            local size = lfs.attributes(src:localPath(c.sourceRelativePath), "size") or 0
            cached[#cached + 1] = { c = c, size = size, t = c.dateOpened or c.cachedAt or 0 }
        end
    end
    table.sort(cached, function(a, b) return a.t < b.t end)
    local i = 1
    while free < MIN_FREE and cached[i] do
        self.sources[cached[i].c.sourceId]:evict(cached[i].c.sourceRelativePath)
        free = free + cached[i].size
        i = i + 1
    end
end

-- Wie displayTitle in Paper Comic Reader: "Serie Nummer", sonst der Titel.
function Library.displayTitle(c)
    if c.series and c.issueNumber then return c.series .. " " .. c.issueNumber end
    return c.series or c.title
end

function Library.displaySubtitle(c)
    local t = c.issueTitle
    if t and t ~= Library.displayTitle(c) then return t end
end

function Library.progress(c)
    if c.isRead then return 1 end
    if (c.pageCount or 0) < 2 then return 0 end
    return math.min(1, c.lastReadPage / (c.pageCount - 1))
end

local function natural(a, b)
    a, b = (a or ""):lower(), (b or ""):lower()
    local na, nb = tonumber(a:match("^%d+")), tonumber(b:match("^%d+"))
    if na and nb and na ~= nb then return na < nb end
    return a < b
end

function Library:sort()
    table.sort(self.comics, function(x, y)
        local sx, sy = (x.series or x.title):lower(), (y.series or y.title):lower()
        if sx ~= sy then return sx < sy end
        return natural(x.issueNumber or x.title, y.issueNumber or y.title)
    end)
end

function Library.shown(c) return not c.missing and not c.unavailable end

-- Sichtbare Hefte (vorhanden), sortiert.
function Library:visible()
    local out = {}
    for _, c in ipairs(self.comics) do if Library.shown(c) then out[#out + 1] = c end end
    return out
end

-- Nächstes Heft in Bibliotheksreihenfolge (gleiche Reihe bevorzugt), noch nicht gelesen bevorzugt.
function Library:nextComic(c)
    local list = self:visible()
    for i, x in ipairs(list) do
        if x == c then
            local n = list[i + 1]
            if n and (n.series or "") == (c.series or "") then return n end
            return nil
        end
    end
end

-- Zuletzt geöffnetes, noch nicht fertig gelesenes Heft.
function Library:continueReading()
    local best
    for _, c in ipairs(self.comics) do
        if Library.shown(c) and c.dateOpened and not c.isRead and (not best or c.dateOpened > best.dateOpened) then best = c end
    end
    return best
end

function Library:localPath(c)
    return self.sources[c.sourceId]:localPath(c.sourceRelativePath)
end

function Library:coverPath(c)
    return c.coverName and (self.config.covers_dir .. "/" .. c.coverName)
end

-- Seitenzahl, ComicInfo und Cover für ein Heft lesen.
function Library:scan(c)
    local path = self:localPath(c)
    local pages = Pages.open(path)
    if pages then
        c.pageCount = pages.count
        local bb = pages:render(1, COVER_W, COVER_H)
        pages:close()
        if bb then
            c.coverName = c.id .. ".jpg"
            c.coverAspect = bb:getWidth() / bb:getHeight()
            bb:writeJPG(self:coverPath(c), 88)
            bb:free()
        end
    end
    local info = ComicInfo.read(path)
    if info then for k, v in pairs(info) do c[k] = v end end
    c.metadataScanned = true
    self.dirty = true
end

-- Liest unbekannte Hefte nacheinander ein, ohne die Oberfläche zu blockieren.
-- Danach fehlende Vorschauen von Lesezeichen (z. B. nach einem Formatwechsel).
function Library:scanPending(on_change)
    self:scanComics(function()
        if on_change then on_change() end
    end, function()
        for _, c in ipairs(self.comics) do
            for _, b in ipairs(c.bookmarks or {}) do
                self.thumb_tried = self.thumb_tried or {}
                local k = c.id .. ":" .. b.pageIndex
                if Library.shown(c) and self:isLocal(c) and not self.thumb_tried[k] and not self:hasThumb(c, b.pageIndex) then
                    self.thumb_tried[k] = true
                    UIManager:scheduleIn(0.05, function()
                        pcall(self.makeThumb, self, c, b.pageIndex)
                        b.pageAspect = self:thumbAspect(c, b.pageIndex)
                        self.dirty = true
                        if on_change then on_change() end
                        self:scanPending(on_change)
                    end)
                    return
                end
            end
        end
        self:save()
    end)
end

function Library:scanComics(on_change, on_done)
    for _, c in ipairs(self.comics) do
        if Library.shown(c) and not c.metadataScanned and self:isLocal(c) then
            UIManager:scheduleIn(0.05, function()
                local ok, err = pcall(self.scan, self, c)
                if not ok then
                    require("logger").warn("Paper Comic: Einlesen fehlgeschlagen", c.fileName, err)
                    c.metadataScanned, c.scanError = true, tostring(err)
                end
                self:sort()
                self:save()
                if on_change then on_change() end
                self:scanComics(on_change, on_done)
            end)
            return
        end
    end
    if on_done then on_done() end
end

-- Kleines Bild als BlitBuffer (Aufrufer gibt ihn frei), skaliert auf w x h. Mit Sättigung
-- oder Kontrast über MuPDF wie die Seiten selbst: Dekodieren, Skalieren und Farbe in einem Schritt.
function Library:image(p, w, h)
    local look = self.config:look()
    if look.saturation ~= 1.0 or look.gamma ~= -1 then
        local pages = Pages.open(p)
        if pages then
            local bb = pages:render(1, w, h, look, true) -- genau w x h wie RenderImage
            pages:close()
            if bb then return bb end
        end
    end
    return RenderImage:renderImageFile(p, false, w, h)
end

function Library:coverImage(c, w, h)
    local p = self:coverPath(c)
    if not p or lfs.attributes(p, "mode") ~= "file" then return nil end
    return self:image(p, w, h)
end

function Library:markOpened(c)
    c.dateOpened = os.time()
    c.openCount = (c.openCount or 0) + 1
    self.dirty = true
end

-- Seitenvorschau (0-basierte Seite), zwischengespeichert in data/thumbs/<id>/.
-- Seitenübersicht und Lesezeichen teilen sich diese Dateien.
-- Größe der Vorschauen: so groß wie eine Zelle der Seitenübersicht (setzt PageGrid),
-- dann muss beim Anzeigen nichts mehr skaliert werden. JPEG über TurboJPEG, schnell und klein.
Library.thumb_box = { w = 240, h = 360 }

function Library:thumbPath(c, page)
    return string.format("%s/thumbs/%s/%04d.jpg", self.config.data_dir, c.id, page)
end

function Library:hasThumb(c, page)
    return lfs.attributes(self:thumbPath(c, page), "mode") == "file"
end

-- Erzeugt die Vorschau, falls nötig. pages: offenes Pages-Objekt (spart erneutes Öffnen).
function Library:makeThumb(c, page, pages)
    local path = self:thumbPath(c, page)
    if lfs.attributes(path, "mode") == "file" then return path end
    self.config.mkdirs(path:match("^(.*)/[^/]+$"))
    local own = not pages
    pages = pages or Pages.open(self:localPath(c))
    if not pages then return nil end
    local bb = pages:render(page + 1, Library.thumb_box.w, Library.thumb_box.h)
    if own then pages:close() end
    if not bb then return nil end
    bb:writeJPG(path, 85)
    self.aspects = self.aspects or {}
    self.aspects[path] = bb:getWidth() / bb:getHeight()
    bb:free()
    return path
end

-- Seitenverhältnis einer Vorschau, aus dem Speicher oder dem JPEG-Kopf (SOF), ohne Dekodieren.
function Library:thumbAspect(c, page)
    local path = self:thumbPath(c, page)
    self.aspects = self.aspects or {}
    if self.aspects[path] then return self.aspects[path] end
    local f = io.open(path, "rb")
    if not f then return nil end
    local head = f:read(4096)
    f:close()
    local i = 3
    while head and i + 8 <= #head do
        local marker, len = head:byte(i + 1), head:byte(i + 2) * 256 + head:byte(i + 3)
        if marker >= 0xC0 and marker <= 0xC3 then
            local h = head:byte(i + 5) * 256 + head:byte(i + 6)
            local w = head:byte(i + 7) * 256 + head:byte(i + 8)
            if h > 0 then self.aspects[path] = w / h return w / h end
            return nil
        end
        i = i + 2 + len
    end
end

function Library:thumbImage(c, page, w, h)
    local p = self:thumbPath(c, page)
    if lfs.attributes(p, "mode") ~= "file" then return nil end
    return self:image(p, w, h)
end

-- Lesezeichen wie Bookmark in Paper Comic Reader (pageIndex 0-basiert, Geschichte optional).
function Library:bookmarkAt(c, page)
    for i, b in ipairs(c.bookmarks) do if b.pageIndex == page then return b, i end end
end

function Library:addBookmark(c, page, pages)
    if self:bookmarkAt(c, page) then return end
    local thumb = self:makeThumb(c, page, pages)
    local b = { id = require("random").uuid(true), pageIndex = page, dateAdded = os.time(),
                thumbName = thumb and thumb:match("([^/]+/[^/]+)$"), pageAspect = self:thumbAspect(c, page) }
    table.insert(c.bookmarks, b)
    table.sort(c.bookmarks, function(x, y) return x.pageIndex < y.pageIndex end)
    self.dirty = true
    return b
end

function Library:removeBookmark(c, b)
    for i, x in ipairs(c.bookmarks) do
        if x == b then table.remove(c.bookmarks, i) self.dirty = true return end
    end
end

function Library:setBookmarkStory(b, story, index)
    b.storyTitle, b.storyIndex, b.storyCode = story and story.title, story and index, story and story.code
    self.dirty = true
end

-- Alle Lesezeichen, neueste zuerst: { {comic=, bookmark=}, ... }
function Library:allBookmarks()
    local out = {}
    for _, c in ipairs(self.comics) do
        if Library.shown(c) then for _, b in ipairs(c.bookmarks) do out[#out + 1] = { comic = c, bookmark = b } end end
    end
    table.sort(out, function(x, y) return x.bookmark.dateAdded > y.bookmark.dateAdded end)
    return out
end

-- Geöffnete Hefte, zuletzt geöffnete zuerst.
function Library:recents()
    local out = {}
    for _, c in ipairs(self.comics) do if Library.shown(c) and c.dateOpened then out[#out + 1] = c end end
    table.sort(out, function(x, y) return x.dateOpened > y.dateOpened end)
    return out
end

function Library:setRead(c, read)
    c.isRead = read
    if not read and c.lastReadPage >= (c.pageCount or 1) - 1 then c.lastReadPage = 0 end
    self.dirty = true
end

function Library:setPage(c, page)
    c.lastReadPage = page
    if c.pageCount > 0 and page >= c.pageCount - 1 then c.isRead = true end
    self.dirty = true
end

return Library
