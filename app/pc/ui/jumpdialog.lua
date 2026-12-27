-- Fragt nach einer Seitenzahl von 1 bis count und ruft go(n) mit einer gültigen Seite auf.
-- Gemeinsam für die Listen der Bibliothek und den Leser.
local InputDialog = require("ui/widget/inputdialog")
local UIManager = require("ui/uimanager")

return function(count, go)
    local d
    d = InputDialog:new{
        title = "Zu Seite springen (1 bis " .. count .. ")", input_type = "number",
        buttons = {{
            { text = "Abbrechen", id = "close", callback = function() UIManager:close(d) end },
            { text = "Springen", is_enter_default = true, callback = function()
                local n = tonumber(d:getInputText())
                UIManager:close(d)
                if n then go(math.max(1, math.min(count, math.floor(n)))) end
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end
