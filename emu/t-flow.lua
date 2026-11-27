-- Home with real history, then into a book and back.
local app = require("tinta/app")
local W, H = 1264, 1680
T.wait(4)
T.shot("10-home")
-- tap the continue-reading block
T.step(function() T.tap(700, 300) end)
T.wait(6)
T.shot("11-reader")
-- swipe down from the top edge: quick panel
T.step(function() T.swipe(W / 2, 60, "south") end)
T.shot("12-reader-panel")
T.step(function() app.closePanel() end)
-- Home through the quick panel
T.step(function() T.swipe(W / 2, 60, "south") end)
T.step(function() T.tapText("Home") end)
T.wait(4)
T.shot("13-home-again")
