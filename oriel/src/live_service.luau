-- Background service that plays live video wallpapers on each monitor via mpvpaper.
-- Pollen keeps a still poster frame as its saved wallpaper; this service watches each monitor's
-- wallpaper path and runs a per-monitor systemd user unit whenever a poster maps to a video.
local live = require("./src/live.luau")

local START_VIDEO_SCRIPT = [==[
out=$1; video=$2
unit="wallpaper-live-$out.service"
systemctl --user stop "$unit" 2>/dev/null || true
exec systemd-run --user --quiet --collect --service-type=exec --unit="$unit" \
  -p TimeoutStopSec=2 -p Restart=on-failure -p RestartSec=2 --setenv=WAYLAND_DISPLAY \
  mpvpaper -p -a FULL -o "no-audio loop-file=inf panscan=1.0 hwdec=auto-safe" "$out" "$video"
]==]

local START_SCENE_SCRIPT = [==[
out=$1; target=$2; fps=$3; mute=$4; vol=$5; scaling=$6; nomouse=$7; noparallax=$8
unit="wallpaper-live-$out.service"
systemctl --user stop "$unit" 2>/dev/null || true
set -- linux-wallpaperengine --screen-root "$out" --scaling "$scaling"
[ "$fps" != "0" ] && set -- "$@" --fps "$fps"
if [ "$mute" = "1" ]; then
  set -- "$@" --silent
else
  set -- "$@" --volume "$vol"
fi
[ "$nomouse" = "1" ] && set -- "$@" --disable-mouse
[ "$noparallax" = "1" ] && set -- "$@" --disable-parallax
set -- "$@" "$target"
exec systemd-run --user --quiet --collect --service-type=exec --unit="$unit" \
  -p TimeoutStopSec=2 -p Restart=on-failure -p RestartSec=2 --setenv=WAYLAND_DISPLAY "$@"
]==]

local STOP_SCRIPT = [==[
unit="wallpaper-live-$1.service"
systemctl --user stop "$unit" 2>/dev/null || true
]==]

local STOP_ALL_SCRIPT = [==[
systemctl --user stop 'wallpaper-live-*.service' 2>/dev/null || true
]==]

local running = {} -- output name -> media path (or nil)
local busy = {} -- output name -> true while start/stop command is in flight
local dirty = {} -- output name -> true if settings changed while busy
local generation = 0
local initialized = false
local warnedMissingVideo = false
local warnedMissingScene = false

local function sceneOptionsKey()
  local fps = tostring(platform.getConfig("we_fps") or "60")
  local mute = platform.getConfig("we_mute") ~= false and "1" or "0"
  local vol = tostring(math.clamp(tonumber(platform.getConfig("we_volume")) or 50, 0, 100))
  local scaling = tostring(platform.getConfig("we_scaling") or "default")
  local nomouse = platform.getConfig("we_disable_mouse") == true and "1" or "0"
  local noparallax = platform.getConfig("we_disable_parallax") == true and "1" or "0"
  return table.concat({ fps, mute, vol, scaling, nomouse, noparallax }, "|"), fps, mute, vol, scaling, nomouse, noparallax
end

local lastSceneKey = select(1, sceneOptionsKey())

local function startLive(outputName, mediaPath)
  local isScene = live.isScene(mediaPath)
  local argv
  if isScene then
    if not live.hasScenePlayer() then
      running[outputName] = mediaPath
      if not warnedMissingScene then
        warnedMissingScene = true
        platform.notify(platform.tr("panel.title"), platform.tr("live.missing_scene_player"))
      end
      return
    end
    local target = live.sceneDir(mediaPath)
    if not target then return end
    local _, fps, mute, vol, scaling, nomouse, noparallax = sceneOptionsKey()
    argv = { "/bin/sh", "-c", START_SCENE_SCRIPT, "sh", outputName, target, fps, mute, vol, scaling, nomouse, noparallax }
  else
    if not live.hasPlayer() then
      running[outputName] = mediaPath
      if not warnedMissingVideo then
        warnedMissingVideo = true
        platform.notify(platform.tr("panel.title"), platform.tr("live.missing_player"))
      end
      return
    end
    argv = { "/bin/sh", "-c", START_VIDEO_SCRIPT, "sh", outputName, mediaPath }
  end
  busy[outputName] = true
  dirty[outputName] = nil
  local gen = generation
  local started = platform.runAsync(argv, function(result)
    if gen ~= generation then return end
    busy[outputName] = nil
    if result and result.exitCode == 0 then
      running[outputName] = dirty[outputName] and nil or mediaPath
    else
      running[outputName] = nil
    end
    dirty[outputName] = nil
  end, 10000)
  if not started then busy[outputName] = nil end
end

local function stopVideo(outputName)
  busy[outputName] = true
  local gen = generation
  local started = platform.runAsync({ "/bin/sh", "-c", STOP_SCRIPT, "sh", outputName }, function()
    if gen ~= generation then return end
    busy[outputName] = nil
    running[outputName] = nil
  end, 10000)
  if not started then
    busy[outputName] = nil
    running[outputName] = nil
  end
end

local function sync()
  if not initialized then return end
  local seen = {}
  for _, output in ipairs(platform.outputs()) do
    local name = output.name
    if name and name ~= "" then
      seen[name] = true
      local desired = live.videoFor(platform.wallpaperPath(name))
      if not busy[name] and desired ~= running[name] then
        if desired then
          startLive(name, desired)
        elseif running[name] then
          stopVideo(name)
        end
      end
    end
  end
  -- Stop any unit whose monitor was disconnected.
  for name in pairs(running) do
    if not seen[name] and not busy[name] then
      stopVideo(name)
    end
  end
end

local function resetAll()
  generation = generation + 1
  initialized = false
  running = {}
  busy = {}
  dirty = {}
  local gen = generation
  local started = platform.runAsync({ "/bin/sh", "-c", STOP_ALL_SCRIPT }, function()
    if gen ~= generation then return end
    initialized = true
    sync()
  end, 10000)
  if not started then
    initialized = true
  end
end

function update()
  sync()
end

function onConfigChanged()
  local nextKey = select(1, sceneOptionsKey())
  if nextKey == lastSceneKey then return end
  lastSceneKey = nextKey
  -- Restart only active Wallpaper Engine scenes so new FPS/audio/scaling/mouse settings apply live.
  for name, mediaPath in pairs(running) do
    if live.isScene(mediaPath) then
      if busy[name] then
        dirty[name] = true
      else
        running[name] = nil
      end
    end
  end
  sync()
end

function onOutputsChanged()
  resetAll()
end

function onResume()
  resetAll()
end

function onExit(_signal, reason)
  if reason == "disable" or reason == "uninstall" or reason == "shutdown" then
    platform.runAsync({ "/bin/sh", "-c", STOP_ALL_SCRIPT })
  end
end

platform.setUpdateInterval(250)
resetAll()
