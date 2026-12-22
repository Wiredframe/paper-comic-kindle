-- JSON lesen und atomar schreiben.
local json = require("json")

local Store = {}

function Store.read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    local ok, obj = pcall(json.decode, data)
    return ok and obj or nil
end

function Store.write(path, obj)
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "wb")
    if not f then return false end
    f:write(json.encode(obj))
    f:close()
    return os.rename(tmp, path)
end

return Store
