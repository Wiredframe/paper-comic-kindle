-- ComicInfo.xml (ComicRack-Schema) in die Felder von Paper Comic Reader übersetzen.
local Archiver = require("ffi/archiver")
local util = require("util")

local ComicInfo = {}

local entities = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'" }
local function unescape(s)
    s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    return (s:gsub("&(#?x?)(%w+);", function(kind, v)
        if kind == "#" then return util.unicodeCodepointToUtf8(tonumber(v)) end
        if kind == "#x" then return util.unicodeCodepointToUtf8(tonumber(v, 16)) end
        return entities[v] or ("&" .. v .. ";")
    end))
end

local function tag(xml, name)
    local v = xml:match("<" .. name .. ">(.-)</" .. name .. ">")
    if not v then return nil end
    v = unescape(v):gsub("^%s+", ""):gsub("%s+$", "")
    return v ~= "" and v or nil
end

function ComicInfo.parse(xml)
    local n = function(name) local v = tonumber(tag(xml, name) or "") return v and v > 0 and v or nil end
    local info = {
        series = tag(xml, "Series"),
        issueNumber = tag(xml, "Number"),
        issueTitle = tag(xml, "Title"),
        summary = tag(xml, "Summary"),
        publisher = tag(xml, "Publisher"),
        year = n("Year"), month = n("Month"), day = n("Day"),
        writers = tag(xml, "Writer"),
        pencillers = tag(xml, "Penciller"),
        inkers = tag(xml, "Inker"),
        characters = tag(xml, "Characters"),
        languageISO = tag(xml, "LanguageISO"),
        webURL = tag(xml, "Web"),
        notes = tag(xml, "Notes"),
        stories = {},
    }
    if info.issueNumber == "-1" then info.issueNumber = nil end
    if info.summary then info.stories = ComicInfo.stories(info.summary) end
    return info
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- Zeile "Rolle: Name · Rolle: Name" in Credits, sonst nil (wie ComicInfoParser.credits in iOS).
local function credits(line, indented)
    local segs = {}
    for seg in (line:gsub("·", "\0"):gsub("•", "\0") .. "\0"):gmatch("([^%z]*)%z") do
        seg = trim(seg)
        if seg ~= "" then segs[#segs + 1] = seg end
    end
    if #segs == 0 or not (indented or #segs > 1) then return nil end
    local out = {}
    for _, seg in ipairs(segs) do
        local role, name = seg:match("^([^:]+):(.+)$")
        if not role then return nil end
        role, name = trim(role), trim(name)
        if role == "" or name == "" or #role > 40 then return nil end
        out[#out + 1] = { role = role, name = name }
    end
    return out
end

-- Inhaltsverzeichnis aus <Summary>, Format der Tagger:
--   2. [Storia] «Paperino e l'amaca»  {I TL 1900-A}
--       Disegni: X  ·  Chine: Y
function ComicInfo.stories(summary)
    local stories = {}
    for raw in (summary .. "\n"):gmatch("([^\n]*)\n") do
        local line = trim(raw)
        local num, rest = line:match("^(%d+)%.%s*(.*)$")
        local kind, title, code
        if num then
            local k, r = rest:match("^%[([^%]]*)%]%s*(.*)$")
            if k then kind, rest = trim(k), r end
            local t, after = rest:match("^«(.-)»%s*(.*)$")
            if not t then t, after = rest:match('^"(.-)"%s*(.*)$') end
            if t then title, code = trim(t), after:match("^{([^}]*)}") end
        end
        if title then
            stories[#stories + 1] = { number = tonumber(num), kind = kind or "", title = title, code = code and trim(code), credits = {} }
        elseif #stories > 0 and line ~= "" then
            local c = credits(line, raw:match("^%s") ~= nil)
            if c then for _, x in ipairs(c) do table.insert(stories[#stories].credits, x) end end
        end
    end
    return stories
end

-- Liest ComicInfo.xml aus dem Archiv, egal in welcher Groß-/Kleinschreibung.
function ComicInfo.read(path)
    local arc = Archiver.Reader:new()
    if not arc:open(path) then return nil end
    local key
    for entry in arc:iterate() do
        if entry.mode == "file" and entry.path:lower():match("^[^/]*comicinfo%.xml$") then key = entry.path break end
    end
    local xml = key and arc:extractToMemory(key)
    arc:close()
    return xml and ComicInfo.parse(xml) or nil
end

return ComicInfo
