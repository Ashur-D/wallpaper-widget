-- Drawing side of the carousel: a see-through layer that shows what panel.luau publishes
-- and sends clicks back.
local buttons = require("./src/buttons.luau")
local cards = require("./src/cards.luau")
local layouts = require("./src/layouts.luau")
local preview = require("./src/preview.luau")
local rows = require("./src/rows.luau")
local scene = require("./src/scene.luau")
local tabs = require("./src/tabs.luau")
local texts = require("./src/texts.luau")
local thumbnails = require("./src/thumbnails.luau")

local TALLEST_ROW = 2 * scene.BAR_HEIGHT + buttons.GAP -- one with two lines
local SLIDE_TIME_MS = 80
local FADE_TIME_MS = 45
local LAYOUT_FADE_TIME_MS = 45
local TURN_TIME_MS = 70
local CHROME_EXIT_MS = 200
local EXIT_MS = { bias = 480, crescents = 540 }
local FADE_EXIT_MS = 160
local HIDE_SECONDS = "0.5"
local MAX_SLIDE_CARDS = 4
local MAX_SLIDE_ROWS = 2

local showNames = platform.getConfig("show_names") ~= false
local dimFill = ("#000000%02x"):format(math.round(scene.dimAlpha * 255))

local jumpRevision = -1
local turnedPlace = nil -- the place of the card that `scene.turn` belongs to
local activeExitId = nil
local exitMs = 0
local exitFirstTick = false
local exitSignaled = false
local ticking = false
local isLeaving = false

local function ease(t)
  return t < 0.5 and 4 * t ^ 3 or 1 - (2 - 2 * t) ^ 3 / 2
end

local function leave(p)
  return math.min(1, ease(p / 1.4) / ease(1 / 1.4))
end

local function setTicking(on)
  if ticking ~= on then
    ticking = on
    layer.setNeedsFrameTick(on)
  end
end

