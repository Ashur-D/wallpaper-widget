-- Thumbnail cache: names, background generation, and failure tracking.
local thumbnails = {}

local home = platform.getenv("HOME") or "~"
local xdgCache = platform.getenv("XDG_CACHE_HOME")
local cacheBase = (xdgCache and xdgCache ~= "" and xdgCache or (home .. "/.cache")) .. "/pollen/wallpaper-widget"
local cacheDir = cacheBase .. "/thumbnails"
local sceneCacheDir = cacheBase .. "/scenes"

local SCENE_CAPTURE_SCRIPT = [==[
target=$1; dst=$2; w=$3; h=$4; tool=$5
[ -f "$dst" ] && exit 0
mkdir -p "${dst%/*}" || exit 1
tmp="$dst.$$.tmp"
png="$tmp.png"
trap 'rm -f "$tmp" "$png"; exit 1' TERM INT HUP
timeout -k 2 30 nice -n 19 linux-wallpaperengine --no-control --silent \
  --no-audio-processing --no-web-devtools --scaling fill \
  --capture-size "${w}x${h}" --screenshot-delay 2 --screenshot "$png" "$target" >/dev/null 2>&1
if [ ! -s "$png" ]; then
  rm -f "$tmp" "$png"
  exit 1
fi
if [ "$tool" = ffmpeg ]; then
  nice -n 19 ffmpeg -nostdin -v error -y -i "file:$png" -frames:v 1 -q:v 3 -f mjpeg "$tmp" >/dev/null 2>&1
else
  nice -n 19 "$tool" "$png" -quality 90 "jpg:$tmp" >/dev/null 2>&1
fi
rm -f "$png"
if [ -s "$tmp" ]; then
  mv -f "$tmp" "$dst"
else
  rm -f "$tmp"
  exit 1
fi
]==]

-- runAsync stops a command after 5 seconds unless told otherwise; 60 seconds is its maximum.
local GENERATE_TIMEOUT_MS = 60000
local BATCH_SIZE = 4
local MAX_BATCHES = 3 -- at the same time; Pollen allows 8 commands per script, and others need some
-- How long one callback looks for missing thumbnails. Pollen stops callbacks after 25 ms.
local STEP_SECONDS = 0.008

-- Arguments: tool, width, height, then source/destination pairs. Thumbnails cover that size without
-- enlarging small images, and is moved into place only once complete. Older thumbnails of
-- the same wallpaper are removed. ImageMagick reads stdin so that special characters in
-- file names are not interpreted, and [0] picks the first frame of animated images.
local GENERATE_SCRIPT = [==[
tool=$1; w=$2; h=$3; shift 3
# Several of these run at once.
export MAGICK_THREAD_LIMIT=2
tmp=
trap 'rm -f "$tmp"; exit 1' TERM INT HUP
while [ $# -ge 2 ]; do
  src=$1; dst=$2; shift 2
  [ -f "$dst" ] && continue
  mkdir -p "${dst%/*}" || exit 1
  tmp="$dst.$$.tmp"
  if [ "$tool" = ffmpeg ]; then
    nice -n 19 ffmpeg -nostdin -v error -y -threads 2 -filter_threads 2 -i "file:$src" -threads 2 -frames:v 1 -vf "scale=w='if(gt(iw/ih,16/9),-2,min($w,iw))':h='if(gt(iw/ih,16/9),min($h,ih),-2)',crop=w='min($w,iw)':h='min($h,ih)'" -q:v 3 -f mjpeg "$tmp"
  else
    case "$src" in
      *.mp4|*.MP4|*.webm|*.WEBM|*.mkv|*.MKV|*.mov|*.MOV)
        nice -n 19 ffmpeg -nostdin -v error -y -threads 2 -filter_threads 2 -ss 1 -i "file:$src" -threads 2 -frames:v 1 -vf "scale=w='if(gt(iw/ih,16/9),-2,min($w,iw))':h='if(gt(iw/ih,16/9),min($h,ih),-2)',crop=w='min($w,iw)':h='min($h,ih)'" -q:v 3 -f mjpeg "$tmp"
        if [ ! -s "$tmp" ]; then
          nice -n 19 ffmpeg -nostdin -v error -y -threads 2 -filter_threads 2 -i "file:$src" -threads 2 -frames:v 1 -vf "scale=w='if(gt(iw/ih,16/9),-2,min($w,iw))':h='if(gt(iw/ih,16/9),min($h,ih),-2)',crop=w='min($w,iw)':h='min($h,ih)'" -q:v 3 -f mjpeg "$tmp"
        fi
        ;;
      *)
        nice -n 19 "$tool" '-[0]' -auto-orient -thumbnail "${w}x${h}^>" -gravity center -crop "${w}x${h}+0+0" +repage -quality 88 "jpg:$tmp" < "$src"
        ;;
    esac
  fi >/dev/null 2>&1
  if [ $? -eq 0 ] && [ -s "$tmp" ]; then
    mv -f "$tmp" "$dst"
    # Not the new one, which may be on screen already.
    for old in "${dst%_*}.jpg" "${dst%_*}"_*.jpg; do
      [ "$old" = "$dst" ] || rm -f "$old"
    done
  else
    rm -f "$tmp"
  fi
done
]==]

