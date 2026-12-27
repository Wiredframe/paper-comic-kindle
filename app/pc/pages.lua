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

-- Abgesetzte Kleinteile oben und unten (Seitenzahl, Logo in der Kopfzeile): ein flacher Streifen,
-- der nur einen kleinen Teil der Breite einnimmt, durch eine weiße Lücke vom Bild getrennt ist
-- und vor einer breiten Panelreihe steht. Was am Bild hängt (Sprechblasen, die aus dem Panel
-- ragen), hat keine Lücke und bleibt; ein Logo in einer Anzeige steht vor keiner Panelreihe.
local DECO_BAND, DECO_GAP, DECO_SPAN, DECO_REACH, DECO_NEXT = 0.04, 0.006, 0.3, 0.12, 0.7

local function margins(page, pw, ph)
    local z = 300 / math.max(pw, ph)
    local W, H = math.floor(pw * z), math.floor(ph * z)
    local dc = DrawContext.new(0, z, 0, 0, -1, false, 1.0)
    local ok, bb = pcall(page.draw_new, page, dc, W, H, 0, 0)
    if not ok or not bb then return nil end
    -- Ein Durchgang: Anzahl und Ausdehnung der Farbpixel je Zeile und Spalte
    local rows, cols = { n = {}, lo = {}, hi = {} }, { n = {}, lo = {}, hi = {} }
    for y = 0, H - 1 do rows.n[y], rows.lo[y], rows.hi[y] = 0, W, -1 end
    for x = 0, W - 1 do cols.n[x], cols.lo[x], cols.hi[x] = 0, H, -1 end
    for y = 0, H - 1 do
        for x = 0, W - 1 do
            if not isPaper(bb:getPixel(x, y)) then
                rows.n[y] = rows.n[y] + 1
                if x < rows.lo[y] then rows.lo[y] = x end
                rows.hi[y] = x
                cols.n[x] = cols.n[x] + 1
                if y < cols.lo[x] then cols.lo[x] = y end
                cols.hi[x] = y
            end
        end
    end
    bb:free()
    -- Von außen nach innen bis zum ersten Inhalt; die äußersten Pixel (Scanränder) zählen nicht.
    -- Liefert Weißrand, Scanstreifen randloser Seiten und das Ende eines übersprungenen Kleinteils.
    local function scan(size, other, t, from, step, decos)
        local min_ink = math.max(2, other * 0.01)
        local function ink(i) return t.n[i] > min_ink end
        local function frac(i) return ((step > 0) and i or (size - 1 - i)) / size end
        local function inside(i) return i >= 0 and i < size end
        -- Kleinteil ab Zeile i? Streifen bis zur nächsten Lücke, dann die Lücke bis zum Bild.
        -- Liefert den Beginn des Bildes und das Ende des Kleinteils oder nil.
        local function deco(i)
            if not decos then return nil end
            -- Lücken unter der Mindestlücke gehören zum Kleinteil (z. B. der dünne Rand eines Kreises)
            local j, lo, hi = i, other, -1
            local k
            while true do
                while inside(j) and ink(j) do
                    lo, hi = math.min(lo, t.lo[j]), math.max(hi, t.hi[j])
                    j = j + step
                end
                k = j
                while inside(k) and not ink(k) do k = k + step end
                if not inside(k) or math.abs(k - j) >= size * DECO_GAP or math.abs(k - i) > size * DECO_BAND then break end
                j = k
            end
            if not inside(k) or math.abs(j - i) > size * DECO_BAND or math.abs(k - j) < size * DECO_GAP
                or (hi - lo + 1) > other * DECO_SPAN or frac(k) > DECO_REACH then return nil end
            -- Breite des Bildes direkt hinter der Lücke (die nächsten 3 % der Seite)
            local nlo, nhi, q = other, -1, k
            while inside(q) and math.abs(q - k) < size * 0.03 do
                if ink(q) then nlo, nhi = math.min(nlo, t.lo[q]), math.max(nhi, t.hi[q]) end
                q = q + step
            end
            if (nhi - nlo + 1) < other * DECO_NEXT then return nil end
            return k, j
        end
        local start = from + step * math.ceil(size * SKIP)
        local i = start
        while inside(i) and not ink(i) do i = i + step end
        if math.abs(i - start) <= 1 then
            -- Inhalt gleich am Rand: eine Kopfzeile dicht an der Kante oder ein randloses Bild
            local i0 = from
            while i0 ~= i and not ink(i0) do i0 = i0 + step end
            local k, j = deco(i0)
            if k then return frac(k), 0, frac(j) + 1 / size end
            -- Bild reicht bis an den Rand: nur einen weißen Scanstreifen davor exakt abschneiden
            return 0, frac(i0), 0
        end
        local k, j = deco(i)
        if k then return frac(k), 0, frac(j) + 1 / size end
        return frac(i), 0, 0
    end
    -- je Seite: Weißrand (bekommt den eingestellten Abstand), Scanstreifen, Ende eines Kleinteils
    local m, edge, deco = {}, {}, {}
    m.l, edge.l, deco.l = scan(W, H, cols, 0, 1)
    m.r, edge.r, deco.r = scan(W, H, cols, W - 1, -1)
    m.t, edge.t, deco.t = scan(H, W, rows, 0, 1, true)
    m.b, edge.b, deco.b = scan(H, W, rows, H - 1, -1, true)
    m.edge, m.deco = edge, deco
    if m.l + m.r > 0.5 or m.t + m.b > 0.5 then return nil end -- leere oder seltsame Seite
    return m
end

-- Rendert Seite n (1-basiert) so groß wie möglich in max_w x max_h, Seitenverhältnis bleibt.
-- look: optional { saturation = 1.0, gamma = -1 } (Sättigung, Kontrast über MuPDF-Gamma).
-- fill: wie object-fit: cover, füllt genau max_w x max_h und schneidet mittig zu.
--       Eine Zahl (z. B. 0.06) füllt nur, wenn dabei höchstens dieser Anteil wegfällt.
-- crop: Weißränder abschneiden und den Rest mittig zeigen; die Zahl ist der Rand,
--       der stehen bleibt (Anteil der Seite). nil oder negativ: aus.
-- detail: optional { factor, x, y }: vergrößert das fertige Seitenbild um factor und liefert den
--       Ausschnitt um den Punkt x, y (Anteile des Seitenbilds), an den Bildrändern begrenzt.
--       Zweiter und dritter Rückgabewert sind die begrenzte Mitte.
function Pages:render(n, max_w, max_h, look, fill, crop, detail)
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
                -- Abstand nie so groß, dass ein abgeschnittenes Kleinteil wieder hereinragt
                local f = math.max(m[k] - crop, m.deco[k])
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
    local cx, cy
    if detail then
        local f = detail.factor
        local vw, vh = math.floor(w * f), math.floor(h * f)
        w, h = math.min(vw, max_w), math.min(vh, max_h)
        local px = math.max(0, math.min(vw - w, math.floor(detail.x * vw - w / 2)))
        local py = math.max(0, math.min(vh - h, math.floor(detail.y * vh - h / 2)))
        ox, oy = math.floor(ox * f) + px, math.floor(oy * f) + py
        cx, cy = (px + w / 2) / vw, (py + h / 2) / vh
        dc:setZoom(zoom * f)
    end
    local bb = page:draw_new(dc, w, h, ox, oy)
    page:close()
    return bb, cx, cy
end

function Pages:close()
    if self.doc then self.doc:close() self.doc = nil end
end

return Pages
