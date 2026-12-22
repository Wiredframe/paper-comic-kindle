#!./luajit
-- Paper Comic: Einstieg. Läuft auf der installierten KOReader-Laufzeit,
-- das Arbeitsverzeichnis ist der KOReader-Ordner (wie bei reader.lua).
io.stdout:setvbuf("line")
os.setlocale("C", "numeric")

local app_dir = (arg[0]:match("^(.*)/[^/]*$")) or "."
require("setupkoenv")
math.randomseed(os.time())
package.path = app_dir .. "/?.lua;" .. package.path

local Config = require("pc/config")
Config:init(app_dir)

G_defaults = require("luadefaults"):open()
-- Eigene Einstellungsdatei, KOReaders settings.reader.lua bleibt unberührt.
G_reader_settings = require("luasettings"):open(Config.data_dir .. "/settings.lua")

local bb = require("ffi/blitbuffer")
bb:setUseCBB(true)
bb:enableCBB(true)

local Device = require("device")
local CanvasContext = require("document/canvascontext")
CanvasContext:init(Device)
if Device:hasColorScreen() then
    G_reader_settings:makeTrue("color_rendering")
    CanvasContext:setColorRenderingEnabled(true)
end

local UIManager = require("ui/uimanager")
local Library = require("pc/library")
local LibraryView = require("pc/ui/libraryview")

local library = Library:new{ config = Config }
-- Eigener Ruhebildschirm mit dem Cover des aktuellen Hefts (statt KOReaders Screensaver)
local Sleep = require("pc/ui/sleepcover")
Sleep.library = library
package.loaded["ui/screensaver"] = Sleep
local view = LibraryView:new{ library = library }
UIManager:show(view)
library:scanPending(function() view:freeCovers() UIManager:setDirty(view, "ui") end)

if os.getenv("PC_SCRIPT") then require("pc/devscript").run(os.getenv("PC_SCRIPT")) end

local exit_code = UIManager:run()
library:save()
G_reader_settings:flush()
Device:exit()
os.exit(type(exit_code) == "number" and exit_code or 0, true)
