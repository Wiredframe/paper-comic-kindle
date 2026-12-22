-- Quellen für Hefte. Jede Quelle liefert dieselbe Schnittstelle (Samba zusätzlich fetch/evict):
--   list()            -> { {rel=, size=, mtime=}, ... } alle CBZ, rel = Pfad relativ zur Wurzel
--   localPath(rel)    -> Pfad einer lesbaren Datei auf dem Gerät (oder nil, err)
--   isLocal(rel)      -> ob die Datei schon ohne Laden lesbar ist
-- Eine Samba-Quelle (Stufe 3) listet über ein kleines smb2-Programm und lädt beim
-- Öffnen nach config.cache_dir, genau wie Paper Comic Reader mit seinem Bibliotheksordner.
local lfs = require("libs/libkoreader-lfs")

local LocalSource = {}
LocalSource.__index = LocalSource

function LocalSource.new(def)
    return setmetatable({ id = def.id, root = def.root }, LocalSource)
end

function LocalSource:list()
    local out = {}
    local function walk(dir, rel)
        for name in lfs.dir(dir) do
            if name:sub(1, 1) ~= "." then
                local path = dir .. "/" .. name
                local attr = lfs.attributes(path)
                local r = rel == "" and name or rel .. "/" .. name
                if attr and attr.mode == "directory" then
                    walk(path, r)
                elseif attr and attr.mode == "file" and name:lower():match("%.cbz$") then
                    out[#out + 1] = { rel = r, size = attr.size, mtime = attr.modification }
                end
            end
        end
    end
    if lfs.attributes(self.root, "mode") == "directory" then walk(self.root, "") end
    return out
end

function LocalSource:localPath(rel) return self.root .. "/" .. rel end
function LocalSource:isLocal() return true end

-- Samba: Auflisten und Laden über das kleine statische Programm bin/pcsmb (libsmb2).
-- Hefte landen beim Öffnen im Cache (config.cache_dir) und sind danach lokal lesbar.
local function q(str) return "'" .. tostring(str):gsub("'", "'\\''") .. "'" end

local SmbSource = {}
SmbSource.__index = SmbSource

-- Häufige Fehler von libsmb2 in Klartext, Rest bleibt technisch.
local FRIENDLY = {
    { "LOGON_FAILURE", "Benutzer oder Passwort falsch" },
    { "ACCESS_DENIED", "Kein Zugriff, Passwort fehlt oder ist falsch" },
    { "BAD_NETWORK_NAME", "Freigabe nicht gefunden" },
    { "OBJECT_NAME_NOT_FOUND", "Ordner oder Datei nicht gefunden" },
    { "OBJECT_PATH_NOT_FOUND", "Ordner nicht gefunden" },
    { "Socket connect failed", "Server nicht erreichbar, WLAN prüfen" },
    { "[Tt]imeout", "Zeitüberschreitung, Server antwortet nicht" },
}
local function friendly(err)
    for _, f in ipairs(FRIENDLY) do if err:match(f[1]) then return f[2] end end
    return err
end

function SmbSource.new(def, config)
    return setmetatable({ id = def.id, url = def.url, auth = def.auth, config = config,
                          bin = os.getenv("PC_SMB_BIN") or (config.app_dir .. "/bin/pcsmb"), cache = config.cache_dir .. "/" .. def.id }, SmbSource)
end

function SmbSource:cmd(args)
    return q(self.bin) .. " -a " .. q(self.auth) .. " " .. args
end

-- Blockiert, bis die Liste da ist (Aufrufer zeigt vorher einen Hinweis). Gibt nil, fehler bei Problemen.
function SmbSource:list()
    local p = io.popen(self:cmd("ls " .. q(self.url)) .. " 2>&1")
    if not p then return nil, "pcsmb nicht startbar" end
    local out, err = {}, nil
    for line in p:lines() do
        local size, mtime, rel = line:match("^(%d+)\t(%d+)\t(.+)$")
        if rel then out[#out + 1] = { rel = rel, size = tonumber(size), mtime = tonumber(mtime) }
        elseif line:match("^FEHLER") then err = line:gsub("^FEHLER%s*", "") end
    end
    p:close()
    if err then return nil, friendly(err) end
    return out
end

function SmbSource:localPath(rel) return self.cache .. "/" .. rel end
function SmbSource:isLocal(rel) return lfs.attributes(self:localPath(rel), "mode") == "file" end

-- Lädt im Hintergrund. on_progress(geladen, gesamt), on_done(ok, fehler). Gibt eine Abbruchfunktion zurück.
function SmbSource:fetch(rel, on_progress, on_done)
    local UIManager = require("ui/uimanager")
    local dest = self:localPath(rel)
    self.config.mkdirs(dest:match("^(.*)/[^/]+$"))
    local log = dest .. ".log"
    local base = self.url:gsub("/+$", "")
    local url = base .. "/" .. rel
    os.execute("(" .. self:cmd("get " .. q(url) .. " " .. q(dest)) .. " > " .. q(log) .. " 2>&1 & echo $! > " .. q(log .. ".pid") .. ")")
    local pidf = io.open(log .. ".pid")
    local pid = pidf and pidf:read("*n")
    if pidf then pidf:close() end
    local cancelled = false
    local function poll()
        if cancelled then return end
        local f = io.open(log)
        local text = f and f:read("*a") or ""
        if f then f:close() end
        local done, total = nil, nil
        for a, b in text:gmatch("PROGRESS (%d+) (%d+)") do done, total = tonumber(a), tonumber(b) end
        if done and on_progress then on_progress(done, total) end
        local err = text:match("FEHLER[^\n]*")
        if text:match("\nOK %d+") or text:match("^OK %d+") then
            os.remove(log) os.remove(log .. ".pid")
            on_done(true)
        elseif err then
            os.remove(log) os.remove(log .. ".pid")
            on_done(false, friendly((err:gsub("^FEHLER%s*", ""))))
        elseif pid and os.execute("kill -0 " .. pid .. " 2>/dev/null") ~= 0 then
            os.remove(log) os.remove(log .. ".pid")
            on_done(false, "Download abgebrochen")
        else
            UIManager:scheduleIn(0.5, poll)
        end
    end
    UIManager:scheduleIn(0.5, poll)
    return function()
        cancelled = true
        if pid then os.execute("kill " .. pid .. " 2>/dev/null") end
        os.remove(dest .. ".part") os.remove(log) os.remove(log .. ".pid")
    end
end

-- Aus dem Cache entfernen (das Heft bleibt in der Bibliothek).
function SmbSource:evict(rel) os.remove(self:localPath(rel)) end

local Sources = {}

function Sources.create(def, config)
    if def.kind == "local" then return LocalSource.new(def) end
    if def.kind == "smb" then return SmbSource.new(def, config) end
    error("unbekannte Quelle: " .. tostring(def.kind))
end

return Sources
