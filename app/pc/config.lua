-- Pfade und Einstellungen. Auf dem Kindle liegt der Code in /mnt/us/papercomic/app,
-- die Daten daneben in /mnt/us/papercomic/data (ein Update ersetzt nur app/).
local lfs = require("libs/libkoreader-lfs")

local Config = {}

local function mkdirs(path)
    local acc = path:sub(1, 1) == "/" and "" or "."
    for part in path:gmatch("[^/]+") do
        acc = acc .. "/" .. part
        if lfs.attributes(acc, "mode") == nil then lfs.mkdir(acc) end
    end
end
Config.mkdirs = mkdirs

function Config:init(app_dir)
    self.app_dir = app_dir
    self.data_dir = os.getenv("PC_DATA") or (app_dir:match("^(.*)/[^/]+$") or app_dir) .. "/data"
    self.covers_dir = self.data_dir .. "/covers"
    self.cache_dir = self.data_dir .. "/cache" -- für Hefte von entfernten Quellen (Samba)
    mkdirs(self.covers_dir)
    mkdirs(self.cache_dir)
    -- Quellen: Stufe 1 nur ein lokaler Ordner. Samba kommt als weitere Quelle mit
    -- derselben Schnittstelle dazu (siehe pc/sources.lua).
    self.sources = {
        { id = "local", kind = "local", root = os.getenv("PC_COMICS") or "/mnt/us/comics" },
    }
    mkdirs(self.sources[1].root)
    self.smb_auth = self.data_dir .. "/smb-auth"
end

-- Samba-Quelle, falls eingerichtet (Ordner-URL in den Einstellungen, Passwort in data/smb-auth).
function Config:smbSource()
    local url = G_reader_settings:readSetting("pc_smb_url")
    if not url or url == "" then return nil end
    return { id = "smb", kind = "smb", url = url, auth = self.smb_auth }
end

function Config:allSources()
    local list = { self.sources[1] }
    local smb = self:smbSource()
    if smb then list[#list + 1] = smb end
    return list
end

-- Darstellung im Leser, gespeichert in den Einstellungen der App.
Config.defaults = { saturation = 1.0, contrast = 1.0, full_refresh_every = 6, sleep_cover = 1, fill_margin = 0.06, crop = 0.015 }

function Config:get(key)
    local v = G_reader_settings:readSetting("pc_" .. key)
    if v == nil then return Config.defaults[key] end
    return v
end

function Config:set(key, value)
    G_reader_settings:saveSetting("pc_" .. key, value)
    G_reader_settings:flush()
end

-- Kontrast 1.0 = aus; darüber dunkler über MuPDF-Gamma.
function Config:look()
    local c = self:get("contrast")
    return { saturation = self:get("saturation"), gamma = c > 1.0 and c or -1 }
end

return Config