local BASE_WIDTH = 960
-- Pollen keeps up to 128 unused textures whatever their size, so this stops short of 4K.
local WIDTHS = { BASE_WIDTH, 1440, 1920, 2560 }

local thumbWidth = nil
local coversScreen = false
local tool = nil
local toolChecked = false
local pathCache = {}
local keyCache = {}
local folderHashes = {}
local ready = {} -- thumbnails already seen on disk, so sliding does not check again
local sceneReady = {} -- scene capture path -> true
local sceneMissAt = {} -- scene capture path -> os.clock() when last checked missing
local SCENE_MISS_TTL = 1.5
local pending = {}
local failed = {}
local failedPaths = {} -- wallpapers of the failed thumbnails
local batchCount = 0 -- how many run now, including those of a replaced list
local sceneCaptureRunning = false
local priorityScene = nil
local nextSceneStep = function() end
local isWaiting = false -- whether the search for missing thumbnails goes on in a moment
local goOn = function() end

-- The image tool in use, or nil when none is installed.
function thumbnails.tool()
  if not toolChecked then
    toolChecked = true
    tool = nil
    for _, name in ipairs({ "magick", "convert", "ffmpeg" }) do
      if platform.commandExists(name) then
        tool = name
        break
      end
    end
  end
  return tool
end

