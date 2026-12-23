-- Einstellungen: Sättigung und Kontrast der Seiten (MuPDF beim Rendern, kein Filter danach),
-- wie oft der Leser voll auffrischt und der Samba-Server. Aus dem Leser geöffnet, zeigt er die Wirkung danach sofort.
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local T = require("pc/ui/theme")

-- Feste Stufen statt Plus und Minus: ein Tipp, und auf E-Ink ist sofort klar, was gilt.
-- Sättigung und Kontrast gehen nur nach oben, weniger als das Original braucht E-Ink nie.
local ROWS = {
    { key = "saturation", label = "Sättigung", hint = "Farben kräftiger für das Farbdisplay",
      options = { { 1.0, "Original" }, { 1.3, "Kräftig" }, { 1.6, "Stark" }, { 2.0, "Maximal" } } },
    { key = "contrast", label = "Kontrast", hint = "Linien und Flächen dunkler",
      options = { { 1.0, "Original" }, { 1.2, "Mehr" }, { 1.4, "Stark" }, { 1.7, "Maximal" } } },
    { key = "crop", label = "Weißränder", hint = "Leere Ränder abschneiden, randlose Seiten bleiben ganz",
      options = { { -1, "Aus" }, { 0.005, "Knapp" }, { 0.015, "Etwas Rand" }, { 0.03, "Mehr Rand" } } },
    { key = "fill_margin", label = "Seitenränder", hint = "Schmale Ränder füllen, Seite wird minimal beschnitten",
      options = { { 0, "Ganze Seite" }, { 0.06, "Schmale füllen" }, { 0.1, "Mehr füllen" } } },
    { key = "full_refresh_every", label = "Voller Refresh", hint = "Bildschirm blinkt einmal und ist dann wieder sauber",
      options = { { 1, "Jede Seite" }, { 6, "Alle 6" }, { 12, "Alle 12" }, { 0, "Nie" } } },
    { key = "sleep_cover", label = "Im Standby", hint = "Was der Bildschirm im Ruhezustand zeigt",
      options = { { 1, "Cover des Hefts" }, { 0, "Letzte Ansicht" } } },
}

local SettingsView = InputContainer:extend{
    library = nil, on_close = nil,
    covers_fullscreen = true,
}

function SettingsView:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.dithered = true
end

function SettingsView:hit(x, y, w, h, fn) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn } end

-- Segmentierte Auswahl über die ganze Breite, die gewählte Stufe schwarz gefüllt.
function SettingsView:segments(bb, x, y, w, h, row, value)
    local s = T.s
    local n = #row.options
    local sw = math.floor(w / n)
    local best, dist = 1, math.huge
    for i, o in ipairs(row.options) do
        if math.abs(o[1] - value) < dist then best, dist = i, math.abs(o[1] - value) end
    end
    bb:paintBorder(x, y, sw * n, h, s(2), T.black, s(8))
    for i, o in ipairs(row.options) do
        local sx = x + (i - 1) * sw
        local active = i == best
        if active then bb:paintRoundedRect(sx + s(3), y + s(3), sw - s(6), h - s(6), T.black, s(6))
        elseif i > 1 and i - 1 ~= best then bb:paintRect(sx, y + s(10), 1, h - s(20), T.line) end
        T.text(bb, sx + sw / 2, y + math.floor((h - T.textHeight(13, true)) / 2), o[2], 13,
            { bold = active, color = active and T.white or T.black, align = "center" })
        self:hit(sx, y, sw, h, function()
            self.library.config:set(row.key, o[1])
            self:changed()
        end)
    end
end

