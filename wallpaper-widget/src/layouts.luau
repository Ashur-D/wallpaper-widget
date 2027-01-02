-- The ways to arrange the wallpapers. The choice is remembered.
local layouts = {}

layouts.NAMES = { "strip", "stack", "fan", "wall", "bias", "crescents" }

function layouts.isStage(name)
  return name == "bias" or name == "crescents"
end

local STACK_REACH, FAN_REACH = 5, 6 -- how many cards show on each side
local WALL_COLUMNS = 5
local WALL_SHARE = 0.8 -- of the screen width
local MIN_WALL_ROWS = 2
local OTHER_ROWS_HEIGHT = 300 -- the buttons, names and shortcuts around the cards
local MIN_MAIN_WIDTH = 480 -- its back has to hold the details
local FAN_HEIGHT = 1.3 -- room for the turned cards, as a share of the main one

local current = nil

local function stateFile()
  local dir = platform.pluginDataDir()
  return dir and (dir .. "/layout") or nil
end

function layouts.current()
  if not current then
    local file = stateFile()
    local saved = file and platform.fileExists(file) and platform.readFile(file) or ""
    saved = (saved or ""):gsub("%s+$", "")
    current = table.find(layouts.NAMES, saved) and saved or "strip"
  end
  return current
end

function layouts.set(name)
  if not table.find(layouts.NAMES, name) then return end
  current = name
  local file = stateFile()
  if file then platform.writeFile(file, name .. "\n") end
end