local function render()
  if not scene.view then return end
  scene.isHoveredShown = false
  tabs.start()
  local hasCards = #scene.paths > 0 and not scene.view.isScanning
  -- A new scroll area starts out at its own place.
  if scene.view.isPreviewing or not hasCards then scene.wheel = { at = 0 } end
  if scene.view.isPreviewing and #scene.paths > 0 then
    layer.render(preview.draw())
    scene.hovered = nil
    return
  end
  local barButtons = rows.mainButtons()
  -- Tab brings hidden buttons back only when no row is open to step through.
  local showButtons = scene.view.showButtons or (scene.view.tabSteps ~= nil and not scene.view.row)
  -- What is typed shows in the first one.
  if not showButtons then barButtons = scene.view.searching and { barButtons[1] } or {} end
  local nameNode = buttons.names(barButtons)
  local mainNode = rows.main(barButtons)
  local barStops = tabs.takeDrawn()
  local row, isTall = rows.open()
  local rowStops = tabs.takeDrawn()
  local TOOLBAR_HEIGHT = 26 + scene.ROW_GAP + scene.BAR_HEIGHT
  local rowInToolbar = not showButtons and row ~= nil and not scene.view.searching
  local tabsShown = showButtons or (row ~= nil and scene.view.tabSteps ~= nil)

  if scene.measures.isStage and hasCards then
    local carouselNode = cards.draw()
    local bottomItems, bottomHeight = {}, 0
    if showNames then
      table.insert(bottomItems, texts.footer())
      bottomHeight = bottomHeight + texts.HINT_HEIGHT
    end
    if scene.view.showHints then
      if #bottomItems > 0 then bottomHeight = bottomHeight + scene.ROW_GAP end
      table.insert(bottomItems, texts.hints())
      bottomHeight = bottomHeight + texts.HINT_HEIGHT
    end
    if tabs.finish(barStops, rowStops, tabs.takeDrawn(), tabsShown) then
      render()
      return
    end
    local topItems, topHeight
    if rowInToolbar then
      topItems = { ui.column({ key = "toolbar-row", width = scene.screenWidth, height = TOOLBAR_HEIGHT, justify = "end" }, { row }) }
      topHeight = TOOLBAR_HEIGHT
    else
      topItems = { nameNode, mainNode }
      topHeight = TOOLBAR_HEIGHT
      if row then
        table.insert(topItems, row)
        topHeight = topHeight + scene.ROW_GAP + (isTall and TALLEST_ROW or scene.BAR_HEIGHT)
      end
    end
    local chromeOpacity = scene.chromeOpacity
    local controlsAtBottom = scene.measures.name == "bias" and scene.measures.origin == "top"
    local topY = controlsAtBottom and (-topHeight - 24) or (-scene.screenHeight + 16)
    local screenChildren = {
      carouselNode,
      ui.column({
        key = "stage-top",
        width = scene.screenWidth,
        height = topHeight,
        gap = scene.ROW_GAP,
        translateY = topY,
        opacity = chromeOpacity,
      }, topItems),
    }
    if #bottomItems > 0 then
      local bottomY = controlsAtBottom and (-2 * topHeight - bottomHeight - 36) or (-topHeight - bottomHeight - 24)
      table.insert(screenChildren, ui.column({
        key = "stage-bottom",
        width = scene.screenWidth,
        height = bottomHeight,
        gap = scene.ROW_GAP,
        translateY = bottomY,
        opacity = chromeOpacity,
      }, bottomItems))
    end
    local isFadeExit = activeExitId ~= nil and scene.measures.exitStyle == "fade"
    local stageOpacity = isFadeExit and (1 - math.sqrt(scene.exitGone)) or (activeExitId and 1 or scene.fade)
    layer.render(ui.column({
      key = "screen-stage",
      width = scene.screenWidth,
      height = scene.screenHeight,
      align = "start",
      opacity = stageOpacity,
    }, screenChildren))
    if not scene.isHoveredShown then scene.hovered = nil end
    return
  end

  local children
  if rowInToolbar then
    children = { ui.column({ key = "toolbar-row", width = scene.screenWidth, height = TOOLBAR_HEIGHT, justify = "end" }, { row }) }
  else
    children = { nameNode, mainNode }
    if row then table.insert(children, row) end
  end
  if not hasCards then
    table.insert(children, texts.message())
  else
    table.insert(children, cards.draw())
    if showNames then table.insert(children, texts.footer()) end
  end
  if scene.view.showHints then table.insert(children, texts.hints()) end

  if tabs.finish(barStops, rowStops, tabs.takeDrawn(), tabsShown) then
    render()
    return
  end
  -- Makes up for the row, so that the buttons at the top stay where they are when one opens.
  if rowInToolbar or not row then
    table.insert(children, ui.box({ key = "row-room", width = 1, height = TALLEST_ROW }))
  elseif not isTall then
    table.insert(children, ui.box({ key = "row-room", width = 1, height = TALLEST_ROW - scene.BAR_HEIGHT - scene.ROW_GAP }))
  end
  layer.render(ui.column({
    key = "screen",
    width = scene.screenWidth,
    height = scene.screenHeight,
    justify = "center",
    gap = scene.ROW_GAP,
    opacity = scene.fade,
    fill = dimFill,
    onClick = function() scene.send("close") end,
  }, children))
  -- The pointer does not report leaving a button that disappears.
  if not scene.isHoveredShown then scene.hovered = nil end
end

scene.render = render

