-- The box. It never reads an aura: the icons live in the game's own aura containers
-- (CustomAuraContainerTemplate), which filter by spell, sort and draw by themselves, also in
-- combat, when auras are secret to addons. This file only tells them what goes where.
--
-- One line per category, growing to the left from the top right corner like the game's box:
--   heals   heals over time and shields from anybody
--   group   buffs a class gives to others
--   own     buffs only for oneself
--   rest    everything else, so no buff is ever lost
-- In each line, first the buffs with "show faded when missing", each in a fixed cell (an aura
-- slot over a faded icon of ours), then the others, by name (an aura group).
--
-- The faded icon is always there while its cell is in use; the real icon simply covers it. The
-- addon never learns which of the two is seen. For the same reason the faded icons take no
-- mouse: being hovered would tell that the buff is missing (docs/normas.md, section 3).

local _, ns = ...
local Data, Roster = ns.Data, ns.Roster

local ICON, TEXT_HEIGHT, GAP = 30, 10, 5   -- sizes of the game's own buff box
local STEP_X = ICON + GAP
local STEP_Y = ICON + TEXT_HEIGHT + GAP
local LINES = { heals = 0, group = 1, own = 2, rest = 3 }
local FADED_ALPHA = 0.4
local ENDING_SECONDS = 60 -- the game turns the time white below this

local Box = { STEP_X = STEP_X, STEP_Y = STEP_Y, lines = 4, lastError = nil, pending = false }
ns.Box = Box

-- A plain frame of ours: the containers hang from it, nothing of the game hangs from it.
local root = CreateFrame("Frame", "BuffToolsFrame", UIParent)
root:SetSize(STEP_X * 8, STEP_Y * Box.lines)
root:SetPoint("CENTER")
root:SetMovable(true)
root:SetClampedToScreen(true)
root:EnableMouse(false)
if root.SetDontSavePosition then root:SetDontSavePosition(true) end
Box.root = root

local containers = {} -- by line name, plus "blessings"
local groups = {}     -- aura groups already added, by key
local slots = {}      -- slots[line] = how many cells of the line have an aura slot
local faded = {}      -- faded[line][cell] = texture
local signature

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

-- Runs once per button, when the container creates it: the only moment an addon may touch it
-- for sure. Same parts, sizes and fonts as the game's AuraButtonArtTemplate.
local function initializeButton(button)
  button:SetSize(ICON, ICON + TEXT_HEIGHT)
  local icon = button:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(ICON, ICON)
  icon:SetPoint("TOP")
  button:SetIcon(icon)
  local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 2)
  button:SetApplicationCount(count)
  local duration = button:CreateFontString(nil, "BACKGROUND", "GameFontNormalSmall")
  duration:SetPoint("TOP", icon, "BOTTOM")
  if not pcall(button.SetDurationText, button, duration, getDurationOptions()) then
    button:SetDurationText(duration, {}) -- without the change of colour
  end
  button:SetCancelAuraButtons("RightButtonUp")
end

local function placeCell(region, line, cell)
  region:SetPoint("TOPRIGHT", root, "TOPRIGHT", -cell * STEP_X, -LINES[line] * STEP_Y)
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

local function getContainer(name, line)
  if containers[name] then return containers[name] end
  local container = CreateFrame("AuraContainer", nil, root, "CustomAuraContainerTemplate")
  container:SetUnit("player")
  container:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, -LINES[line] * STEP_Y)
  container:SetFlowLayoutAnchorPoint("TOPRIGHT")
  container:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Left, AnchorUtil.FlowDirection.Down)
  containers[name] = container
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
    layout = { elementSpacing = GAP, lineSpacing = GAP, groupSpacing = GAP },
  })
  groups[key] = true
end

