-- Applying wallpapers, announcing the change, and undoing it.
local history = require("./history.luau")
local live = require("./live.luau")

local switcher = {}

local MAX_UNDO_ENTRIES = 10
local undoEntries = {}
local lastUndoId = 0
local applyToken = 0
local stateKey = nil

local function keep()
  if not stateKey then return end
  local list = {}
  for id = lastUndoId - MAX_UNDO_ENTRIES + 1, lastUndoId do
    if undoEntries[id] then table.insert(list, { id = id, entries = undoEntries[id] }) end
  end
  platform.state.set(stateKey, { lastId = lastUndoId, list = list })
end

-- Keeps what can be undone when this entry starts over, which it does when a setting changes.
function switcher.keepAs(key)
  stateKey = key
  local kept = platform.state.get(key)
  if not kept then return end
  lastUndoId = kept.lastId
  for _, item in ipairs(kept.list) do
    undoEntries[item.id] = item.entries
  end
end

-- The wallpaper of every output, taken before a change so that it can be undone.
function switcher.snapshot()
  local entries = {}
  for _, output in ipairs(platform.outputs()) do
    local path = output.name and platform.wallpaperPath(output.name)
    if path and path ~= "" then
      table.insert(entries, { output = output.name, path = path })
    end
  end
  return entries
end

local function restore(entries)
  local changed = {}
  local samePath = #entries > 0 and entries[1].path or nil
  for _, entry in ipairs(entries) do
    if entry.path ~= samePath then samePath = nil end
    -- The file may have been moved to the trash since.
    if platform.wallpaperPath(entry.output) ~= entry.path and platform.fileExists(entry.path) then
      table.insert(changed, entry)
    end
  end
  if samePath and #changed == #entries then
    platform.setWallpaper(samePath)
    return
  end
  for _, entry in ipairs(changed) do
    platform.setWallpaper(entry.output, entry.path)
  end
end

-- Remembers a snapshot for undoing and returns its id, or nil when there is none.
function switcher.remember(before)
  if #before == 0 then return nil end
  lastUndoId = lastUndoId + 1
  undoEntries[lastUndoId] = before
  undoEntries[lastUndoId - MAX_UNDO_ENTRIES] = nil
  keep()
  return lastUndoId
end

local function newestUndoId()
  for id = lastUndoId, lastUndoId - MAX_UNDO_ENTRIES + 1, -1 do
    if undoEntries[id] then return id end
  end
  return nil
end

function switcher.canUndo()
  return newestUndoId() ~= nil
end

-- output is a connector name, or nil for every output.
function switcher.apply(path, output)
  applyToken = applyToken + 1
  local token = applyToken
  history.record(path)
  live.ensurePoster(path, function(targetPath)
    if token ~= applyToken or not targetPath then return end
    if output then
      platform.setWallpaper(output, targetPath)
    else
      platform.setWallpaper(targetPath)
    end
  end)
end

-- Shows the wallpaper name in Pollen's on-screen popup when that setting is on.
function switcher.showOsd(path)
  if platform.getConfig("osd_on_change") ~= true or not path or path == "" then return end
  local filename = path:match("([^/]+)$") or path
  local name = filename:gsub("%.%w+$", "")
  platform.osd.show("photo", name)
end

-- Announces a change in the ways chosen in the settings. undoId comes from switcher.remember.
-- The entry that calls this must define a global onNotificationAction(id, context) that
-- forwards to switcher.handleAction.
function switcher.announce(path, undoId)
  switcher.showOsd(path)
  if platform.getConfig("notify_on_change") == false then return end
  local title = platform.tr("panel.title")
  local body = platform.tr("notify.switched")
  local filename = path and (path:match("([^/]+)$") or path) or ""
  if filename ~= "" then body = body .. ": " .. filename end

  if not undoId then
    platform.notify(title, body)
    return
  end
  platform.notify(title, body, {
    actions = { { id = "undo", label = platform.tr("notify.undo") } },
    onAction = "onNotificationAction",
    context = undoId,
  })
end

-- Returns true when a previous wallpaper was restored.
function switcher.handleAction(id, context)
  local undoId = tonumber(context)
  local before = undoId and undoEntries[undoId]
  if id ~= "undo" or not before then return false end
  undoEntries[undoId] = nil
  keep()
  restore(before)
  return true
end

-- Undoes the newest remembered change. Returns true when there was one.
function switcher.undoLast()
  return switcher.handleAction("undo", newestUndoId())
end

return switcher
