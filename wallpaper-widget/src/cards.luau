-- The wallpapers, and the area over them that takes clicks and the wheel.
local details = require("./details.luau")
local layouts = require("./layouts.luau")
local scene = require("./scene.luau")
local thumbnails = require("./thumbnails.luau")

local cards = {}

local MIN_SCALE = 0.001 -- zero is not allowed

-- The wheel is read from an invisible scroll area that starts far from both of its ends.
local WHEEL_ROOM = 100000
local WHEEL_PAUSE_MS = 250
local MIN_WHEEL_STEP = 56 -- what Noctalia scrolls per notch, at least

local send, skewed = scene.send, scene.skewed

-- Puts nodes at their own places in one area, later ones on top. Every item is { x, y, height, node }
-- with node(translateX, translateY) making it.
local function layered(items)
  if #items == 0 then return {} end
  if scene.measures.isRow then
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
  return thumbnails.find(path) or not canWait and path or nil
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
      opacity = 1 - shade,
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
    -- Noctalia may show it all the same, on top of this.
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

  local distance = scene.measures.isGrid and (isMiddle and 0 or 1) or math.min(1, math.abs(slot.place - scene.position))
  local sideAlpha = scene.measures.hasBackdrop and 1 or (1 - (1 - scene.sideOpacity) * distance)
  return skewed(scene.cardSkew, {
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
    fill = shade > 0 and "#000000" or nil,
  }, faces, slot.rotation)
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
    if scene.measures.isRow then
      local firstX = #slots > 0 and slots[1].x or scene.screenWidth
      local overhang = scene.measures.overhang or 0
      local heroWidth = math.max(1, firstX + overhang - scene.cardGap)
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
  elseif not scene.measures.isRow then
    addArea("beside", 0, scene.screenWidth, function() send("close") end)
  end
  -- A click between two pictures of the wall does nothing.
  if scene.measures.isGrid then addArea("between", scene.measures.left, scene.screenWidth - 2 * scene.measures.left, function() end) end
  for _, slot in ipairs(slots) do
    table.insert(items, { x = slot.x, y = slot.y, height = slot.height, node = function(x, y)
      return skewed(scene.cardSkew, {
        key = "target-" .. slot.place,
        width = slot.width,
        height = slot.height,
        translateX = x,
        translateY = y,
      }, {
        width = slot.width,
        height = slot.height,
        onClick = function() send("card", slot.place) end,
      }, {}, slot.rotation)
    end })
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
        }, layered(items)),
      }),
      ui.box({ key = "below", width = 1, height = WHEEL_ROOM }),
    }),
  })
end

local function backdropImage(key, place, opacity, translateY, allowFull)
  local path = scene.paths[(place - 1) % #scene.paths + 1]
  local thumb = pictureOf(path, place == scene.view.destination)
  local chosen = (allowFull and not scene.view.failures[path]) and path or thumb
  if not chosen then
    return ui.box({
      key = key,
      width = scene.screenWidth,
      height = scene.measures.height,
      translateY = translateY,
      opacity = opacity,
      fill = "surface_container",
    })
  end
  return ui.image({
    key = key,
    path = chosen,
    width = scene.screenWidth,
    height = scene.measures.height,
    translateY = translateY,
    opacity = opacity,
    fit = "cover",
  })
end

function cards.draw()
  local slots = layouts.slots(scene.measures, scene.position, scene.scroll, scene.view.destination, #scene.paths)
  local items = {}
  for i, slot in ipairs(slots) do
    items[i] = { x = slot.x, y = slot.y, height = slot.height, node = function(x, y) return card(slot, x, y) end }
  end
  local cardsNode
  if scene.measures.hasBackdrop then
    local base = math.floor(scene.position)
    local frac = scene.position - base
    local atRest = scene.position == scene.view.destination and scene.layoutFade == 1
    local bgLayers = { backdropImage("bg-base", base, 1, 0, atRest) }
    if frac > 0.001 then
      table.insert(bgLayers, backdropImage("bg-next", base + 1, frac, -scene.measures.height, false))
    end
    cardsNode = ui.column({ key = "cards", width = scene.screenWidth, height = scene.measures.height, align = "start", opacity = scene.layoutFade }, {
      ui.column({ key = "backdrop", width = scene.screenWidth, height = scene.measures.height, align = "start" }, bgLayers),
      ui.column({ key = "foreground", width = scene.screenWidth, height = scene.measures.height, align = "start", translateY = -scene.measures.height }, layered(items)),
    })
  else
    cardsNode = ui.column({ key = "cards", width = scene.screenWidth, height = scene.measures.height, align = "start", opacity = scene.layoutFade }, layered(items))
  end
  return ui.column({ key = "carousel", width = scene.screenWidth, height = scene.measures.height, align = "start", clip = true }, {
    cardsNode,
    inputArea(slots),
    scene.back and details.draw() or nil,
  })
end

return cards
