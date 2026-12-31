-- The box. It never reads an aura: the icons live in the game's own aura containers
-- (CustomAuraContainerTemplate), which filter by spell, sort and draw by themselves, also in
-- combat, when auras are secret to addons. This file only tells them what goes where.
--
-- One line per category (a row, or a column when vertical), growing where the player chooses:
--   strip   buffs the player picked (Strip.lua); they leave their own line. Only if there are any
--   heals   heals over time and shields from anybody
--   group   buffs a class gives to others
--   own     buffs only for oneself
--   rest    everything else and the weapon enchants, so nothing is ever lost
-- In each line, first the buffs with "show faded when missing", each in a fixed cell (an aura
-- slot over a faded icon of ours), then the others, by name (an aura group). In the player's
-- line, both in the order they were picked.
--
-- The faded icon is always there while its cell is in use; the real icon simply covers it. The
-- addon never learns which of the two is seen. For the same reason the faded icons take no
-- mouse: being hovered would tell that the buff is missing (docs/normas.md, section 3).

local _, ns = ...
local Data, Roster, Strip = ns.Data, ns.Roster, ns.Strip

local ICON, GAP = 30, 5 -- sizes of the game's own buff box
local LINES = { heals = 0, group = 1, own = 2, rest = 3 } -- one more when there is a strip
local FADED_ALPHA = 0.4
local ENDING_SECONDS = 60 -- the game turns the time white below this

local Box = { lastError = nil, pending = false }
ns.Box = Box

-- A plain frame of ours: the containers hang from it, nothing of the game hangs from it.
local root = CreateFrame("Frame", "BuffToolsFrame", UIParent)
root:SetSize(1, 1)
root:SetPoint("CENTER")
root:SetMovable(true)
root:SetClampedToScreen(true)
root:EnableMouse(false)
if root.SetDontSavePosition then root:SetDontSavePosition(true) end
Box.root = root

local containers = {} -- by line name, plus "blessings"
local groups = {}     -- aura groups already added, by key
local slots = {}      -- slots[line] = how many cells of the line have an aura slot
local enchants = {}   -- weapon slots whose enchant already has an icon
local faded = {}      -- faded[line][cell] = texture
local buttons = {}    -- every icon the containers have created
local stripGroups = 0 -- aura groups of the player's line
local signature, geometryDone

------------------------------------------------------------------------------------------
-- Geometry: where the icons start and which way they go
------------------------------------------------------------------------------------------

-- The same three choices as the game's box in Edit Mode, and the same shapes: the time goes
-- under the icon in rows and beside it in columns, on the side the box grows to.
-- `right` and `up` are the directions the icons and the lines move away from the first one.
-- `strip`: the first line is the player's own.
function Box.Geometry(options, strip)
  local vertical, right, up = options.vertical == true, options.right == true, options.up == true
  local width = vertical and 60 or ICON
  local height = vertical and ICON or 40
  return {
    key = ("%s %s %s %d %s"):format(tostring(vertical), tostring(right), tostring(up), options.perRow,
      tostring(strip)),
    first = strip and 1 or 0, lines = strip and 5 or 4,
    vertical = vertical, right = right, up = up, perRow = options.perRow,
    width = width, height = height,
    stepX = width + GAP, stepY = height + GAP,
    corner = (up and "BOTTOM" or "TOP") .. (right and "LEFT" or "RIGHT"), -- of the first icon
  }
end

-- In use now. It only changes together with the containers, so it never runs ahead of them.
local geometry

function Box.Offset(g, line, cell)
  local column, row = cell, line
  if g.vertical then column, row = line, cell end
  return column * g.stepX * (g.right and 1 or -1), row * g.stepY * (g.up and 1 or -1)
end

local function placeCell(region, line, cell)
  region:ClearAllPoints()
  local number = line == "strip" and 0 or LINES[line] + geometry.first
  region:SetPoint(geometry.corner, root, geometry.corner, Box.Offset(geometry, number, cell))
end

------------------------------------------------------------------------------------------
-- Icons
------------------------------------------------------------------------------------------

local durationOptions
local function getDurationOptions()
  if durationOptions then return durationOptions end
  durationOptions = {}
  local property = Enum.DurationTextBindingProperty and Enum.DurationTextBindingProperty.RemainingDuration
  if property and C_CurveUtil and C_CurveUtil.CreateColorCurve and Enum.LuaCurveType then
    local curve = C_CurveUtil.CreateColorCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    curve:AddPoint(0, HIGHLIGHT_FONT_COLOR)
    curve:AddPoint(ENDING_SECONDS, NORMAL_FONT_COLOR)
    durationOptions.textColor = { curve = curve, property = property }
  end
  return durationOptions