-- Wide enough to fill the largest screen, as the backdrop layouts do.
local function targetWidth()
  if not thumbWidth then
    local needed = 0
    for _, output in ipairs(platform.outputs()) do
      local width = output.pixelWidth or output.width or 0
      local height = output.pixelHeight or output.height or 0
      needed = math.max(needed, width, height * 16 / 9)
    end
    thumbWidth = WIDTHS[#WIDTHS]
    for _, width in ipairs(WIDTHS) do
      if width >= needed then
        thumbWidth = width
        break
      end
    end
    coversScreen = thumbWidth >= needed
  end
  return thumbWidth
end

local function isVideoPath(path)
  local ext = path and path:match("%.(%w+)$")
  if not ext then return false end
  ext = ext:lower()
  return ext == "mp4" or ext == "webm" or ext == "mkv" or ext == "mov"
end

function thumbnails.isScene(path)
  return type(path) == "string" and path:find("/workshop/content/431960/", 1, true) ~= nil and not isVideoPath(path)
end

function thumbnails.sceneTarget(path)
  if not thumbnails.isScene(path) then return nil end
  local dir = path:match("^(.*)/[^/]+$")
  if not dir then return nil end
  local gifPkg = dir .. "/gifscene.pkg"
  return platform.fileExists(gifPkg) and gifPkg or dir
end

function thumbnails.sceneCapturePath(path)
  if not thumbnails.isScene(path) then return nil end
  local key = thumbnails.key(path)
  if not key then return nil end
  return string.format("%s/%s-%d.jpg", sceneCacheDir, key, targetWidth())
end

-- Whether thumbnails are sharp on the whole screen, so that the original is not needed there.
function thumbnails.coverScreen()
  targetWidth()
  return coversScreen
end

local function hashOnto(h, text)
  for i = 1, #text do
    h = bit32.bxor(h, string.byte(text, i))
    local lo = bit32.band(h, 0xFFFF) * 16777619
    local hi = bit32.band(bit32.rshift(h, 16), 0xFFFF) * 16777619
    h = bit32.band(lo + bit32.lshift(hi, 16), 0xFFFFFFFF)
  end
  return h
end

-- The hash runs from left to right, so what a folder contributes is computed only once.
local function hashPath(path)
  local folder, filename = path:match("^(.*/)([^/]*)$")
  if not folder then folder, filename = "", path end
  local folderHash = folderHashes[folder]
  if not folderHash then
    folderHash = hashOnto(2166136261, folder)
    folderHashes[folder] = folderHash
  end
  return hashOnto(folderHash, filename)
end

-- Identifies the content of an image. It includes size and modification time, so a replaced
-- image gets a new thumbnail.
function thumbnails.key(wallpaperPath)
  local cached = keyCache[wallpaperPath]
  if cached then return cached end
  local info = platform.fileInfo(wallpaperPath)
  if not info then return nil end
  -- Rounded because the reported time varies slightly between calls.
  local mtime = math.floor((info.mtime or 0) + 0.5)
  local key = string.format("%08x_%d-%d", hashPath(wallpaperPath), info.size or 0, mtime)
  keyCache[wallpaperPath] = key
  return key
end

local function thumbPath(wallpaperPath)
  local cached = pathCache[wallpaperPath]
  if cached then return cached end
  local key = thumbnails.key(wallpaperPath)
  if not key then return nil end
  local base = (wallpaperPath:match("^.*/(.*)$") or wallpaperPath):match("^(.+)%.") or "wp"
  local safeBase = base:gsub("[^%w_%-]", "_"):sub(1, 24)
  local width = targetWidth()
  -- The "r" tells them from those made before photos were rotated.
  local sizeSuffix = width ~= BASE_WIDTH and "r-" .. width or "r"
  local path = string.format("%s/%s_%s%s.jpg", cacheDir, safeBase, key, sizeSuffix)
  pathCache[wallpaperPath] = path
  return path
end

local function needsThumb(thumb)
  return not pending[thumb] and not failed[thumb] and not platform.fileExists(thumb)
end

local function generate(items, onDone)
  local argv = { "/bin/sh", "-c", GENERATE_SCRIPT, "sh", tool, tostring(targetWidth()), tostring(targetWidth() * 9 // 16) }
  for _, item in ipairs(items) do
    pending[item.dst] = true
    table.insert(argv, item.src)
    table.insert(argv, item.dst)
  end

  local started = platform.runAsync(argv, function(result)
    -- A batch that ran out of time says nothing about the images it did not reach.
    local conclusive = #items == 1 or not (result and result.timedOut)
    for _, item in ipairs(items) do
      pending[item.dst] = nil
      if conclusive and not platform.fileExists(item.dst) then
        failed[item.dst] = true
        failedPaths[item.src] = true
      end
    end
    onDone()
  end, GENERATE_TIMEOUT_MS)

  if not started then
    for _, item in ipairs(items) do
      pending[item.dst] = nil
    end
  end
  return started
end

-- Looks at files and tools afresh, for example each time the panel opens.
function thumbnails.refresh()
  pathCache = {}
  keyCache = {}
  ready = {}
  sceneReady = {}
  sceneMissAt = {}
  toolChecked = false
  thumbWidth = nil
end

function thumbnails.clearSceneMisses()
  sceneMissAt = {}
end

function thumbnails.prioritizeScene(wallpaperPath)
  if not thumbnails.isScene(wallpaperPath) then return end
  local cap = thumbnails.sceneCapturePath(wallpaperPath)
  if not cap or sceneReady[cap] or pending[cap] or failed[cap] then return end
  if platform.fileExists(cap) then
    sceneReady[cap] = true
    return
  end
  priorityScene = wallpaperPath
  if not sceneCaptureRunning then nextSceneStep() end
end

-- Returns the thumbnail (preferring a crisp headless capture for WE scenes), or nil while none exists.
function thumbnails.find(wallpaperPath)
  if thumbnails.isScene(wallpaperPath) then
    local cap = thumbnails.sceneCapturePath(wallpaperPath)
    if cap then
      if sceneReady[cap] then return cap end
      local missed = sceneMissAt[cap]
      if not missed or (os.clock() - missed) >= SCENE_MISS_TTL then
        if platform.fileExists(cap) then
          sceneReady[cap] = true
          sceneMissAt[cap] = nil
          return cap
        end
        sceneMissAt[cap] = os.clock()
      end
    end
  end
  local thumb = thumbPath(wallpaperPath)
  if not thumb then return nil end
  if not ready[thumb] then
    if not platform.fileExists(thumb) then return nil end
    ready[thumb] = true
  end
  return thumb
end

-- Wallpapers of which no thumbnail can be made, as path -> true.
function thumbnails.failures()
  local failures = {}
  for path in pairs(failedPaths) do
    -- A replaced image gets another thumbnail.
    local thumb = thumbPath(path)
    if thumb and failed[thumb] then
      failures[path] = true
    else
      failedPaths[path] = nil
    end
  end
  return failures
end

-- Returns the thumbnail, or the original image while none exists (nil for videos). onReady runs
-- once a thumbnail requested by this call has been handled.
function thumbnails.resolve(wallpaperPath, onReady)
  local existing = thumbnails.find(wallpaperPath)
  if existing then return existing end
  local thumb = thumbPath(wallpaperPath)
  if thumb and thumbnails.tool() and needsThumb(thumb) then
    generate({ { src = wallpaperPath, dst = thumb } }, onReady)
  end
  if isVideoPath(wallpaperPath) then return nil end
  return wallpaperPath
end

function thumbnails.captureScene(wallpaperPath, onDone)
  local cap = thumbnails.sceneCapturePath(wallpaperPath)
  local target = thumbnails.sceneTarget(wallpaperPath)
  local imgTool = thumbnails.tool()
  if not cap or not target or not imgTool or not platform.commandExists("linux-wallpaperengine") then
    if onDone then onDone(nil) end
    return false
  end
  if platform.fileExists(cap) then
    sceneReady[cap] = true
    if onDone then onDone(cap) end
    return true
  end
  if pending[cap] or failed[cap] then
    if onDone then onDone(nil) end
    return false
  end
  pending[cap] = true
  local w = targetWidth()
  local h = w * 9 // 16
  local started = platform.runAsync({
    "/bin/sh", "-c", SCENE_CAPTURE_SCRIPT, "sh", target, cap, tostring(w), tostring(h), imgTool,
  }, function(result)
    pending[cap] = nil
    if result and result.exitCode == 0 and platform.fileExists(cap) then
      sceneReady[cap] = true
      if onDone then onDone(cap) end
    else
      failed[cap] = true
      if onDone then onDone(nil) end
    end
  end, 45000)
  if not started then
    pending[cap] = nil
    if onDone then onDone(nil) end
  end
  return started
end

-- Goes on in a callback of its own, to stay within the script time budget.
local function goOnSoon()
  if isWaiting then return end
  isWaiting = platform.runAsync({ "true" }, function()
    isWaiting = false
    goOn()
  end)
end

-- Generates missing thumbnails in the background. A new call replaces the previous list.
-- onReady gets the number of wallpapers, from the start of the list, that are done.
function thumbnails.generateAll(wallpapers, onProgress, onReady)
  local cursor = 1
  local unfinished = {} -- where each running batch starts, as index -> true
  local reported = 0

  -- Starts a batch with the next missing thumbnails. Returns false when that is not possible now.
  local function startBatch(stopAt)
    local first = cursor
    local missing = {}
    local isBlocked = false
    while cursor <= #wallpapers and #missing < BATCH_SIZE and os.clock() < stopAt do
      local src = wallpapers[cursor].path
      local thumb = thumbPath(src)
      -- A batch of a replaced list is still making it, and goes on here at its end.
      isBlocked = thumb ~= nil and pending[thumb] and batchCount > 0
      if isBlocked then break end
      if thumb and needsThumb(thumb) then
        table.insert(missing, { src = src, dst = thumb })
      end
      cursor = cursor + 1
    end
    if #missing == 0 then return not isBlocked end

    local started = generate(missing, function()
      batchCount = batchCount - 1
      unfinished[first] = nil
      onProgress()
      goOn()
    end)
    if started then
      batchCount = batchCount + 1
      unfinished[first] = true
    else
      cursor = first
    end
    return started
  end

  local sceneCursor = 1
  local sceneQueueStarted = false

  local function captureNextScene()
    if sceneCaptureRunning then return end
    if not platform.commandExists("linux-wallpaperengine") then return end

    local function tryCapture(src)
      local cap = thumbnails.sceneCapturePath(src)
      if not cap or pending[cap] or failed[cap] or platform.fileExists(cap) then return false end
      sceneCaptureRunning = true
      local started = thumbnails.captureScene(src, function(saved)
        sceneCaptureRunning = false
        if saved then onProgress() end
        nextSceneStep()
      end)
      if not started then sceneCaptureRunning = false end
      return started
    end

    if priorityScene then
      local src = priorityScene
      priorityScene = nil
      if tryCapture(src) then return end
    end

    while sceneCursor <= #wallpapers do
      local src = wallpapers[sceneCursor].path
      sceneCursor = sceneCursor + 1
      if thumbnails.isScene(src) and tryCapture(src) then return end
    end
  end

  nextSceneStep = captureNextScene

  goOn = function()
    if not thumbnails.tool() then return end
    local stopAt = os.clock() + STEP_SECONDS
    local canStart = true
    while canStart and cursor <= #wallpapers and batchCount < MAX_BATCHES and os.clock() < stopAt do
      canStart = startBatch(stopAt)
    end
    -- Otherwise the end of a running batch goes on.
    if canStart and cursor <= #wallpapers and batchCount < MAX_BATCHES then goOnSoon() end

    local done = cursor - 1
    for first in pairs(unfinished) do
      done = math.min(done, first - 1)
    end
    if done > reported then
      reported = done
      onReady(done)
    end
    if cursor > #wallpapers and batchCount == 0 and not sceneQueueStarted then
      sceneQueueStarted = true
      captureNextScene()
    end
  end

  -- Not at once, because the caller has just spent time on scanning the folder.
  goOnSoon()
end

-- False once the list is through, or when Pollen had too many commands running to go on.
function thumbnails.isGenerating()
  return isWaiting or batchCount > 0
end

return thumbnails
