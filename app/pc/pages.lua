-- Seiten eines CBZ über MuPDF: wahlfreier Zugriff, Dekodieren und Skalieren in einem Schritt.
local Mupdf = require("ffi/mupdf")
local DrawContext = require("ffi/drawcontext")
local CanvasContext = require("document/canvascontext")

local Pages = {}
Pages.__index = Pages

function Pages.open(path)
    local ok, doc = pcall(Mupdf.openDocument, path)
    if not ok or not doc then return nil, doc end
    doc:setColorRendering(CanvasContext.is_color_rendering_enabled)
    return setmetatable({ doc = doc, count = doc:getPages() }, Pages)
end

-- Weißränder einer Seite erkennen: rendert sie klein und sucht von jedem Rand nach innen
-- die erste Zeile bzw. Spalte mit Inhalt. Ergebnis sind Anteile der Seite { l, t, r, b }.
-- Seiten, deren Bild bis an einen Rand reicht, bekommen dort 0, werden also nicht beschnitten.
local SKIP, MIN_CUT = 0.01, 0.005

local function isPaper(c)
    local r, g, b = c:getR(), c:getG(), c:getB()
    local mn, mx = math.min(r, g, b), math.max(r, g, b)
    return mn >= 200 and mx - mn <= 45
end

local function margins(page, pw, ph)
    local z = 300 / math.max(pw, ph)
    local W, H = math.floor(pw * z), math.floor(ph * z)
    local dc = DrawContext.new(0, z, 0, 0, -1, false, 1.0)
    local ok, bb = pcall(page.draw_new, page, dc, W, H, 0, 0)
    if not ok or not bb then return nil end
    local function rowInk(y)
        local n = 0
        for x = 0, W - 1 do if not isPaper(bb:getPixel(x, y)) then n = n + 1 end end
        return n > math.max(2, W * 0.01)
    end
    local function colInk(x)
        local n = 0
        for y = 0, H - 1 do if not isPaper(bb:getPixel(x, y)) then n = n + 1 end end
        return n > math.max(2, H * 0.01)
    end
    -- Von außen nach innen bis zum ersten Inhalt; die äußersten Pixel (Scanränder) zählen nicht.
    local function scan(size, ink, from, step)
        local start = from + step * math.ceil(size * SKIP)
        local i = start
        while i >= 0 and i < size and not ink(i) do i = i + step end
        if math.abs(i - start) <= 1 then
            -- Bild reicht bis an den Rand: nur einen weißen Scanstreifen davor exakt abschneiden
            local j = from
            while j ~= start and not ink(j) do j = j + step end
            return 0, ((step > 0) and j or (size - 1 - j)) / size
        end
        return ((step > 0) and i or (size - 1 - i)) / size, 0
    end
    -- je Seite: Weißrand (bekommt den eingestellten Abstand) und Scanstreifen randloser Seiten
    local m, edge = {}, {}
    m.l, edge.l = scan(W, colInk, 0, 1)
    m.r, edge.r = scan(W, colInk, W - 1, -1)
    m.t, edge.t = scan(H, rowInk, 0, 1)
    m.b, edge.b = scan(H, rowInk, H - 1, -1)
    m.edge = edge
    bb:free()
    if m.l + m.r > 0.5 or m.t + m.b > 0.5 then return nil end -- leere oder seltsame Seite
    return m
end

-- Rendert Seite n (1-basiert) so groß wie möglich in max_w x max_h, Seitenverhältnis bleibt.
-- look: optional { saturation = 1.0, gamma = -1 } (Sättigung, Kontrast über MuPDF-Gamma).
-- fill: wie object-fit: cover, füllt genau max_w x max_h und schneidet mittig zu.
--       Eine Zahl (z. B. 0.06) füllt nur, wenn dabei höchstens dieser Anteil wegfällt.
-- crop: Weißränder abschneiden und den Rest mittig zeigen; die Zahl ist der Rand,
--       der stehen bleibt (Anteil der Seite). nil oder negativ: aus.
function Pages:render(n, max_w, max_h, look, fill, crop)
    local ok, page = pcall(self.doc.openPage, self.doc, n)
    if not ok or not page then return nil end
    local dc = DrawContext.new(0, 1.0, 0, 0, look and look.gamma or -1, false, look and look.saturation or 1.0)
    local pw, ph = page:getSize(dc)
    -- Ausschnitt der Seite in Seiteneinheiten
    local x0, y0, rw, rh = 0, 0, pw, ph
    if crop and crop >= 0 then
        self.margins = self.margins or {}
        if self.margins[n] == nil then self.margins[n] = margins(page, pw, ph) or false end
        local m = self.margins[n]
        if m then
            local function cut(k)
                if m[k] == 0 then return m.edge[k] end
                local f = m[k] - crop
                return f >= MIN_CUT and f or 0
            end
            local l, r, t, b = cut("l"), cut("r"), cut("t"), cut("b")
            x0, y0 = l * pw, t * ph
            rw, rh = pw * (1 - l - r), ph * (1 - t - b)
        end
    end
    local zfit, zcover = math.min(max_w / rw, max_h / rh), math.max(max_w / rw, max_h / rh)
    if type(fill) == "number" then fill = fill > 0 and (1 - zfit / zcover) <= fill end
    local zoom = fill and zcover or zfit
    dc:setZoom(zoom)
    local w, h = math.floor(rw * zoom), math.floor(rh * zoom)
    local ox, oy = math.floor(x0 * zoom), math.floor(y0 * zoom)
    if fill then
        ox, oy = ox + math.floor((w - max_w) / 2), oy + math.floor((h - max_h) / 2)
        w, h = max_w, max_h
    end
    local bb = page:draw_new(dc, w, h, ox, oy)
    page:close()
    return bb
end

function Pages:close()
    if self.doc then self.doc:close() self.doc = nil end
end

return Pages
