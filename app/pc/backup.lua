-- Import eines Backups aus Paper Comic Reader (iOS/macOS): ZIP mit library.json, covers/, thumbs/.
-- Hefte werden über ihren relativen Pfad zugeordnet: vorhandene (lokal oder Samba) bekommen
-- Metadaten, Cover, Fortschritt und Lesezeichen; fehlende werden als Samba-Hefte angelegt,
-- falls Samba eingerichtet ist. Danach steht die Bibliothek ohne einen Download da.
local Archiver = require("ffi/archiver")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")

local Backup = {}

-- Erstes ZIP im Importordner (/mnt/us/papercomic/import).
function Backup.find(config)
    local dir = config.data_dir:gsub("/data$", "") .. "/import"
    if lfs.attributes(dir, "mode") ~= "directory" then return nil end
    for name in lfs.dir(dir) do
        if name:lower():match("%.zip$") and name:sub(1, 1) ~= "." then return dir .. "/" .. name end
    end
end

local tz
local function iso(s)
    if type(s) ~= "string" then return s end
    local y, mo, d, h, mi, se = s:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
    if not y then return nil end
    tz = tz or (os.time() - os.time(os.date("!*t")))
    return os.time{ year = y, month = mo, day = d, hour = h, min = mi, sec = se } + tz
end

local FIELDS = { "title", "pageCount", "coverAspect", "series", "issueNumber", "issueTitle", "summary", "publisher",
    "year", "month", "day", "writers", "pencillers", "inkers", "characters", "languageISO", "webURL", "notes" }

local function write(path, data)
    local f = io.open(path, "wb")
    if not f then return false end
    f:write(data)
    f:close()
    return true
end

function Backup.import(library, zip_path)
    local arc = Archiver.Reader:new()
    if not arc:open(zip_path) then return nil, "ZIP nicht lesbar" end
    local data = arc:extractToMemory("library.json")
    if not data then
        for e in arc:iterate() do if e.path:match("library%.json$") then data = arc:extractToMemory(e.path) break end end
    end
    if not data then arc:close() return nil, "Kein Backup von Paper Comic Reader" end
    local ok, doc = pcall(json.decode, data)
    if not ok or type(doc) ~= "table" or not doc.comics then arc:close() return nil, "library.json unlesbar" end

    local by_rel = {}
    for _, c in ipairs(library.comics) do
        local cur = by_rel[c.sourceRelativePath]
        if not cur or c.sourceId == "local" then by_rel[c.sourceRelativePath] = c end
    end
    local want_cover, want_thumb = {}, {}
    local stats = { matched = 0, added = 0, skipped = 0, bookmarks = 0 }

    for _, b in ipairs(doc.comics) do
        local rel = b.sourceRelativePath
        local c = rel and by_rel[rel]
        if not c and rel then -- liegt nur auf dem Server: als Samba-Heft anlegen
            c = library:newComic("smb", rel)
            by_rel[rel] = c
            stats.added = stats.added + 1
        elseif c then
            stats.matched = stats.matched + 1
        end
        if not c then
            stats.skipped = stats.skipped + 1
        else
            for _, f in ipairs(FIELDS) do if b[f] ~= nil and b[f] ~= json.null then c[f] = b[f] end end
            if type(b.stories) == "table" and #b.stories > 0 then c.stories = b.stories end
            if b.metadataScanned then c.metadataScanned = true end
            c.isFavorite = b.isFavorite or c.isFavorite
            -- Fortschritt: der jüngere Stand gewinnt
            local opened = iso(b.dateOpened)
            if opened and (not c.dateOpened or opened > c.dateOpened) then
                c.dateOpened, c.lastReadPage, c.isRead = opened, b.lastReadPage or 0, b.isRead or false
                c.openCount = math.max(c.openCount or 0, b.openCount or 0)
            elseif not c.dateOpened and b.isRead then
                c.isRead = true
            end
            c.dateAdded = iso(b.dateAdded) or c.dateAdded
            if b.coverName and b.coverName ~= json.null then
                want_cover["covers/" .. b.coverName] = c
            end
            for _, bm in ipairs(b.bookmarks or {}) do
                if not library:bookmarkAt(c, bm.pageIndex) then
                    local nb = { id = require("random").uuid(true), pageIndex = bm.pageIndex, dateAdded = iso(bm.dateAdded) or os.time(),
                                 pageAspect = bm.pageAspect, storyTitle = bm.storyTitle, storyIndex = bm.storyIndex, storyCode = bm.storyCode }
                    table.insert(c.bookmarks, nb)
                    stats.bookmarks = stats.bookmarks + 1
                    if bm.thumbName then want_thumb["thumbs/" .. bm.thumbName] = { c = c, page = bm.pageIndex } end
                end
            end
            table.sort(c.bookmarks, function(x, y) return x.pageIndex < y.pageIndex end)
        end
    end

    -- Cover und Lesezeichen-Vorschauen in einem Durchgang durch das Archiv
    for e in arc:iterate() do
        local c = want_cover[e.path]
        local t = want_thumb[e.path]
        if c or t then
            local bytes = arc:extractToMemory(e.path)
            if bytes and c then
                c.coverName = "import-" .. c.id .. ".jpg"
                write(library:coverPath(c), bytes)
            end
            if bytes and t then
                local path = library:thumbPath(t.c, t.page)
                library.config.mkdirs(path:match("^(.*)/[^/]+$"))
                if not library:hasThumb(t.c, t.page) then write(path, bytes) end
            end
        end
    end
    arc:close()
    library.dirty = true
    library:refresh()
    library:save()
    return stats
end

return Backup
