-- The power menu behind the icon in the quick panel, and the safety net.
local app = require("tinta/app")
local store = require("tinta/store")
local function log(...) io.stderr:write("LOG " .. table.concat({...}, " ") .. "\n") end
T.wait(4)
T.step(function() log("home at start:", tostring(app.home ~= nil), "marker:", tostring(store.get("home_starting"))) end)
T.step(function() app.togglePanel() end)
T.step(function() T.tap(1186, 54) end)
T.shot("50-power-menu")
T.step(function() T.tap(632, 1500) end)   -- tap outside closes the dialog
-- a failing callback must not take KOReader down
T.step(function()
    local ui = require("tinta/ui")
    local ok = ui.try("a deliberate test failure", function() error("boom") end)
    log("guard caught failure:", tostring(not ok))
end)
T.shot("51-still-alive")
