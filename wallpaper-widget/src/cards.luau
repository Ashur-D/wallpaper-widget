-- The wallpapers, and the area over them that takes clicks and the wheel.
local details = require("./details.luau")
local layouts = require("./layouts.luau")
local live = require("./live.luau")
local scene = require("./scene.luau")
local thumbnails = require("./thumbnails.luau")

local cards = {}

local MIN_SCALE = 0.001 -- zero is not allowed

-- The wheel is read from an invisible scroll area that starts far from both of its ends.
local WHEEL_ROOM = 100000
local WHEEL_PAUSE_MS = 250
local MIN_WHEEL_STEP = 56 -- what Pollen scrolls per notch, at least

local send, skewed = scene.send, scene.skewed

-- Puts nodes at their own places in one area, later ones on top. Every item is { x, y, height, node }
-- with node(translateX, translateY) making it.
local function layered(items, asRow)
  if #items == 0 then return {} end
  if asRow then
    -- Slanted cards placed on their own would take the clicks of the cards beside them.
    local nodes = {}
    for i, item in ipairs(items) do
      nodes[i] = item.node(0, 0)
    end
    return { ui.row({ key = "row", gap = scene.cardGap, height = scene.measures.height, translateX = items[1].x }, nodes) }
  end
  local nodes, above = {}, 0
  for i, item in ipairs(items) do
    -- They would lie below each other without this.
    nodes[i] = item.node(item.x, item.y - above)
    above = above + item.height
  end
  return nodes
end

local function radiusFor(slot)
  return math.min(scene.cornerRadius, math.floor(slot.height / 6))
end

local function pictureOf(path, isMiddle)
  -- Cards that only pass by do not start thumbnail jobs.
  if isMiddle then return thumbnails.resolve(path, function() scene.render() end) end
  local canWait = thumbnails.tool() and not scene.view.failures[path]
  return thumbnails.find(path) or (not canWait and not live.isVideo(path) and path) or nil
end

