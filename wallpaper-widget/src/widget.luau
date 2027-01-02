local history = require("./src/history.luau")
local library = require("./src/library.luau")
local live = require("./src/live.luau")
local switcher = require("./src/switcher.luau")

local wallpapers = {}

local function tr(key, args)
  return platform.tr(key, args)
end

local function updateTooltip(activePath)
  local current = ""
  local active = activePath or library.currentWallpaper()
  if active and active ~= "" then
    current = active:match("([^/]+)$") or active
  end
  barWidget.setTooltip({
    { key = tr("panel.title"), value = current ~= "" and current or tr("widget.open") },
    { key = tr("widget.click"), value = tr("widget.toggle_panel") },
    { key = tr("widget.scroll"), value = tr("widget.scroll_hint") },
    { key = tr("widget.right_click"), value = tr("widget.random_hint") },
  })
end

local shownPaths = nil -- output name -> wallpaper

-- Notices wallpapers that were changed anywhere, also by Pollen itself.
local function followChanges()
  local paths, changed = {}, nil
  for _, output in ipairs(platform.outputs()) do
    local path = output.name and live.fromPollen(platform.wallpaperPath(output.name))
    if path and path ~= "" then
      paths[output.name] = path
      if shownPaths and shownPaths[output.name] and shownPaths[output.name] ~= path then changed = path end
    end
  end
  shownPaths = paths
  if changed then history.record(changed) end
end

function update()
  followChanges()
  barWidget.setGlyph("image")
  updateTooltip()
end

function onClick()
  platform.togglePanel("ashur-d/wallpaper-widget:hub")
end

local function withWallpapers(callback)
  if #wallpapers > 0 and not library.isStale() then
    callback()
    return
  end
  library.load(function(list)
    wallpapers = list
    callback()
  end)
end

local function currentIndex()
  local active = library.currentWallpaper()
  for i, wp in ipairs(wallpapers) do
    if wp.path == active then return i end
  end
  return nil
end

local function applyIndex(index)
  local path = wallpapers[index].path
  switcher.apply(path)
  updateTooltip(path)
  return path
end

-- Pollen's own commands only know its configured folder, so a folder chosen in this
-- plugin's settings is stepped through here.
local function stepCustom(delta)
  withWallpapers(function()
    local total = #wallpapers
    if total == 0 then return end
    local index = currentIndex() or (delta > 0 and 0 or 1)
    switcher.showOsd(applyIndex((index - 1 + delta) % total + 1))
  end)
end

local function randomCustom()
  withWallpapers(function()
    local total = #wallpapers
    if total == 0 then return end
    local current = currentIndex()
    local index
    if current and total > 1 then
      index = (current - 1 + math.random(1, total - 1)) % total + 1
    else
      index = math.random(1, total)
    end
    local undoId = switcher.remember(switcher.snapshot())
    switcher.announce(applyIndex(index), undoId)
  end)
end

function onRightClick()
  if library.customDirectory() then
    randomCustom()
    return
  end
  local undoId = switcher.remember(switcher.snapshot())
  platform.runAsync("pollen-msg wallpaper-random", function(result)
    if result and result.exitCode == 0 then switcher.announce(library.currentWallpaper(), undoId) end
    updateTooltip()
  end)
end

function onNotificationAction(id, context)
  switcher.handleAction(id, context)
end

local lastScrollTime = 0

function onScroll(axis, steps, _startsGesture)
  if axis ~= "vertical" then return end
  local now = os.clock()
  if now - lastScrollTime < 0.12 then
    return
  end
  lastScrollTime = now

  if library.customDirectory() then
    stepCustom((steps or 0) > 0 and 1 or -1)
    return
  end
  local command = (steps or 0) > 0 and "wallpaper-next" or "wallpaper-previous"
  platform.runAsync("pollen-msg " .. command, function(result)
    if result and result.exitCode == 0 then switcher.showOsd(library.currentWallpaper()) end
    updateTooltip()
  end)
end

barWidget.setGlyph("image")
updateTooltip()
