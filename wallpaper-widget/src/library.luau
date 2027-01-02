-- Wallpaper discovery shared by the carousel panel and the bar widget.
local live = require("./live.luau")

local library = {}

local home = platform.getenv("HOME") or "~"
local scannedRootDir = nil
local scannedDirMtimes = {}
local scannedSteamWe = false
local loadToken = 0

local STEAM_WE_DIRS = {
  home .. "/.local/share/Steam/steamapps/workshop/content/431960",
  home .. "/.steam/steam/steamapps/workshop/content/431960",
}

local DIGITS = 20 -- numbers in names are padded to this length, so that 10 comes after 9

local function makeSortKey(s)
  local key = s:lower():gsub("%d+", function(n)
    n = n:gsub("^0+", "")
    return ("0"):rep(DIGITS - #n) .. n
  end)
  return key
end

-- The formats Pollen can show, plus live video formats.
local IMAGE_EXTENSIONS = { "png", "jpg", "jpeg", "webp", "avif", "jxl", "heic", "heif", "gif", "bmp" }
local EXTENSIONS = {}
local isMediaExtension = {}
for _, extension in ipairs(IMAGE_EXTENSIONS) do
  table.insert(EXTENSIONS, extension)
  isMediaExtension[extension] = true
end
for _, extension in ipairs(live.EXTENSIONS) do
  table.insert(EXTENSIONS, extension)
  isMediaExtension[extension] = true
end

local function isMedia(name)
  local extension = name:match("%.(%w+)$")
  return extension ~= nil and isMediaExtension[extension:lower()] == true
end

-- The folder of an entry is the first one below the wallpaper directory, or nil at the top.
local function makeEntry(path, filename)
  local cleanName = filename:gsub("%.%w+$", "")
  return {
    path = path,
    name = cleanName,
    filename = filename,
    folder = path:sub(#scannedRootDir + 2):match("^([^/]+)/"),
    sortKey = makeSortKey(cleanName),
  }
end

local function sortEntries(list)
  table.sort(list, function(a, b)
    return a.sortKey < b.sortKey
  end)
end

local function scanDirRecursive(dir, list, depth)
  if depth > 2 then return end
  local dirInfo = platform.fileInfo(dir)
  if dirInfo then
    scannedDirMtimes[dir] = dirInfo.mtime
  end
  local entries = platform.listDir(dir)
  if not entries then return end

  for _, name in ipairs(entries) do
    if not name:match("^%.") then
      local fullPath = dir .. "/" .. name
      if isMedia(name) then
        table.insert(list, makeEntry(fullPath, name))
      else
        local info = platform.fileInfo(fullPath)
        if info and info.isDir then
          scanDirRecursive(fullPath, list, depth + 1)
        end
      end
    end
  end
end

local function withoutSlash(dir)
  return #dir > 1 and (dir:gsub("/+$", "")) or dir
end

-- The folder chosen in this plugin's settings, or nil when Pollen's own folder applies.
function library.customDirectory()
  local configured = platform.getConfig("wallpaper_dir")
  if type(configured) == "string" and configured ~= "" then
    return withoutSlash(platform.expandPath(configured))
  end
  return nil
end

local function directory()
  local custom = library.customDirectory()
  if custom then return custom end
  local dir = platform.wallpaperDirectory()
  if dir and dir ~= "" then return withoutSlash(dir) end
  return home .. "/Pictures/wallpapers"
end

function library.currentWallpaper()
  local focused = platform.focusedOutputName()
  local path = focused and platform.wallpaperPath(focused)
  if path and path ~= "" then return live.fromPollen(path) end
  for _, output in ipairs(platform.outputs()) do
    path = output.name and platform.wallpaperPath(output.name)
    if path and path ~= "" then return live.fromPollen(path) end
  end
  return nil
end

local function wantSteamWe()
  return platform.getConfig("show_wallpaper_engine") ~= false
end

-- True when the folder setting or any scanned folder changed since the last load.
function library.isStale()
  if directory() ~= scannedRootDir then return true end
  if wantSteamWe() ~= scannedSteamWe then return true end
  for dirPath, scannedMtime in pairs(scannedDirMtimes) do
    local dirInfo = platform.fileInfo(dirPath)
    -- The reported time of an unchanged folder varies slightly between calls.
    if not dirInfo or math.abs(dirInfo.mtime - scannedMtime) > 0.01 then return true end
  end
  return false
end

local function findSteamWeDir()
  for _, dir in ipairs(STEAM_WE_DIRS) do
    local info = platform.fileInfo(dir)
    if info and info.isDir then return dir end
  end
  return nil
end

local function appendSteamWeVideos(list, token, done)
  if not wantSteamWe() then
    done(list)
    return
  end
  local weDir = findSteamWeDir()
  if not weDir then
    done(list)
    return
  end
  local weInfo = platform.fileInfo(weDir)
  if weInfo then scannedDirMtimes[weDir] = weInfo.mtime end
  local cmd = 'grep -liE \'"type"[[:space:]]*:[[:space:]]*"(video|scene)"\' "$1"/*/project.json 2>/dev/null || true'
  local started = platform.runAsync({ "/bin/sh", "-c", cmd, "sh", weDir }, function(result)
    if token ~= loadToken then return end
    if result and result.stdout then
      for projPath in result.stdout:gmatch("[^\n]+") do
        local text = platform.readFile(projPath)
        local data = text and platform.json.decode(text)
        local itemDir = projPath:match("^(.*)/project%.json$")
        if type(data) == "table" and itemDir then
          local kind = type(data.type) == "string" and data.type:lower() or ""
          local title = type(data.title) == "string" and data.title ~= "" and data.title or nil
          if kind == "video" and type(data.file) == "string" and live.isVideo(data.file) then
            local videoPath = itemDir .. "/" .. data.file
            if platform.fileExists(videoPath) then
              local name = title or data.file:gsub("%.%w+$", "")
              table.insert(list, {
                path = videoPath,
                name = name,
                filename = data.file,
                folder = "Wallpaper Engine",
                sortKey = makeSortKey(name),
              })
            end
          elseif kind == "scene" then
            local previewName = type(data.preview) == "string" and data.preview ~= "" and data.preview or "preview.jpg"
            local previewPath = itemDir .. "/" .. previewName
            if platform.fileExists(previewPath) then
              local name = title or (itemDir:match("([^/]+)$") or "Scene")
              table.insert(list, {
                path = previewPath,
                name = name,
                filename = name,
                folder = "Wallpaper Engine",
                sortKey = makeSortKey(name),
              })
            end
          end
        end
      end
      sortEntries(list)
    end
    done(list)
  end, 5000)
  if not started then done(list) end
end

-- Calls callback(list) with the sorted wallpapers. It runs before load() returns unless the
-- direct scan finds nothing and the deeper `find` fallback is needed.
function library.load(callback)
  loadToken = loadToken + 1
  local token = loadToken
  local dir = directory()
  local list = {}

  scannedRootDir = dir
  scannedDirMtimes = {}
  scannedSteamWe = wantSteamWe()
  scanDirRecursive(dir, list, 0)

  if #list > 0 then
    sortEntries(list)
    appendSteamWeVideos(list, token, callback)
    return
  end

  local argv = { "find", dir, "-type", "f", "(" }
  for i, extension in ipairs(EXTENSIONS) do
    if i > 1 then table.insert(argv, "-o") end
    table.insert(argv, "-iname")
    table.insert(argv, "*." .. extension)
  end
  table.insert(argv, ")")

  local started = platform.runAsync(argv, function(result)
    if token ~= loadToken then return end
    -- One unreadable folder makes it fail, although the rest is found.
    if result and result.stdout then
      for line in result.stdout:gmatch("[^\n]+") do
        local isHidden = line:sub(#dir + 1):find("/.", 1, true)
        if not isHidden then
          local folder, filename = line:match("^(.*)/([^/]+)$")
          table.insert(list, makeEntry(line, filename))
          if not scannedDirMtimes[folder] then
            local info = platform.fileInfo(folder)
            scannedDirMtimes[folder] = info and info.mtime
          end
        end
      end
      sortEntries(list)
    end
    appendSteamWeVideos(list, token, callback)
  end, 4000)
  if not started then appendSteamWeVideos(list, token, callback) end
end

return library