-- The sizes a layout works with. `height` is the room all of its cards take.
function layouts.measure(name, screenWidth, screenHeight, size, gap, slant)
  -- The main card is 16:9 and leaves room for others on narrow screens too.
  local mainWidth = math.floor(math.min(screenWidth * 0.463, screenHeight * 0.48 * 16 / 9) * size)
  mainWidth = math.min(mainWidth, math.floor((screenHeight - OTHER_ROWS_HEIGHT) * 16 / 9))
  mainWidth = math.max(mainWidth, math.min(MIN_MAIN_WIDTH, screenWidth))
  if name == "fan" then
    mainWidth = math.min(mainWidth, math.floor((screenHeight - OTHER_ROWS_HEIGHT) / FAN_HEIGHT * 16 / 9))
  end
  local mainHeight = math.floor(mainWidth * 9 / 16)
  local measures = {
    name = name,
    screenWidth = screenWidth,
    mainWidth = mainWidth,
    mainHeight = mainHeight,
    height = mainHeight,
    gap = gap,
    columns = 1,
    isGrid = name == "wall",
    isRow = name == "strip" or name == "bias",
    isStage = name == "bias" or name == "crescents",
    hasBackdrop = name == "bias" or name == "crescents",
  }
  if name == "strip" then
    measures.sliceWidth = math.max(48, math.floor(mainWidth * 0.113))
  elseif name == "fan" then
    measures.height = math.floor(mainHeight * FAN_HEIGHT)
  elseif name == "wall" then
    local room = screenWidth * WALL_SHARE
    local columns = math.max(2, math.round(WALL_COLUMNS / size))
    local width = math.floor((room - (columns - 1) * gap) / columns)
    local height = math.floor(width * 9 / 16)
    local rows = math.max(MIN_WALL_ROWS, (screenHeight - OTHER_ROWS_HEIGHT + gap) // (height + gap))
    measures.columns, measures.rows = columns, rows
    measures.tileWidth, measures.tileHeight = width, height
    measures.height = rows * (height + gap) - gap
    measures.left = (screenWidth - columns * (width + gap) + gap) / 2
  elseif name == "bias" then
    local origin = platform.getConfig("bias_origin")
    if origin ~= "left" and origin ~= "top" and origin ~= "bottom" then origin = "right" end
    local exitStyle = platform.getConfig("bias_exit")
    if exitStyle ~= "cascade" and exitStyle ~= "fade" then exitStyle = "retreat" end
    local isVertical = origin == "top" or origin == "bottom"
    measures.height = screenHeight
    measures.reach = 5
    measures.origin = origin
    measures.exitStyle = exitStyle
    measures.isVertical = isVertical
    measures.isRow = origin == "right"
    measures.skew = isVertical and 0 or math.min(0.22, (slant or 0) * 2.5)
    measures.overhang = measures.skew * screenHeight / 2
    if isVertical then
      measures.edge = origin == "bottom" and screenHeight * 0.6 or screenHeight * 0.4
      local span = origin == "bottom" and (screenHeight - measures.edge) or measures.edge
      measures.bandWidth = span * (1 - 0.78) / (1 - 0.78 ^ 5)
    else
      measures.edge = origin == "right" and screenWidth * 0.6 or screenWidth * 0.4
      local span = origin == "right" and (screenWidth + measures.overhang - measures.edge) or (measures.edge + measures.overhang)
      measures.bandWidth = span * (1 - 0.78) / (1 - 0.78 ^ 5)
    end
  elseif name == "crescents" then
    local origin = platform.getConfig("crescents_origin")
    if origin ~= "left" and origin ~= "bottom-right" and origin ~= "bottom-left" and origin ~= "top-right" and origin ~= "top-left" then
      origin = "right"
    end
    local exitStyle = platform.getConfig("crescents_exit")
    if exitStyle ~= "fade" then exitStyle = "inward" end
    measures.height = screenHeight
    measures.reach = 3
    measures.origin = origin
    measures.exitStyle = exitStyle
    measures.disc = screenHeight * 0.47 * math.min(size, 1)
  end
  return measures
end

-- The first row of the wall to show, which keeps the selected one in the middle where possible.
function layouts.firstRow(measures, index, count)
  local rowCount = math.ceil(count / measures.columns)
  local row = (index - 1) // measures.columns
  return math.clamp(row - (measures.rows - 1) // 2, 0, math.max(0, rowCount - measures.rows))
end

local function mix(from, to, share)
  return from + (to - from) * share
end

local function stripSlots(measures, position, destination, count)
  local pitch = measures.sliceWidth + measures.gap
  local base = math.floor(position)
  local side = math.ceil((measures.screenWidth - measures.mainWidth) / 2 / pitch) + 1
  local first, last = base - side, base + side + 1
  if count == 1 then first, last = destination, destination end

  local slots = {}
  local x = (measures.screenWidth - measures.mainWidth) / 2 - (position - first) * pitch
  for place = first, last do
    local distance = math.abs(place - position)
    local width = mix(measures.sliceWidth, measures.mainWidth, math.max(0, 1 - distance))
    table.insert(slots, {
      place = place,
      x = x,
      y = 0,
      width = width,
      height = measures.mainHeight,
      shade = math.min(1, distance) * 0.18 + math.clamp(distance - 1, 0, 6) * 0.06,
    })
    x = x + width + measures.gap
  end
  return slots
end

-- Cards around the main one, given by a function of their distance from it. The nearest one
-- comes last, so that it lies on top.
local function sideSlots(measures, position, destination, count, reach, slotAt)
  local first, last = math.ceil(position - reach), math.floor(position + reach)
  if count == 1 then first, last = destination, destination end
  local slots = {}
  for place = first, last do
    local offset = place - position
    local distance = math.abs(offset)
    local slot = slotAt(distance, offset < 0 and -1 or 1)
    slot.place = place
    slot.distance = distance
    slot.x = measures.screenWidth / 2 + slot.x - slot.width / 2
    slot.opacity = math.clamp(reach - distance, 0, 1)
    table.insert(slots, slot)
  end
  table.sort(slots, function(a, b)
    if a.distance ~= b.distance then return a.distance > b.distance end
    return a.place < b.place
  end)
  return slots
end

local function stackSlots(measures, position, destination, count)
  local spread = 1 + measures.gap / 100
  return sideSlots(measures, position, destination, count, STACK_REACH, function(distance, side)
    local scale = 0.8 ^ distance
    return {
      x = side * measures.mainWidth * 0.62 * spread * (1 - 0.72 ^ distance) / 0.28,
      y = measures.mainHeight * (1 - scale) / 2,
      width = measures.mainWidth * scale,
      height = measures.mainHeight * scale,
      shade = math.min(0.75, distance * 0.17),
    }
  end)
end

local function fanSlots(measures, position, destination, count)
  local radius = measures.mainHeight * 2.7
  local step = 6.5 + measures.gap / 8
  return sideSlots(measures, position, destination, count, FAN_REACH, function(distance, side)
    local near = math.min(1, distance)
    local angle = near * 17 + math.max(0, distance - 1) * step
    local height = mix(measures.mainHeight * 1.06, measures.mainHeight * 0.8, near)
    return {
      x = side * radius * math.sin(math.rad(angle)),
      y = near * measures.mainHeight * 0.1 + radius * (1 - math.cos(math.rad(angle))) * 0.4,
      width = height * mix(1.4, 0.72, near),
      height = height,
      rotation = side * angle * 0.8,
      shade = near * 0.12 + math.clamp(distance - 1, 0, 6) * 0.07,
    }
  end)
end

local function wallSlots(measures, scroll, destination, count)
  local selected = (destination - 1) % count + 1
  local columns = measures.columns
  local rowCount = math.ceil(count / columns)
  local pitch = measures.tileHeight + measures.gap
  -- A wall with few rows sits in the middle.
  local top = math.max(0, measures.height - rowCount * pitch + measures.gap) / 2
  local slots = {}
  local first = math.max(1, math.floor(scroll) * columns + 1)
  local last = math.min(count, (math.ceil(scroll) + measures.rows) * columns)
  for index = first, last do
    table.insert(slots, {
      -- Places count on past the ends of the list, but the wall shows every wallpaper once.
      place = destination - selected + index,
      x = measures.left + (index - 1) % columns * (measures.tileWidth + measures.gap),
      y = top + ((index - 1) // columns - scroll) * pitch,
      width = measures.tileWidth,
      height = measures.tileHeight,
      shade = index == selected and 0 or 0.3,
    })
  end
  return slots
end

local function biasSlots(measures, position, count, gone)
  gone = gone or 0
  if count == 0 then return {} end
  if count == 1 and gone == 0 then return {} end
  local RATIO = 0.78
  local W, H = measures.screenWidth, measures.height
  local origin = measures.origin or "right"
  local isCascade = measures.exitStyle == "cascade"
  local function stepSpan(offset) -- for offset >= 1
    return measures.bandWidth * (1 - RATIO ^ (offset - 1)) / (1 - RATIO)
  end
  local slots, base = {}, math.floor(position)
  local first = base
  local last = count == 1 and base or (base + measures.reach + 1)
  for place = first, last do
    local offset = place - position
    local near = math.clamp(offset, 0, 1)
    local bandGone = gone
    if gone > 0 and isCascade then
      local STAGGER = 0.12
      local rank = last - place
      bandGone = math.clamp(gone * (1 + (last - first) * STAGGER) - rank * STAGGER, 0, 1)
    end
    local x, y, skew = 0, 0, 0
    if origin == "right" then
      local raw = offset <= 0 and 0 or offset < 1 and mix(0, measures.edge, offset) or (measures.edge + stepSpan(offset))
      x = bandGone > 0 and mix(raw, W + measures.overhang, bandGone) or raw
      local lean = measures.overhang > 0 and math.min(1, (x - raw) / measures.overhang) or 0
      skew = measures.skew * math.max(near, lean)
    elseif origin == "left" then
      local rawRight = offset <= 0 and W or offset < 1 and mix(W, measures.edge, offset) or (measures.edge - stepSpan(offset))
      local rightEdge = bandGone > 0 and mix(rawRight, -measures.overhang, bandGone) or rawRight
      x = rightEdge - W
      local lean = measures.overhang > 0 and math.min(1, (rawRight - rightEdge) / measures.overhang) or 0
      skew = -measures.skew * math.max(near, lean)
    elseif origin == "bottom" then
      local raw = offset <= 0 and 0 or offset < 1 and mix(0, measures.edge, offset) or (measures.edge + stepSpan(offset))
      y = bandGone > 0 and mix(raw, H, bandGone) or raw
    elseif origin == "top" then
      local rawBottom = offset <= 0 and H or offset < 1 and mix(H, measures.edge, offset) or (measures.edge - stepSpan(offset))
      local bottomEdge = bandGone > 0 and mix(rawBottom, 0, bandGone) or rawBottom
      y = bottomEdge - H
    end
    table.insert(slots, {
      place = place,
      x = x,
      y = y,
      width = W,
      height = H,
      radius = 0,
      skew = skew,
      shade = offset <= 0 and 0 or (0.08 * near + 0.06 * math.max(0, offset - 1)),
    })
  end
  return slots
end

local function crescentCenter(origin, W, H, disc, r)
  if origin == "left" then return 0.25 * r, H / 2 + 0.5 * (disc - r) end
  if origin == "bottom-right" then return W - 0.35 * r, H - 0.35 * r end
  if origin == "bottom-left" then return 0.35 * r, H - 0.35 * r end
  if origin == "top-right" then return W - 0.35 * r, 0.35 * r end
  if origin == "top-left" then return 0.35 * r, 0.35 * r end
  return W - 0.25 * r, H / 2 + 0.5 * (disc - r)
end

local function crescentSlots(measures, position, count, gone)
  gone = gone or 0
  if count == 0 then return {} end
  if count == 1 and gone == 0 then return {} end
  local RATIO, DISCS = 0.68, measures.reach
  local W, H, disc = measures.screenWidth, measures.height, measures.disc
  local origin = measures.origin or "right"
  local cornerScale = tonumber(platform.getSetting("shell.corner_radius_scale")) or 1
  if cornerScale <= 0 then cornerScale = 1 end
  local slots, base = {}, math.floor(position)
  local first = gone > 0 and base or (base + 1)
  local last = count == 1 and base or (base + DISCS + 1)
  for place = first, last do
    local unshifted = place - position
    local offset = math.max(0, unshifted + (DISCS + 1) * gone)
    if gone > 0 and offset >= DISCS + 1 then continue end
    local r = disc * RATIO ^ math.max(0, offset - 1)
    -- The last one grows out of the screen edge instead of fading in.
    r = math.max(0.5, r * math.clamp(DISCS + 1 - offset, 0, 1))
    local cx, cy = crescentCenter(origin, W, H, disc, r)
    local x, y = cx - r, cy - r
    local width, height, radius = 2 * r, 2 * r, r
    if offset < 1 then
      x, y = mix(0, x, offset), mix(0, y, offset)
      width, height = mix(W, width, offset), mix(H, height, offset)
      radius = math.min(width, height) / 2 * (1 - (1 - offset) ^ 3)
    end
    local scale = math.max(0.001, height / H)
    local fixedWidth = width / scale
    x, y = x + (width - fixedWidth) / 2, y + (height - H) / 2
    table.insert(slots, {
      place = place,
      x = x,
      y = y,
      width = fixedWidth,
      height = H,
      radius = radius / scale / cornerScale,
      scale = scale,
      isHidden = offset >= DISCS + 1,
      shade = 0.06 * math.max(0, unshifted - 1),
    })
  end
  return slots
end

-- Where the cards are, from back to front: { place, x, y, width, height, shade, rotation, opacity }.
-- position is the place in the middle; scroll is the first row that the wall shows.
function layouts.slots(measures, position, scroll, destination, count, gone)
  if measures.name == "stack" then return stackSlots(measures, position, destination, count) end
  if measures.name == "fan" then return fanSlots(measures, position, destination, count) end
  if measures.name == "wall" then return wallSlots(measures, scroll, destination, count) end
  if measures.name == "bias" then return biasSlots(measures, position, count, gone) end
  if measures.name == "crescents" then return crescentSlots(measures, position, count, gone) end
  return stripSlots(measures, position, destination, count)
end

return layouts