function SettingsView:paintTo(bb, x0, y0)
    local s = T.s
    local W, H = self.dimen.w, self.dimen.h
    local m = s(16)
    local cfg = self.library.config
    self.hits = {}
    bb:paintRect(0, 0, W, H, T.white)

    local bar = s(52)
    local ty = math.floor((bar - T.textHeight(14, true)) / 2)
    T.text(bb, m, ty, "‹ Zurück", 14, { bold = true })
    T.text(bb, W / 2, ty, "Einstellungen", 14, { bold = true, align = "center" })
    self:hit(0, 0, W / 3, bar, function() self:close() end)
    T.text(bb, W - m, ty, "Standard", 13, { align = "right", color = T.gray })
    self:hit(W * 2 / 3, 0, W / 3, bar, function()
        for _, r in ipairs(ROWS) do cfg:set(r.key, cfg.defaults[r.key]) end
        self:changed()
    end)
    bb:paintRect(0, bar, W, 1, T.line)

    local y = bar + s(14)
    local seg_h = s(44)
    for _, r in ipairs(ROWS) do
        T.text(bb, m, y, r.label, 15, { bold = true })
        T.text(bb, W - m, y + s(3), r.hint, 11, { color = T.gray, align = "right", max_width = W * 0.6 })
        y = y + T.textHeight(15, true) + s(8)
        self:segments(bb, m, y, W - 2 * m, seg_h, r, cfg:get(r.key))
        y = y + seg_h + s(14)
    end
    bb:paintRect(m, y - s(6), W - 2 * m, 1, T.light)

    -- Samba: zwei Zeilen zum Antippen
    y = y + s(10)
    T.text(bb, m, y, "Samba-Server", 15, { bold = true })
    y = y + T.textHeight(15, true) + s(10)
    local url = G_reader_settings:readSetting("pc_smb_url")
    local has_pw = require("libs/libkoreader-lfs").attributes(cfg.smb_auth, "mode") == "file"
    for _, r in ipairs{
        { "Ordner", url or "nicht eingerichtet", function() self:editUrl() end },
        { "Passwort", has_pw and "gespeichert" or "fehlt", function() self:editPassword() end },
    } do
        local rh = s(44)
        T.text(bb, m, y + math.floor((rh - T.textHeight(13)) / 2), r[1], 13)
        T.text(bb, W - m, y + math.floor((rh - T.textHeight(13)) / 2), r[2] .. "  ›", 13,
            { color = T.gray, align = "right", max_width = W * 0.7 })
        self:hit(0, y, W, rh, r[3])
        y = y + rh
    end
    y = y + s(10)
    bb:paintRect(m, y - s(6), W - 2 * m, 1, T.light)
end

local DEFAULT_URL = "smb://benutzer@server/freigabe/comics"

local function input(title, value, password, on_save)
    local InputDialog = require("ui/widget/inputdialog")
    local d
    d = InputDialog:new{
        title = title, input = value or "", text_type = password and "password" or nil,
        buttons = {{
            { text = "Abbrechen", id = "close", callback = function() UIManager:close(d) end },
            { text = "Speichern", is_enter_default = true, callback = function()
                local text = d:getInputText()
                UIManager:close(d)
                on_save(text)
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

-- Quellen neu aufbauen; gelistet wird erst bei "Bibliothek neu einlesen".
function SettingsView:sourcesChanged()
    self.library:setupSources()
    self.library:refresh()
    self.library.dirty = true
    self.library:save()
    UIManager:setDirty(self, "ui")
end

function SettingsView:editUrl()
    input("Samba-Ordner (smb://benutzer@server/freigabe/ordner)",
        G_reader_settings:readSetting("pc_smb_url") or DEFAULT_URL, false, function(text)
        text = text:gsub("^%s+", ""):gsub("%s+$", "")
        G_reader_settings:saveSetting("pc_smb_url", text ~= "" and text or nil)
        G_reader_settings:flush()
        self:sourcesChanged()
    end)
end

function SettingsView:editPassword()
    local path = self.library.config.smb_auth
    input("Samba-Passwort", "", true, function(text)
        if text == "" then os.remove(path) else
            local f = io.open(path, "w")
            if f then f:write(text, "\n") f:close() os.execute("chmod 600 '" .. path .. "'") end
        end
        self:sourcesChanged()
    end)
end

function SettingsView:changed()
    UIManager:setDirty(self, "partial")
end

function SettingsView:onTap(_, ges)
    for _, h in ipairs(self.hits or {}) do
        if ges.pos.x >= h.x and ges.pos.x < h.x + h.w and ges.pos.y >= h.y and ges.pos.y < h.y + h.h then
            h.fn()
            return true
        end
    end
    return true
end

function SettingsView:close()
    UIManager:close(self, "full")
end

function SettingsView:onCloseWidget()
    if self.on_close then self.on_close() end
end

return SettingsView
