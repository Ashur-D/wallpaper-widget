-- Live video wallpapers: extension detection, persistent poster frames, and Pollen path mapping.
local thumbnails = require("./thumbnails.luau")

local live = {}

live.EXTENSIONS = { "mp4", "webm", "mkv", "mov" }
local isVideoExt = {}
for _, ext in ipairs(live.EXTENSIONS) do
  isVideoExt[ext] = true
end

local POSTER_SCRIPT = [==[
src=$1; dst=$2; meta=$3; thumb=$4
mkdir -p "${dst%/*}" || exit 1
tmp="$dst.$$.tmp"
trap 'rm -f "$tmp"; exit 1' TERM INT HUP
if [ -n "$thumb" ] && [ -f "$thumb" ]; then
  cp -f "$thumb" "$tmp"
else
  case "$src" in
    *.jpg|*.JPG|*.jpeg|*.JPEG)
      cp -f "$src" "$tmp"
      ;;
    *)
      nice -n 19 ffmpeg -nostdin -v error -y -ss 1 -i "file:$src" -frames:v 1 -q:v 2 -f mjpeg "$tmp" >/dev/null 2>&1
      if [ ! -s "$tmp" ]; then
        nice -n 19 ffmpeg -nostdin -v error -y -i "file:$src" -frames:v 1 -q:v 2 -f mjpeg "$tmp" >/dev/null 2>&1
      fi
      ;;
  esac
fi
if [ -s "$tmp" ]; then
  mv -f "$tmp" "$dst"
  printf '%s' "$src" > "$meta"
else
  rm -f "$tmp"
  exit 1
fi
]==]

local metaCache = {} -- poster path -> video path (or false)

function live.isVideo(path)
  if type(path) ~= "string" then return false end
  local ext = path:match("%.(%w+)$")
  return ext ~= nil and isVideoExt[ext:lower()] == true
end

function live.isSteamPath(path)
  if type(path) ~= "string" then return false end
  return path:find("/workshop/content/431960/", 1, true) ~= nil
end

function live.isScene(path)
  return thumbnails.isScene(path)
end

function live.isLive(path)
  return live.isVideo(path) or live.isScene(path)
end

function live.sceneDir(path)
  return thumbnails.sceneTarget(path)
end

local function liveDir()
  local dir = platform.pluginDataDir()
  return dir and (dir .. "/live") or nil
end

function live.posterFor(mediaPath)
  local dir = liveDir()
  local key = dir and thumbnails.key(mediaPath)
  if not key then return nil, nil end
  local suffix = live.isScene(mediaPath) and "-s1" or ""
  local base = dir .. "/" .. key .. suffix
  return base .. ".jpg", base .. ".path"
end

function live.toPollen(path)
  if not live.isLive(path) then return path end
  return live.posterFor(path) or path
end

function live.videoFor(pollenPath)
  if type(pollenPath) ~= "string" then return nil end
  local dir = liveDir()
  if not dir then return nil end
  local prefix = dir .. "/"
  if pollenPath:sub(1, #prefix) ~= prefix or not pollenPath:match("%.jpg$") then
    return nil
  end
  local cached = metaCache[pollenPath]
  if cached ~= nil then
    if cached == false then return nil end
    return platform.fileExists(cached) and cached or nil
  end
  local metaPath = pollenPath:gsub("%.jpg$", ".path")
  local videoPath = platform.fileExists(metaPath) and platform.readFile(metaPath) or nil
  if type(videoPath) == "string" and videoPath ~= "" then
    videoPath = videoPath:gsub("%s+$", "")
    metaCache[pollenPath] = videoPath
    return platform.fileExists(videoPath) and videoPath or nil
  end
  metaCache[pollenPath] = false
  return nil
end

function live.fromPollen(pollenPath)
  return live.videoFor(pollenPath) or pollenPath
end

function live.hasPlayer()
  return platform.commandExists("mpvpaper")
end

function live.hasScenePlayer()
  return platform.commandExists("linux-wallpaperengine")
end

-- Ensures a persistent poster JPG + .path mapping exist for a live wallpaper, then calls
-- callback(posterPath). For normal images, calls callback(path) immediately.
function live.ensurePoster(path, callback)
  if not live.isLive(path) then
    callback(path)
    return
  end
  local poster, meta = live.posterFor(path)
  if not poster then
    callback(nil)
    return
  end
  if platform.fileExists(poster) and platform.fileExists(meta) then
    metaCache[poster] = path
    callback(poster)
    return
  end
  local function writeFrom(sourceThumb)
    local started = platform.runAsync({ "/bin/sh", "-c", POSTER_SCRIPT, "sh", path, poster, meta, sourceThumb or "" }, function(result)
      if result and result.exitCode == 0 and platform.fileExists(poster) then
        metaCache[poster] = path
        callback(poster)
      else
        callback(nil)
      end
    end, 15000)
    if not started then callback(nil) end
  end
  if live.isScene(path) then
    local cap = thumbnails.sceneCapturePath(path)
    if cap and platform.fileExists(cap) then
      writeFrom(cap)
      return
    end
    if live.hasScenePlayer() then
      thumbnails.captureScene(path, function(saved)
        writeFrom(saved or thumbnails.find(path) or "")
      end)
      return
    end
  end
  writeFrom(thumbnails.find(path) or "")
end

return live
