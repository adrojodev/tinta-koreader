-- Sleep screen: choosing what shows, an image, or a folder of images.
local app = require("tinta/app")
local lfs = require("libs/libkoreader-lfs")
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local wall = "/home/pi/tinta-emu/wall"
local before = {}

T.wait(4)
T.step(function()
    lfs.mkdir(wall)
    for _, name in ipairs({ "mountains.png", "paper.jpg", "notes.txt" }) do
        local f = io.open(wall .. "/" .. name, "w") f:write("x") f:close()
    end
    before.type = G_reader_settings:readSetting("screensaver_type")
    before.image = G_reader_settings:readSetting("screensaver_document_cover")
    before.dir = G_reader_settings:readSetting("screensaver_dir")
    app.showSettings()
end)
T.shot("z1-settings")
T.step(function() check("opening the sleep screen picker", T.tapText("Show")) end)
T.shot("z2-sleep-picker")
T.step(function() check("choosing An image I choose", T.tapText("An image I choose")) end)
T.step(function() check("the image chooser opened", #app.screens == 2) T.tapText("tinta-emu") end)
T.step(function() T.tapText("wall") end)
T.wait(1)
T.shot("z3-choose-image")
T.step(function()
    local labels = {}
    local function walk(w, d)
        if type(w) ~= "table" or d > 40 then return end
        if type(rawget(w, "text")) == "string" then labels[w.text] = true end
        for _, c in ipairs(w) do walk(c, d + 1) end
    end
    walk(app.screens[2], 0)
    check("images are listed, other files are not", labels["mountains.png"] and labels["paper.jpg"] and not labels["notes.txt"])
    check("picking an image", T.tapText("mountains.png"))
end)
T.wait(1)
T.shot("z4-settings-after")
T.step(function()
    check("KOReader is set to show that image",
        G_reader_settings:readSetting("screensaver_type") == "document_cover"
        and G_reader_settings:readSetting("screensaver_document_cover") == wall .. "/mountains.png")
    check("back on Settings", #app.screens == 1)
    T.tap(600, 300) -- dismiss the toast
end)
T.step(function() check("opening the picker again", T.tapText("Show")) end)
T.step(function() check("choosing a random image from a folder", T.tapText("A random image from a folder")) end)
T.wait(1)
T.shot("z5-choose-folder")
T.step(function()
    check("the folder chooser starts in the image's folder", app.screens[2] and app.screens[2].path == wall)
    check("tapping the check mark", T.tapIcon("check"))
end)
T.step(function()
    check("KOReader is set to a random image from that folder",
        G_reader_settings:readSetting("screensaver_type") == "random_image"
        and G_reader_settings:readSetting("screensaver_dir") == wall)
    T.tap(600, 300)
end)
T.step(function() T.tapText("Show") end)
T.step(function() check("choosing the book cover", T.tapText("The cover of the book I'm reading")) end)
T.step(function()
    check("KOReader is set to the cover", G_reader_settings:readSetting("screensaver_type") == "cover")
    G_reader_settings:saveSetting("screensaver_type", before.type)
    G_reader_settings:saveSetting("screensaver_document_cover", before.image)
    G_reader_settings:saveSetting("screensaver_dir", before.dir)
end)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