-- Leaves the first cells of the line free for the fixed buffs.
local function skipCells(container, cells)
  container:SetFlowLayoutPadding(0, cells * STEP_X, 0, 0)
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
  local container, key = containers[line], line .. cell
  slots[line] = slots[line] or 0
  if cell >= slots[line] then
    if not entry then return end
    container:AddAuraSlot(key, filter, {
      candidateFilters = { includeSpellIDs = idMap({ entry }) },
      initializeFrame = function(button)
        initializeButton(button)
        placeCell(button, line, cell)
      end,
    })
    slots[line] = cell + 1
  elseif entry then
    container:SetAuraSlotCandidateFilters(key, { includeSpellIDs = idMap({ entry }) })
  end
  container:SetAuraSlotEnabled(key, entry ~= nil)
end

------------------------------------------------------------------------------------------
-- What goes where
------------------------------------------------------------------------------------------

-- Cells the entry needs: 0 when it is not kept in place or nobody can give it now.
local function cellsFor(entry, ownOnly)
  local options = ns.charDB
  if not options.missing[entry.key] then return 0 end
  local casters = Roster.Casters(entry, ownOnly)
  if casters == 0 and not options.always[entry.key] then return 0 end
  return entry.blessings and math.max(casters, 1) or 1
end

local function plan(line)
  local result = { fixed = {}, flowing = {}, blessings = {}, blessingCells = 0, blessingsFaded = 0 }
  local ownOnly = line == "own"
  local anyCells = line == "group" and cellsFor(ns.ANY_BLESSING) or 0
  for _, entry in ipairs(Data[line]) do
    if line ~= "heals" and cellsFor(entry, ownOnly) > 0 then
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

local function describe(plans)
  local parts = {}
  for _, line in ipairs({ "group", "own" }) do
    parts[#parts + 1] = line
    for _, entry in ipairs(plans[line].fixed) do parts[#parts + 1] = entry.key end
    parts[#parts + 1] = tostring(plans[line].blessingsFaded)
  end
  return table.concat(parts, " ")
end

local function applyLine(line, p)
  local container = getContainer(line, line)
  local fixed = #p.fixed
  -- An own buff keeps its cell only for the player's copy; see the "others" group below.
  local filter = line == "own" and "HELPFUL|PLAYER" or "HELPFUL"
  for cell = 0, math.max(fixed, slots[line] or 0) - 1 do
    setSlot(line, cell, p.fixed[cell + 1], filter)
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
  setGroup(container, line, "HELPFUL", { includeSpellIDs = idMap(p.flowing) },
    AuraContainerSortMethod.NameOnly)
end

local function applyAll(plans)
  for _, line in ipairs({ "heals", "group", "own" }) do applyLine(line, plans[line]) end
  local rest = getContainer("rest", "rest")
  setGroup(rest, "rest", "HELPFUL", { excludeSpellIDs = idMap(Data.heals, Data.group, Data.own) },
    AuraContainerSortMethod.ExpirationOnly)
  -- The same buff cast by somebody else (another hunter's aspect) while ours has a fixed cell.
  setGroup(rest, "others", "HELPFUL|!PLAYER", { includeSpellIDs = idMap(plans.own.fixed) },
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
  local plans = { heals = plan("heals"), group = plan("group"), own = plan("own") }
  local wanted = describe(plans)
  if wanted == signature then
    Box.pending = false
    return
  end
  local ok, err = pcall(applyAll, plans)
  -- After an error the signature stays empty, so the next event tries again.
  signature = ok and wanted or nil
  Box.pending = not ok
  Box.lastError = not ok and tostring(err) or nil
  if ok then Box.ApplyLook() end
end

local scheduled = false
function Box.Schedule()
  if scheduled then return end
  scheduled = true
  C_Timer.After(0.3, function()
    scheduled = false
    Box.Apply()
  end)
end

function Box.ApplyLook()
  root:SetScale(ns.db.scale)
  local width = ns.db.perRow * STEP_X
  root:SetWidth(width)
  if containers.rest then containers.rest:SetFlowLayoutMaximumLineSize(width) end
end

function Box.Status()
  local count = 0
  for _ in pairs(containers) do count = count + 1 end
  return ("containers: %d · fixed: %s · group members read: %d · pending: %s · locked: %s"):format(
    count, signature or "-", Roster.Size(), tostring(Box.pending), tostring(Box.Locked()))
end
