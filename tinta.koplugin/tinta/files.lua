--[[
Files: the folders on the device, as a plain list. Folders first, then the
books KOReader can open. The back arrow goes up one folder, and closes the
screen from the top folder.
]]

local DocumentRegistry = require("document/documentregistry")
local util = require("util")
local ListScreen = require("tinta/listscreen")
local data = require("tinta/data")

local files = {}

local function sizeText(bytes)
    if not bytes then return nil end
    if bytes >= 1024 * 1024 then return string.format("%.1f MB", bytes / 1024 / 1024) end
    return string.format("%d KB", math.max(1, math.floor(bytes / 1024 + 0.5)))
end

--[[
files.new(start)            the Files screen
files.new(start, pick)      the same list used to choose something:
    pick = {
        title = "Choose an image",
        extensions = { jpg = true, png = true },   -- which files to list
        folder = true,                             -- choose a folder instead of a file
        on_pick = function(path) end,
    }
]]
function files.new(start, pick)
    local app = require("tinta/app")
    local root = data.filesDir()
    local screen

    local function folderName(path)
        if path == root then return pick and pick.title or "Files" end
        return path:match("([^/]+)$") or "Files"
    end

    local function open(path)
        screen.path = path
        screen.title = folderName(path)
        screen.page = 1
        screen:refresh()
    end

    local accept
    if pick then
        accept = function(name)
            if pick.folder then return false end
            local extension = name:match("%.([^.]+)$")
            return extension ~= nil and pick.extensions[extension:lower()] == true
        end
    end

    screen = ListScreen:new{
        title = pick and pick.title or "Files",
        actions = pick and pick.folder and {
            { icon = "check", callback = function(self)
                local chosen = self.path
                app.popScreen(self)
                pick.on_pick(chosen)
            end },
        } or nil,
        build = function(self)
            local items = {}
            local entries = data.folder(self.path, accept)
            if pick and pick.folder then
                table.insert(items, { label = "Tap the check mark to use this folder" })
            end
            if #entries == 0 and not (pick and pick.folder) then
                table.insert(items, { label = pick and "Nothing to choose in this folder" or "This folder is empty" })
            end
            for _, entry in ipairs(entries) do
                if entry.is_dir then
                    table.insert(items, {
                        icon = "folder",
                        label = entry.name,
                        callback = function() open(entry.path) end,
                    })
                elseif pick then
                    table.insert(items, {
                        icon = "image",
                        label = entry.name,
                        value = sizeText(entry.size),
                        plain = true,
                        callback = function(s)
                            app.popScreen(s)
                            pick.on_pick(entry.path)
                        end,
                    })
                else
                    local name, extension = util.splitFileNameSuffix(entry.name)
                    local detail = (extension or ""):upper()
                    local size = sizeText(entry.size)
                    if size then detail = detail .. " · " .. size end
                    table.insert(items, {
                        icon = "book",
                        label = name,
                        value = detail,
                        plain = true,
                        callback = function()
                            if DocumentRegistry:hasProvider(entry.path) then
                                app.openBook(entry.path)
                            end
                        end,
                        hold_callback = function(s)
                            require("tinta/bookactions").show(entry.path, function() s:refresh() end)
                        end,
                    })
                end
            end
            return items
        end,
    }
    screen.path = root
    screen.back = function(self)
        if self.path ~= root and #self.path > #root then
            open(self.path:match("^(.*)/[^/]+$") or root)
        else
            app.popScreen(self)
        end
    end
    if start and start ~= root and start:sub(1, #root) == root
        and require("libs/libkoreader-lfs").attributes(start, "mode") == "directory" then
        screen.path = start
        screen.title = folderName(start)
    end
    screen:layout()
    return screen
end

return files