-- The row that the wall should start with.
local function targetScroll()
  if not scene.measures.isGrid or #scene.paths == 0 then return 0 end
  return layouts.firstRow(scene.measures, (scene.view.destination - 1) % #scene.paths + 1, #scene.paths)
end

local function animationsEnabled()
  return platform.getSetting("shell.animation.enabled") ~= false
end

local function useLayout(name)
  if scene.measures.name == name then return end
  local wasReady = scene.listRevision >= 0
  local wasStage = scene.measures.isStage and wasReady
  scene.useLayout(name)
  scene.keepsBackdrop = wasStage and scene.measures.isStage
  if not scene.keepsBackdrop then scene.wheel = { at = 0 } end
  scene.wheel.base = nil
  scene.position = scene.view.destination
  scene.scroll = targetScroll()
  if wasReady and animationsEnabled() then scene.layoutFade = 0 end
  -- The arrow keys need it to move by a row.
  platform.state.set("strip-columns", scene.measures.columns)
end

-- Usually the panel hides this layer first. It cannot when Pollen starts it over, for example
-- because any plugin was updated, and the layer would go on taking every click, unseen.
local function hideSoon()
  if isLeaving then return end
  isLeaving = platform.runAsync({ "sleep", HIDE_SECONDS }, function()
    isLeaving = false
    if not scene.view.open then platform.layer.hide("strip") end
  end)
end

local function showView(newView)
  if not newView then return end
  thumbnails.clearSceneMisses()
  scene.view = newView
  if scene.view.listRevision ~= scene.listRevision then
    local list = platform.state.get("strip-list")
    if list and list.revision == scene.view.listRevision then
      scene.listRevision = list.revision
      scene.paths = list.paths
    end
  end

  useLayout(scene.view.layout)
  tabs.follow()

  local viewExitId = scene.view.exitId or 0
  if viewExitId > 0 and scene.measures.isStage then
    if viewExitId ~= activeExitId then
      activeExitId = viewExitId
      exitMs = 0
      exitFirstTick = true
      exitSignaled = false
      scene.exitGone = 0
      scene.chromeOpacity = 1
      if not animationsEnabled() then
        scene.exitGone = 1
        scene.chromeOpacity = 0
        exitSignaled = true
      end
    end
  elseif scene.view.open then
    activeExitId = nil
    exitMs = 0
    exitFirstTick = false
    exitSignaled = false
    scene.exitGone = 0
    scene.chromeOpacity = 1
  end

  if not newView.open and not activeExitId then hideSoon() end

  local target = (scene.view.open or activeExitId ~= nil) and 1 or 0
  if scene.view.destination ~= turnedPlace then scene.turn = 0 end
  turnedPlace = scene.view.destination
  scene.back = scene.view.back or scene.turn > 0 and scene.back or nil
  if scene.view.jumpRevision ~= jumpRevision or not animationsEnabled() then
    jumpRevision = scene.view.jumpRevision
    scene.position = scene.view.destination
    scene.scroll = targetScroll()
  end
  if not animationsEnabled() then scene.fade, scene.layoutFade, scene.turn = target, 1, scene.view.back and 1 or 0 end
  if scene.view.open and scene.fade == 0 then scene.fade = 1 end
  scene.position = math.clamp(scene.position, scene.view.destination - MAX_SLIDE_CARDS, scene.view.destination + MAX_SLIDE_CARDS)
  local row = targetScroll()
  scene.scroll = math.clamp(scene.scroll, row - MAX_SLIDE_ROWS, row + MAX_SLIDE_ROWS)
  local needsExitTick = activeExitId ~= nil and not exitSignaled
  setTicking(needsExitTick or scene.position ~= scene.view.destination or scene.scroll ~= row or scene.fade ~= target or scene.layoutFade ~= 1 or scene.turn ~= (scene.view.back and 1 or 0))
  render()
end

local function approach(value, target, deltaMs, timeMs, tolerance)
  local nextValue = target + (value - target) * math.exp(-deltaMs / timeMs)
  return math.abs(target - nextValue) < tolerance and target or nextValue
end

function onFrameTick(deltaMs)
  if not scene.view then return end
  local delta = math.min(tonumber(deltaMs) or 16, 50)
  local target = (scene.view.open or activeExitId ~= nil) and 1 or 0
  scene.position = approach(scene.position, scene.view.destination, delta, SLIDE_TIME_MS, 0.003)
  local row = targetScroll()
  scene.scroll = approach(scene.scroll, row, delta, SLIDE_TIME_MS, 0.003)
  scene.fade = approach(scene.fade, target, delta, FADE_TIME_MS, 0.01)
  scene.layoutFade = approach(scene.layoutFade, 1, delta, LAYOUT_FADE_TIME_MS, 0.01)
  local turnTarget = scene.view.back and 1 or 0
  scene.turn = approach(scene.turn, turnTarget, delta, TURN_TIME_MS, 0.01)
  if scene.turn == 0 then scene.back = nil end

  local finishedExitId = nil
  if activeExitId and not exitSignaled then
    if exitFirstTick then
      exitFirstTick = false
    else
      exitMs = exitMs + delta
    end
    local isFadeExit = scene.measures.exitStyle == "fade"
    local duration = isFadeExit and FADE_EXIT_MS or (EXIT_MS[scene.measures.name] or 480)
    local p = math.min(1, exitMs / duration)
    scene.exitGone = isFadeExit and p or leave(p)
    scene.chromeOpacity = isFadeExit and 1 or (1 - math.min(1, exitMs / CHROME_EXIT_MS))
    if p >= 1 then
      exitSignaled = true
      finishedExitId = activeExitId
    end
  end

  local needsExitTick = activeExitId ~= nil and not exitSignaled
  if not needsExitTick and scene.position == scene.view.destination and scene.scroll == row and scene.fade == target and scene.layoutFade == 1 and scene.turn == turnTarget then
    setTicking(false)
  end
  render()
  if finishedExitId then
    platform.state.set("strip-exit-done", finishedExitId)
  end
end

platform.state.watch("strip-view", showView)
platform.state.watch("strip-press", function()
  local stop = tabs.current()
  if stop then scene.send(stop.action, stop.value, true) end
end)
showView(platform.state.get("strip-view"))