end

-- Size of the button and side of the time, as the game does.
local function shapeButton(button, icon, duration)
  local g = geometry
  local side, opposite
  if g.vertical then
    side, opposite = g.right and "LEFT" or "RIGHT", g.right and "RIGHT" or "LEFT"
  else
    side, opposite = g.up and "BOTTOM" or "TOP", g.up and "TOP" or "BOTTOM"
  end
  button:SetSize(g.width, g.height)
  icon:ClearAllPoints()
  icon:SetPoint(side, button, side)
  duration:ClearAllPoints()
  duration:SetPoint(side, icon, opposite)
end

-- Runs once per button, when the container creates it: the only moment an addon may touch it
-- for sure (later, only while auras are not secret). Same parts, sizes and fonts as the game's AuraButtonArtTemplate.
local function initializeButton(button)
  local icon = button:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(ICON, ICON)
  button:SetIcon(icon)
  local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 2)
  button:SetApplicationCount(count)
  local duration = button:CreateFontString(nil, "BACKGROUND", "GameFontNormalSmall")
  if not pcall(button.SetDurationText, button, duration, getDurationOptions()) then
    button:SetDurationText(duration, {}) -- without the change of colour
  end
  button:SetCancelAuraButtons("RightButtonUp")
  shapeButton(button, icon, duration)
  local record = { button = button, icon = icon, duration = duration }
  buttons[#buttons + 1] = record
  return record
end

------------------------------------------------------------------------------------------
-- Containers
------------------------------------------------------------------------------------------

local function idMap(...)
  local map = {}
  for i = 1, select("#", ...) do
    for _, entry in ipairs((select(i, ...))) do
      for _, id in ipairs(entry.ids) do map[id] = true end
    end
  end
  return map
end

-- No groupSpacing: the game already leaves elementSpacing after the last icon of a group.
local function groupLayout()
  return { elementSpacing = GAP, lineSpacing = GAP, groupSpacing = 0,
    elementWidth = geometry.width, elementHeight = geometry.height }
end

local function shapeContainer(name)
  local g, container = geometry, containers[name].frame
  local axis, direction = AnchorUtil.FlowLayoutAxis, AnchorUtil.FlowDirection
  placeCell(container, containers[name].line, 0)
  container:SetFlowLayoutAxis(g.vertical and axis.Vertical or axis.Horizontal)
  container:SetFlowLayoutAnchorPoint(g.corner)
  container:SetFlowLayoutGrowthDirection(g.right and direction.Right or direction.Left,
    g.up and direction.Up or direction.Down)
  if name == "rest" then
    container:SetFlowLayoutMaximumLineSize(g.perRow * (g.vertical and g.stepY or g.stepX))
  end
end

local function getContainer(name, line)
  if containers[name] then return containers[name].frame end
  local container = CreateFrame("AuraContainer", nil, root, "CustomAuraContainerTemplate")
  container:SetUnit("player")
  containers[name] = { frame = container, line = line }
  shapeContainer(name)
  return container
end

local function setGroup(container, key, filter, candidates, sortMethod)
  if groups[key] then
    container:SetAuraGroupCandidateFilters(key, candidates)
    return
  end
  container:AddAuraGroup(key, filter, {
    candidateFilters = candidates,
    sortMethod = sortMethod,
    initializeFrame = initializeButton,
    layout = groupLayout(),
  })
  groups[key] = container
end

-- Leaves the first cells of the line free for the fixed buffs.
local function skipCells(container, cells)
  local g = geometry
  if g.vertical then
    local space = cells * g.stepY
    container:SetFlowLayoutPadding(0, 0, g.up and 0 or space, g.up and space or 0)
  else
    local space = cells * g.stepX
    container:SetFlowLayoutPadding(g.right and space or 0, g.right and 0 or space, 0, 0)
  end
end

local function setFaded(line, cell, entry)
  faded[line] = faded[line] or {}
  local texture = faded[line][cell]
  if not entry then
    if texture then texture:Hide() end
    return
  end
  if not texture then
    texture = root:CreateTexture(nil, "BACKGROUND")
    texture:SetSize(ICON, ICON)
    placeCell(texture, line, cell)
    texture:SetDesaturated(true)
    texture:SetAlpha(FADED_ALPHA)
    faded[line][cell] = texture
  end
  texture:SetTexture((C_Spell.GetSpellTexture(entry.icon)))
  texture:Show()
end

local function setSlot(line, cell, entry, filter)
  local container, key = containers[line].frame, line .. cell
  slots[line] = slots[line] or 0
  if cell >= slots[line] then
    if not entry then return end
    container:AddAuraSlot(key, filter, {
      candidateFilters = { includeSpellIDs = idMap({ entry }) },
      initializeFrame = function(button)
        local record = initializeButton(button)
        record.line, record.cell = line, cell
        placeCell(button, line, cell)
      end,
    })
    slots[line] = cell + 1
  elseif entry then
    container:SetAuraSlotCandidateFilters(key, { includeSpellIDs = idMap({ entry }) })
  end
  if entry then container:SetAuraSlotFilterString(key, filter) end
  container:SetAuraSlotEnabled(key, entry ~= nil)
end

-- Moves everything that already exists to the geometry in use.
local function applyGeometry()
  local g = geometry
  local across, along = g.vertical and g.lines or g.perRow, g.vertical and g.perRow or g.lines
  root:SetSize(across * g.stepX, along * g.stepY)
  for name in pairs(containers) do shapeContainer(name) end
  for key, container in pairs(groups) do container:SetAuraGroupLayout(key, groupLayout()) end
  if next(enchants) then containers.rest.frame:SetItemEnchantmentLayout(groupLayout()) end
  for _, record in ipairs(buttons) do
    shapeButton(record.button, record.icon, record.duration)
    if record.line then placeCell(record.button, record.line, record.cell) end
  end
  for line, textures in pairs(faded) do
    for cell, texture in pairs(textures) do
      if type(cell) == "number" then placeCell(texture, line, cell) end
    end
  end
end

------------------------------------------------------------------------------------------
-- What goes where
------------------------------------------------------------------------------------------

-- Cells the entry needs: 0 when it is not kept in place or nobody can give it now.
local function cellsFor(entry, ownOnly)
  local options = ns.charDB
  if entry.category == "heals" then return 0 end -- two healers can give the same one
  if not options.missing[entry.key] then return 0 end
  local casters = Roster.Casters(entry, ownOnly)
  if casters == 0 and not options.always[entry.key] then return 0 end
  return entry.blessings and math.max(casters, 1) or 1
end

local function planStrip()
  local result = { fixed = {}, flowing = {}, blessingCells = 0, blessingsFaded = 0 }
  for _, entry in ipairs(Strip.Entries()) do
    local fixed = cellsFor(entry, entry.own or entry.category == "own") > 0
    table.insert(fixed and result.fixed or result.flowing, entry)
  end
  return result
end

local function plan(line)
  local result = { fixed = {}, flowing = {}, blessings = {}, blessingCells = 0, blessingsFaded = 0 }
  local ownOnly = line == "own"
  local anyCells = line == "group" and cellsFor(ns.ANY_BLESSING) or 0
  for _, entry in ipairs(Data[line]) do
    if Strip.Has(entry) then
      -- it is in the player's line instead
    elseif cellsFor(entry, ownOnly) > 0 then
      table.insert(result.fixed, entry)
    elseif entry.blessing and anyCells > 0 then
      table.insert(result.blessings, entry)
    else
      table.insert(result.flowing, entry)
    end
  end
  -- With every blessing already in its own cell there is nothing left for "any blessing".
  -- It takes a cell for each remaining kind (never two of the same), so a blessing left by
  -- somebody who is gone still has room; only as many as paladins there are show faded.
  result.blessingCells = #result.blessings
  result.blessingsFaded = math.min(anyCells, #result.blessings)
  return result
end

local function describe(plans, g)
  local parts = { g.key }
  for _, line in ipairs({ "strip", "group", "own" }) do
    parts[#parts + 1] = line
    -- With the number of spells: a new rank can join a buff added by hand.
    for _, entry in ipairs(plans[line].fixed) do parts[#parts + 1] = entry.key .. "/" .. #entry.ids end
    if line == "strip" then
      parts[#parts + 1] = "+"
      for _, entry in ipairs(plans[line].flowing) do parts[#parts + 1] = entry.key .. "/" .. #entry.ids end
    end
    parts[#parts + 1] = tostring(plans[line].blessingsFaded)
  end
  return table.concat(parts, " ")
end

local function applyLine(line, p)
  local container = getContainer(line, line)
  local fixed = #p.fixed
  for cell = 0, math.max(fixed, slots[line] or 0) - 1 do
    local entry = p.fixed[cell + 1]
    -- An own buff keeps its cell only for the player's copy; see the "others" group below.
    setSlot(line, cell, entry, entry and entry.category == "own" and "HELPFUL|PLAYER" or "HELPFUL")
  end
  local used, visible = fixed + p.blessingCells, fixed + p.blessingsFaded
  for cell = 0, math.max(visible, (faded[line] and faded[line].count) or 0) - 1 do
    setFaded(line, cell, p.fixed[cell + 1] or (cell < visible and ns.ANY_BLESSING) or nil)
  end
  if faded[line] then faded[line].count = math.max(visible, faded[line].count or 0) end
  if line == "group" and (p.blessingCells > 0 or containers.blessings) then
    local blessings = getContainer("blessings", "group")
    skipCells(blessings, fixed)
    setGroup(blessings, "blessings", "HELPFUL", { includeSpellIDs = idMap(p.blessings) },
      AuraContainerSortMethod.NameOnly)
  end
  skipCells(container, used)
  if line == "strip" then
    -- A group for each buff, so they keep the order the player gave them.
    stripGroups = math.max(stripGroups, #p.flowing)
    for i = 1, stripGroups do
      setGroup(container, "strip" .. i, "HELPFUL", { includeSpellIDs = idMap({ p.flowing[i] }) },
        AuraContainerSortMethod.NameOnly)
    end
    return
  end
  setGroup(container, line, "HELPFUL", { includeSpellIDs = idMap(p.flowing) },
    AuraContainerSortMethod.NameOnly)
end

local function applyAll(plans)
  if #Strip.Entries() > 0 or containers.strip then applyLine("strip", plans.strip) end
  for _, line in ipairs({ "heals", "group", "own" }) do applyLine(line, plans[line]) end
  local rest = getContainer("rest", "rest")
  setGroup(rest, "rest", "HELPFUL",
    { excludeSpellIDs = idMap(Data.heals, Data.group, Data.own, Strip.Entries()) },
    AuraContainerSortMethod.ExpirationOnly)
  -- Poisons, oils and stones on the weapons: not auras, so no other line can have them.
  for _, slot in pairs(AuraContainerItemEnchantmentSlot) do
    if not enchants[slot] then
      rest:AddItemEnchantment(slot, { initializeFrame = initializeButton })
      enchants[slot] = true
      rest:SetItemEnchantmentLayout(groupLayout())
    end
  end
  -- The same buff cast by somebody else (another hunter's aspect) while ours has a fixed cell.
  local own = {}
  for _, line in ipairs({ "own", "strip" }) do
    for _, entry in ipairs(plans[line].fixed) do
      if entry.category == "own" then own[#own + 1] = entry end
    end
  end
  setGroup(rest, "others", "HELPFUL|!PLAYER", { includeSpellIDs = idMap(own) },
    AuraContainerSortMethod.NameOnly)
end

-- The containers can be reconfigured only while auras are not secret.
function Box.Locked()
  if InCombatLockdown() then return true end
  return C_Secrets ~= nil and C_Secrets.ShouldAurasBeSecret ~= nil and C_Secrets.ShouldAurasBeSecret()
end

-- Puts everything in place, or leaves it for the end of the fight. The very first time it is
-- tried anyway, so a /reload in combat does not leave the player without the box.
function Box.Apply()
  if signature and Box.Locked() then
    Box.pending = true
    return
  end
  Roster.Update()
  local plans = { strip = planStrip(), heals = plan("heals"), group = plan("group"), own = plan("own") }
  local g = Box.Geometry(ns.db, #Strip.Entries() > 0)
  local wanted = describe(plans, g)
  if wanted == signature then
    Box.pending = false
    return
  end
  geometry = g
  local ok, err = pcall(function()
    if geometryDone ~= g.key then
      geometryDone = nil
      applyGeometry()
    end
    applyAll(plans)
    geometryDone = g.key
  end)
  -- After an error the signature stays empty, so the next event tries again.
  signature = ok and wanted or nil
  Box.pending = not ok
  Box.lastError = not ok and tostring(err) or nil
end

-- Whether the box is up and showing the buffs.
function Box.Works() return signature ~= nil end

local scheduled = false
function Box.Schedule()
  if scheduled then return end
  scheduled = true
  C_Timer.After(0.3, function()
    scheduled = false
    Box.Apply()
  end)
end

function Box.Status()
  local count = 0
  for _ in pairs(containers) do count = count + 1 end
  return ("containers: %d · fixed: %s · group members read: %d · pending: %s · locked: %s"):format(
    count, signature or "-", Roster.Size(), tostring(Box.pending), tostring(Box.Locked()))
end
