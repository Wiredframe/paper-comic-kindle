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

-- Rendert Seite n (1-basiert) so groß wie möglich in max_w x max_h, Seitenverhältnis bleibt.
-- look: optional { saturation = 1.0, gamma = -1 } (Sättigung, Kontrast über MuPDF-Gamma).
-- fill: wie object-fit: cover, füllt genau max_w x max_h und schneidet mittig zu.
--       Eine Zahl (z. B. 0.06) füllt nur, wenn dabei höchstens dieser Anteil wegfällt.
function Pages:render(n, max_w, max_h, look, fill)
    local ok, page = pcall(self.doc.openPage, self.doc, n)
    if not ok or not page then return nil end
    local dc = DrawContext.new(0, 1.0, 0, 0, look and look.gamma or -1, false, look and look.saturation or 1.0)
    local pw, ph = page:getSize(dc)
    local zfit, zcover = math.min(max_w / pw, max_h / ph), math.max(max_w / pw, max_h / ph)
    if type(fill) == "number" then fill = fill > 0 and (1 - zfit / zcover) <= fill end
    local zoom = fill and zcover or zfit
    dc:setZoom(zoom)
    local w, h = math.floor(pw * zoom), math.floor(ph * zoom)
    local ox, oy = 0, 0
    if fill then
        ox, oy = math.floor((w - max_w) / 2), math.floor((h - max_h) / 2)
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
