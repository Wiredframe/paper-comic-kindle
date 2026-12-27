-- Gemeinsame Maße, Schriften und Zeichenhilfen. Ruhig und schwarzweiß, Farbe nur in den Covern.
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Screen = require("device").screen
local TextWidget = require("ui/widget/textwidget")

local T = {}

T.s = function(px) return Screen:scaleBySize(px) end
T.black, T.white = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
T.gray, T.light, T.line = Blitbuffer.COLOR_GRAY_6, Blitbuffer.COLOR_GRAY_D, Blitbuffer.COLOR_GRAY_B

local faces = {}
function T.face(size, bold)
    local k = size .. (bold and "b" or "")
    if not faces[k] then faces[k] = Font:getFace(bold and "NotoSans-Bold.ttf" or "NotoSans-Regular.ttf", size) end
    return faces[k]
end

-- Text zeichnen, oben links bei x, y. Gibt Breite und Höhe zurück.
function T.text(bb, x, y, str, size, opts)
    opts = opts or {}
    local w = TextWidget:new{
        text = str, face = T.face(size, opts.bold), fgcolor = opts.color or T.black,
        max_width = opts.max_width,
    }
    local dim = w:getSize()
    local dx = 0
    if opts.align == "right" then dx = -dim.w elseif opts.align == "center" then dx = -math.floor(dim.w / 2) end
    w:paintTo(bb, x + dx, y)
    w:free()
    return dim.w, dim.h
end

function T.textHeight(size, bold)
    local w = TextWidget:new{ text = "Hg", face = T.face(size, bold) }
    local h = w:getSize().h
    w:free()
    return h
end

function T.progressBar(bb, x, y, w, h, fraction, color)
    bb:paintRect(x, y, w, h, T.light)
    local f = math.floor(w * math.max(0, math.min(1, fraction)))
    if f > 0 then bb:paintRect(x, y, f, h, color or T.black) end
end

-- Bild (oder Platzhalter) in eine Box einpassen, unten bündig und mittig, mit feinem Rahmen.
-- get(w, h) liefert den BlitBuffer in genau dieser Größe oder nil. Gibt die echte Fläche zurück.
function T.fitImage(bb, get, aspect, x, y, w, h, valign)
    aspect = aspect or (2 / 3)
    local iw, ih = w, math.floor(w / aspect)
    if ih > h then ih, iw = h, math.floor(h * aspect) end
    local ix = x + math.floor((w - iw) / 2)
    local iy = valign == "top" and y or (y + h - ih)
    local img = get(iw, ih)
    if img then bb:blitFrom(img, ix, iy, 0, 0, iw, ih) else bb:paintRect(ix, iy, iw, ih, T.light) end
    bb:paintBorder(ix, iy, iw, ih, 1, T.line)
    return ix, iy, iw, ih
end

-- Symbole als kleine SVGs aus app/icons, einmal je Größe gerendert (geglättet, mit Alpha).
local icons = {}
function T.icon(bb, name, x, y, w, h)
    local k = name .. w .. "x" .. h
    if icons[k] == nil then
        local RenderImage = require("ui/renderimage")
        local path = require("pc/config").app_dir .. "/icons/" .. name .. ".svg"
        icons[k] = RenderImage:renderSVGImageFile(path, w, h) or false
    end
    local img = icons[k]
    if img then bb:alphablitFrom(img, x, y, 0, 0, img:getWidth(), img:getHeight()) end
end

-- Lesezeichen-Symbol, gefüllt oder als Umriss.
function T.ribbon(bb, x, y, w, h, filled)
    T.icon(bb, filled and "bookmark" or "bookmark.outline", x, y, w, h)
end

-- Wolke: Das Heft liegt nur auf dem Server. Rechtsbündig bei x, mittig in einer Zeile der Höhe h.
-- Gibt die belegte Breite samt Abstand zurück.
function T.cloud(bb, x, y, h)
    local w, ih = T.s(21), T.s(14)
    T.icon(bb, "cloud", x - w, y + math.floor((h - ih) / 2), w, ih)
    return w + T.s(6)
end

-- Kleines Rastersymbol (2 x 2 Kacheln).
function T.gridIcon(bb, x, y, size)
    local g = math.max(2, math.floor(size / 8))
    local k = math.floor((size - g) / 2)
    for i = 0, 1 do for j = 0, 1 do bb:paintRect(x + i * (k + g), y + j * (k + g), k, k, T.black) end end
end

-- Seitenleiste "‹ 2 / 5 ›" mittig bei y; gibt Trefferzonen über hit(x, y, w, h, fn) an.
-- jump (optional): Tippen auf "Seite / Seiten" in der Mitte, z. B. um eine Seite einzugeben.
function T.pager(bb, W, y, h, page, count, hit, turn, jump)
    if count <= 1 then return end
    local s = T.s
    local ty = y + math.floor((h - T.textHeight(13)) / 2)
    T.text(bb, W / 2, ty, string.format("%d / %d", page, count), 13, { align = "center", color = T.gray })
    if page > 1 then T.text(bb, s(24), ty - s(5), "‹", 22, { bold = true }) end
    if page < count then T.text(bb, W - s(24), ty - s(5), "›", 22, { bold = true, align = "right" }) end
    hit(0, y, W / 3, h, function() turn(-1) end)
    hit(W * 2 / 3, y, W / 3, h, function() turn(1) end)
    if jump then hit(W / 3, y, W / 3, h, jump) end
end

return T
