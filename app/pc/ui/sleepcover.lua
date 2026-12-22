-- Ruhebildschirm: Im Standby zeigt der Kindle das Cover des zuletzt geöffneten Hefts,
-- bildschirmfüllend wie object-fit: cover (mittig zugeschnitten, kein Rand).
-- Ersetzt KOReaders ui/screensaver, den Kindle:intoScreenSaver/outofScreenSaver aufrufen;
-- der braucht KOReaders Leser und würde in Paper Comic nichts anzeigen.
local Device = require("device")
local Geom = require("ui/geometry")
local Widget = require("ui/widget/widget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")

local Sleep = { library = nil }

local CoverWidget = Widget:extend{ image = nil, covers_fullscreen = true }
function CoverWidget:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Device.screen:getWidth(), h = Device.screen:getHeight() }
end
function CoverWidget:paintTo(bb) bb:blitFrom(self.image, 0, 0, 0, 0, self.dimen.w, self.dimen.h) end
function CoverWidget:onCloseWidget() if self.image then self.image:free() self.image = nil end end

-- Bild in Bildschirmgröße, aus dem Cache data/sleep/<id>.jpg oder frisch aus Seite 1.
function Sleep:image(c, W, H)
    local lib = self.library
    local dir = lib.config.data_dir .. "/sleep"
    local look = lib.config:look()
    local path = string.format("%s/%s-%dx%d-%s-%s.jpg", dir, c.id, W, H, look.saturation, look.gamma)
    local RenderImage = require("ui/renderimage")
    if lfs.attributes(path, "mode") == "file" then return RenderImage:renderImageFile(path, false) end
    if lib:isLocal(c) then
        local pages = require("pc/pages").open(lib:localPath(c))
        if pages then
            local bb = pages:render(1, W, H, look, true)
            pages:close()
            if bb then
                lib.config.mkdirs(dir)
                for f in lfs.dir(dir) do if f:match("%.jpg$") then os.remove(dir .. "/" .. f) end end -- nur eins behalten
                bb:writeJPG(path, 90)
                return bb
            end
        end
    end
    -- Heft liegt nur auf dem Server: das kleine Cover hochskaliert und zugeschnitten
    local cover = lib:coverPath(c)
    if not cover or lfs.attributes(cover, "mode") ~= "file" then return nil end
    local a = c.coverAspect or 2 / 3
    local sw, sh = W, math.ceil(W / a)
    if sh < H then sw, sh = math.ceil(H * a), H end
    local img = RenderImage:renderImageFile(cover, false, sw, sh)
    if not img then return nil end
    local bb = require("ffi/blitbuffer").new(W, H, img:getType())
    bb:blitFrom(img, 0, 0, math.floor((sw - W) / 2), math.floor((sh - H) / 2), W, H)
    img:free()
    return bb
end

function Sleep:setup() end

function Sleep:show()
    Device.screen_saver_mode = true
    if not self.library or not self.library.config:get("sleep_cover") or self.library.config:get("sleep_cover") == 0 then return end
    local c = self.library:recents()[1]
    if not c then return end
    local W, H = Device.screen:getWidth(), Device.screen:getHeight()
    local ok, img = pcall(self.image, self, c, W, H)
    if not ok or not img then return end
    self.widget = CoverWidget:new{ image = img }
    UIManager:show(self.widget, "full")
    UIManager:forceRePaint()
end

-- Gibt true zurück, wenn ein Bild geschlossen wurde (dann zeichnet Kindle alles neu).
function Sleep:close()
    Device.screen_saver_mode = false
    if not self.widget then return false end
    UIManager:close(self.widget)
    self.widget = nil
    return true
end

return Sleep