local function card(slot, translateX, translateY)
  local path = scene.paths[(slot.place - 1) % #scene.paths + 1]
  local isMiddle = not scene.measures.hasBackdrop and slot.place == scene.view.destination
  local isActive = not scene.measures.hasBackdrop and path == scene.view.current
  local radius = slot.radius ~= nil and slot.radius or radiusFor(slot)
  local width, height, shade = slot.width, slot.height, slot.shade
  local picture = pictureOf(path, isMiddle)

  -- The wall shows the back of a card above everything else instead of turning a small tile.
  local faceScale = isMiddle and not scene.measures.isGrid and math.max(MIN_SCALE, 1 - 2 * scene.turn) or 1

  local isBroken = picture ~= nil and scene.view.failures[path] == true
  local shadeAbove = scene.measures.hasBackdrop and picture ~= nil and not isBroken

  -- Black behind the picture shines through it and makes it darker.
  local borderWidth = (isMiddle or isActive) and 3 or 0
  local border = isMiddle and "primary" or isActive and "secondary" or nil
  local face
  if picture then
    face = ui.image({
      key = "image",
      path = picture,
      width = width,
      height = height,
      translateY = isBroken and -height or 0, -- leaving it out would keep the old value
      opacity = shadeAbove and 1 or (1 - shade),
      scaleX = faceScale,
      fit = "cover",
      radius = radius,
      borderWidth = borderWidth,
      border = border,
    })
  else
    face = ui.box({
      key = "placeholder",
      width = width,
      height = height,
      opacity = 1 - shade,
      scaleX = faceScale,
      radius = radius,
      fill = "surface_container",
    })
  end

  local faces = { face }
  if isBroken then
    -- Pollen may show it all the same, on top of this.
    table.insert(faces, 1, ui.row({
      key = "broken",
      width = width,
      height = height,
      align = "center",
      justify = "center",
      opacity = 1 - shade,
      scaleX = faceScale,
      radius = radius,
      borderWidth = borderWidth,
      border = border,
      fill = "surface_container",
    }, { ui.glyph({ key = "glyph", name = "photo-off", size = 28, color = "on_surface_variant" }) }))
  end
  if shadeAbove and shade > 0 then
    table.insert(faces, ui.box({
      key = "shade",
      width = width,
      height = height,
      translateY = -height,
      radius = radius,
      fill = ("#000000%02x"):format(math.round(shade * 255)),
    }))
  end
  if live.isLive(path) and not scene.measures.hasBackdrop and width >= 90 and height >= 90 then
    local badgeSize = 28
    local pad = 10
    local badgeOffset = (shadeAbove and shade > 0 and -2 * height or -height) + height - badgeSize - pad
    table.insert(faces, ui.row({
      key = "live-badge",
      width = badgeSize,
      height = badgeSize,
      align = "center",
      justify = "center",
      translateX = pad,
      translateY = badgeOffset,
      radius = badgeSize / 2,
      fill = "#00000099",
      opacity = 1 - shade,
      scaleX = faceScale,
    }, {
      ui.glyph({ key = "play", name = "player-play", size = 14, color = "#ffffff" }),
    }))
  end

  local distance = scene.measures.isGrid and (isMiddle and 0 or 1) or math.min(1, math.abs(slot.place - scene.position))
  local sideAlpha = scene.measures.hasBackdrop and 1 or (1 - (1 - scene.sideOpacity) * distance)
  local skew = slot.skew ~= nil and scene.skewFor(slot.skew) or scene.cardSkew
  return skewed(skew, {
    key = "card-" .. slot.place,
    width = width,
    height = height,
    translateX = translateX,
    translateY = translateY,
    opacity = sideAlpha * (slot.opacity or 1),
  }, {
    width = width,
    height = height,
    radius = radius,
    fill = shade > 0 and not shadeAbove and "#000000" or nil,
  }, faces, slot.rotation, slot.scale)
end

-- Reports whole wheel notches. The base moves along, and starts afresh after every pause.
local function onWheel(offset)
  offset = tonumber(offset) or 0
  local now = platform.nowMs()
  if not scene.wheel.base or now - scene.wheel.at > WHEEL_PAUSE_MS then
    scene.wheel.base = scene.wheel.offset or offset
  end
  scene.wheel.offset = offset
  scene.wheel.at = now
  local notch = math.max(MIN_WHEEL_STEP, ((scene.measures.height - 2 * scene.scrollInsetY) * scene.uiScale) ^ (2 / 3))
  local steps = math.round((offset - scene.wheel.base) / notch)
  if steps ~= 0 then
    scene.wheel.base = scene.wheel.base + steps * notch
    send(scene.measures.isGrid and "step-row" or "step", steps)
  end
  scene.render()
end

-- Lies over the cards and takes their clicks, because a wheel event only reaches the scroll
-- area around whatever is under the pointer. The click targets follow its scrolling.
local function inputArea(slots)
  local items = {}
  local function addArea(key, x, width, onClick)
    table.insert(items, { x = x, y = 0, height = scene.measures.height, node = function(translateX, translateY)
      return ui.box({
        key = key,
        width = width,
        height = scene.measures.height,
        translateX = translateX,
        translateY = translateY,
        onClick = onClick,
      })
    end })
  end
  -- The strip fills the whole width; backdrop layouts apply on backdrop click; others close beside cards.
  if scene.measures.hasBackdrop then
    if scene.measures.isRow and #slots > 0 then
      local firstBand = slots[1].place == scene.view.destination and slots[2] or slots[1]
      if firstBand then
        local overhang = scene.measures.overhang or 0
        local heroWidth = math.max(1, firstBand.x + overhang - scene.cardGap)
        table.insert(items, { x = -overhang, y = 0, height = scene.measures.height, node = function(x, y)
          return skewed(scene.cardSkew, {
            key = "backdrop-target",
            width = heroWidth,
            height = scene.measures.height,
            translateX = x,
            translateY = y,
          }, {
            width = heroWidth,
            height = scene.measures.height,
            onClick = function() send("card", scene.view.destination) end,
          }, {})
        end })
      else
        addArea("backdrop-target", 0, scene.screenWidth, function() send("card", scene.view.destination) end)
      end
    else
      addArea("backdrop-target", 0, scene.screenWidth, function() send("card", scene.view.destination) end)
    end
  elseif not scene.measures.isRow then
    addArea("beside", 0, scene.screenWidth, function() send("close") end)
  end
  -- A click between two pictures of the wall does nothing.
  if scene.measures.isGrid then addArea("between", scene.measures.left, scene.screenWidth - 2 * scene.measures.left, function() end) end
  for i, slot in ipairs(slots) do
    local x, y, width, height, isHidden = slot.x, slot.y, slot.width, slot.height, slot.isHidden == true
    local targetSkew = slot.skew ~= nil and scene.skewFor(slot.skew) or scene.cardSkew
    if scene.measures.name == "bias" then
      local after = slots[i + 1]
      isHidden = slot.place == scene.view.destination or after == nil
      local origin = scene.measures.origin or "right"
      if not isHidden then
        if origin == "right" then
          width = math.max(1, after.x - slot.x - scene.cardGap)
        elseif origin == "left" then
          local slotRight = slot.x + scene.screenWidth
          local afterRight = after.x + scene.screenWidth
          x = afterRight
          width = math.max(1, slotRight - x)
        elseif origin == "bottom" then
          height = math.max(1, after.y - slot.y)
        elseif origin == "top" then
          local slotBottom = slot.y + scene.measures.height
          local afterBottom = after.y + scene.measures.height
          y = afterBottom
          height = math.max(1, slotBottom - y)
        end
      end
    end
    if not isHidden then
      table.insert(items, { x = x, y = y, height = height, node = function(tx, ty)
        return skewed(targetSkew, {
          key = "target-" .. slot.place,
          width = width,
          height = height,
          translateX = tx,
          translateY = ty,
        }, {
          width = width,
          height = height,
          onClick = function() send("card", slot.place) end,
        }, {}, slot.rotation, slot.scale)
      end })
    end
  end
  -- A scroll area has no size of its own; it fills this column.
  return ui.column({
    key = "input",
    -- Wider than the screen, which leaves its scroll bar outside.
    width = scene.screenWidth + 60,
    height = scene.measures.height,
    translateY = -scene.measures.height,
  }, {
    ui.scroll({ key = "scroll", flexGrow = 1, onScroll = onWheel, revealKey = "targets" }, {
      ui.box({ key = "above", width = 1, height = WHEEL_ROOM }),
      ui.row({ key = "targets", height = scene.measures.height - 2 * scene.scrollInsetY }, {
        ui.column({
          key = "area",
          align = "start",
          width = scene.screenWidth,
          height = scene.measures.height,
          translateX = -scene.scrollInsetX,
          -- A single wallpaper leaves room beside it.
          onClick = #slots == 1 and function() send("close") end or nil,
          translateY = (scene.wheel.offset and scene.wheel.offset / scene.uiScale - WHEEL_ROOM or 0) - scene.scrollInsetY,
        }, layered(items, scene.measures.isRow)),
      }),
      ui.box({ key = "below", width = 1, height = WHEEL_ROOM }),
    }),
  })
end

local shownSource, underSource, fullPath
local drawnPlaces = {} -- of the cards in the last drawing, as place -> true

local function stageBackdrop(base, atRest, isFading)
  local W, H = scene.screenWidth, scene.measures.height
  local nodes, used = {}, {}
  local function pathAt(place) return scene.paths[(place - 1) % #scene.paths + 1] end
  local function add(source, isVisible)
    if not source or used[source] then return end
    used[source] = true
    table.insert(nodes, ui.image({
      key = "bg-" .. source,
      path = source,
      width = W,
      height = H,
      fit = "cover",
      translateX = isVisible and 0 or 2 * W,
      translateY = -#nodes * H,
      opacity = scene.keepsBackdrop and 1 or scene.layoutFade,
    }))
  end

  local path = pathAt(base)
  local isFailed = scene.view.failures[path] == true
  local source = not isFailed and pictureOf(path, base == scene.view.destination) or nil
  if source and source ~= shownSource then
    underSource, shownSource = shownSource, source
  elseif isFailed then
    underSource, shownSource = nil, nil
  end
  if atRest and not isFailed and not live.isLive(path) and not thumbnails.coverScreen() then
    fullPath = path
  elseif fullPath ~= path then
    fullPath = nil
  end

  if isFailed then
    table.insert(nodes, ui.box({
      key = "bg-failed",
      width = W,
      height = H,
      fill = "surface_container",
      opacity = scene.keepsBackdrop and 1 or scene.layoutFade,
    }))
  else
    if isFading then
      add(underSource, false)
    elseif scene.layoutFade == 1 or scene.keepsBackdrop then
      add(underSource, true)
    end
    add(shownSource, true)
    add(fullPath, true)
  end
  add(thumbnails.find(pathAt(scene.view.destination)), false)
  for place = base - 1, base + scene.measures.reach + 2 do
    add(thumbnails.find(pathAt(place)), false)
  end
  return nodes
end

function cards.draw()
  local isFading = scene.measures.exitStyle == "fade" and (scene.exitGone or 0) > 0
  local gone = isFading and 0 or (scene.exitGone or 0)
  local slots = layouts.slots(scene.measures, scene.position, scene.scroll, scene.view.destination, #scene.paths, gone)
  -- Going back, a disc starts as the whole screen. Its first drawing has exactly that size, for
  -- which the texture is loaded already; any other size would leave it empty for a moment.
  local first = slots[1]
  if gone == 0 and scene.measures.name == "crescents" and first and first.place - scene.position < 1 and not drawnPlaces[first.place] then
    first.x, first.y, first.width, first.radius, first.scale = 0, 0, scene.screenWidth, 0, 1
  end
  drawnPlaces = {}
  for _, slot in ipairs(slots) do
    drawnPlaces[slot.place] = true
  end
  local skipBiasHero = isFading and scene.measures.name == "bias" and scene.position == scene.view.destination
  local items = {}
  for _, slot in ipairs(slots) do
    if not (skipBiasHero and slot.place == scene.view.destination) then
      table.insert(items, { x = slot.x, y = slot.y, height = slot.height, node = function(x, y) return card(slot, x, y) end })
    end
  end
  local cardsNode
  if scene.measures.hasBackdrop then
    local base = math.floor(scene.position)
    local H = scene.measures.height
    local atRest = gone == 0 and scene.position == scene.view.destination and scene.layoutFade == 1
    local bgLayers = stageBackdrop(base, atRest, isFading)
    local origin = scene.measures.origin or "right"
    local shiftX, shiftY = 0, 0
    if scene.layoutFade < 1 then
      local slide = 1 - scene.layoutFade
      if origin == "left" or origin == "bottom-left" or origin == "top-left" then
        shiftX = -slide * scene.screenWidth * 0.5
      elseif origin == "top" then
        shiftY = -slide * H * 0.5
      elseif origin == "bottom" then
        shiftY = slide * H * 0.5
      else
        shiftX = slide * scene.screenWidth * 0.5
      end
    end
    cardsNode = ui.column({ key = "cards", width = scene.screenWidth, height = H, align = "start" }, {
      ui.column({ key = "backdrop", width = scene.screenWidth, height = H, align = "start", opacity = gone > 0 and 0 or 1 }, bgLayers),
      ui.column({
        key = "foreground",
        width = scene.screenWidth,
        height = H,
        align = "start",
        translateX = shiftX,
        translateY = -H + shiftY,
      }, layered(items, false)),
    })
  else
    shownSource, underSource, fullPath = nil, nil, nil
    cardsNode = ui.column({ key = "cards", width = scene.screenWidth, height = scene.measures.height, align = "start", opacity = scene.layoutFade }, layered(items, scene.measures.isRow))
  end
  local targets = scene.measures.hasBackdrop
    and layouts.slots(scene.measures, scene.view.destination, scene.scroll, scene.view.destination, #scene.paths)
    or slots
  local carouselKey = "carousel-" .. (scene.measures.isStage and "stage" or scene.measures.name)
  return ui.column({ key = carouselKey, width = scene.screenWidth, height = scene.measures.height, align = "start", clip = true }, {
    cardsNode,
    inputArea(targets),
    (scene.back and gone == 0) and details.draw() or nil,
  })
end

return cards
