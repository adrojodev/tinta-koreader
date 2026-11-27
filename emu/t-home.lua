-- First look: Home (empty state on a fresh install), panel, settings, picker.
local app = require("tinta/app")
T.shot("01-home")
T.step(function() app.togglePanel() end)
T.shot("02-panel")
T.step(function() app.closePanel() end)
T.step(function() app.showSettings() end)
T.shot("03-settings")
