-- LootRollAnchor: choose where the game's loot roll frames (Need / Greed / Pass) appear.
--
-- The game stacks its roll frames (GroupLootFrame1..4, and the bonus roll frames) above
-- GroupLootContainer, a frame placed by the bottom-of-screen layout at the bottom centre.
-- Edit Mode does not offer it. This addon only changes where those frames are drawn:
--
--   * It post-hooks GroupLootContainer_Update (hooksecurefunc), the one function that
--     positions the roll frames, and re-anchors each visible roll frame to its own anchor,
--     in the same order and spacing the game uses.
--   * It never touches GroupLootContainer itself nor the bottom layout manager, and never
--     calls Blizzard functions, so the game's own layout code is not tainted.
--   * It never rolls, clicks or decides anything: the player still rolls on the game's frames.
--
-- Until the player places the anchor once, the addon changes nothing.
-- Saved: LootRollAnchorDB = { pos = { point, relPoint, x, y } or nil, growUp = bool }.
-- Code in English; texts the player reads on screen and in the menu in Spanish.

local ADDON_NAME = ...

local db
local hooked = false
local unlocked = false

local function p(msg) print("|cff66ccffLootRollAnchor|r " .. tostring(msg)) end

-- Colours of the installer's "Forever" theme (tools/addon-updater/ui/theme.slint).
local COLOR = {
  panel = { 0x1c / 255, 0x14 / 255, 0x0e / 255, 0.92 },
  border = { 0xc9 / 255, 0xa1 / 255, 0x5a / 255, 1 },
  ghost = { 0xc9 / 255, 0xa1 / 255, 0x5a / 255, 0.35 },
  gold = { 1, 0xd1 / 255, 0 },
  muted = { 0xb9 / 255, 0xb2 / 255, 0xa6 / 255 },
}

local DEFAULT_STEP = 100 -- GroupLootContainer.reservedSize: vertical space per roll frame
local SAMPLE_WIDTH = 286  -- about the width of a roll frame

------------------------------------------------------------------------------------------
-- Anchor and sample
------------------------------------------------------------------------------------------

-- The anchor is always shown (it is what the roll frames hang from) but has no visuals of
-- its own; the sample on top of it is only shown while placing it.
local anchor = CreateFrame("Frame", "LootRollAnchorFrame", UIParent)
anchor:SetSize(SAMPLE_WIDTH, DEFAULT_STEP)
anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
anchor:SetFrameStrata("DIALOG")
anchor:SetMovable(true)
anchor:SetClampedToScreen(true)
anchor:EnableMouse(false)
if anchor.SetDontSavePosition then anchor:SetDontSavePosition(true) end

local function makeBox(parent, fill, edge)
  local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
  box:SetBackdropColor(fill[1], fill[2], fill[3], fill[4])
  box:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4])
  return box
end

local sample = makeBox(anchor, COLOR.panel, COLOR.border)
sample:SetAllPoints(anchor)
sample:Hide()

local title = sample:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", 0, -14)
title:SetTextColor(COLOR.gold[1], COLOR.gold[2], COLOR.gold[3])
title:SetText("Votaciones de botín")

local hint = sample:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
hint:SetPoint("TOP", title, "BOTTOM", 0, -8)
hint:SetWidth(SAMPLE_WIDTH - 24)
hint:SetTextColor(COLOR.muted[1], COLOR.muted[2], COLOR.muted[3])
hint:SetText("Arrastra para colocarlas.\nClic derecho o /lootmove: bloquear.")

-- A faint second box shows where the next roll frame goes (up or down).
local ghost = makeBox(sample, { 0, 0, 0, 0.25 }, COLOR.ghost)
ghost:SetSize(SAMPLE_WIDTH, DEFAULT_STEP - 8)
local ghostText = ghost:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
ghostText:SetPoint("CENTER")
ghostText:SetText("Siguiente votación")

local function updateGhost()
  ghost:ClearAllPoints()
  if db and db.growUp == false then
    ghost:SetPoint("TOP", sample, "BOTTOM", 0, -4)
  else
    ghost:SetPoint("BOTTOM", sample, "TOP", 0, 4)
  end
end

local function applyPosition()
  anchor:ClearAllPoints()
  local pos = db and db.pos
  if pos then
    anchor:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
end

local function savePosition()
  local point, _, relPoint, x, y = anchor:GetPoint(1)
  if point then db.pos = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) } end
end

------------------------------------------------------------------------------------------
-- Moving the roll frames
------------------------------------------------------------------------------------------

local function gamepadUI()
  return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
end

-- Re-anchors the roll frames the game is showing. With no saved position they go back
-- exactly where GroupLootContainer_Update puts them.
local function relayout()
  local container = GroupLootContainer
  if not (db and container and container.rollFrames) or gamepadUI() then return end
  local step = container.reservedSize or DEFAULT_STEP
  for i = 1, container.maxIndex or 0 do
    local rollFrame = container.rollFrames[i]
    if rollFrame then
      rollFrame:ClearAllPoints()
      if not db.pos then
        rollFrame:SetPoint("CENTER", container, "BOTTOM", 0, step * (i - 0.5))
      elseif db.growUp == false then
        rollFrame:SetPoint("CENTER", anchor, "TOP", 0, -step * (i - 0.5))
      else
        rollFrame:SetPoint("CENTER", anchor, "BOTTOM", 0, step * (i - 0.5))
      end
    end
  end
end

local function tryHook()
  if hooked or type(GroupLootContainer_Update) ~= "function" then return hooked end
  hooksecurefunc("GroupLootContainer_Update", relayout)
  hooked = true
  return true
end

------------------------------------------------------------------------------------------
-- Placing
------------------------------------------------------------------------------------------

local function setUnlocked(on)
  unlocked = on and true or false
  if unlocked then
    updateGhost()
    sample:Show()
    anchor:EnableMouse(true)
    p("drag the box to where the loot rolls should appear; right-click it or /lootmove to lock.")
  else
    anchor:StopMovingOrSizing()
    sample:Hide()
    anchor:EnableMouse(false)
    savePosition()
    relayout()
    p("position locked.")
  end
end

anchor:RegisterForDrag("LeftButton")
anchor:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
anchor:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  if self.SetUserPlaced then self:SetUserPlaced(false) end
  savePosition()
  relayout()
end)
anchor:SetScript("OnMouseUp", function(_, button)
  if unlocked and button == "RightButton" then setUnlocked(false) end
end)

local function setGrowUp(up)
  db.growUp = up and true or false
  updateGhost()
  relayout()
  p(up and "new rolls stack upwards." or "new rolls stack downwards.")
end

local function reset()
  if unlocked then
    anchor:StopMovingOrSizing()
    sample:Hide()
    anchor:EnableMouse(false)
    unlocked = false
  end
  db.pos = nil
  applyPosition()
  relayout()
  p("back to the game's position (bottom centre).")
end

local function printStatus()
  local container = GroupLootContainer
  local shown = 0
  if container and container.rollFrames then
    for _, f in pairs(container.rollFrames) do if f and f:IsShown() then shown = shown + 1 end end
  end
  local pos = db.pos
  p(("hooked: %s · GroupLootContainer: %s · rolls shown: %d"):format(
    tostring(hooked), container and "yes" or "no", shown))
  p(("position: %s · grows: %s · gamepad UI: %s"):format(
    pos and ("%s %s %d %d"):format(pos[1], pos[2], pos[3], pos[4]) or "game default",
    db.growUp == false and "down" or "up", tostring(gamepadUI() and true or false)))
  local _, build, _, interface = GetBuildInfo()
  p(("client %s / %s"):format(tostring(build), tostring(interface)))
end

------------------------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
    LootRollAnchorDB = LootRollAnchorDB or {}
    db = LootRollAnchorDB
    if db.growUp == nil then db.growUp = true end
    applyPosition()
    updateGhost()
  end
  -- The roll frames come with the base UI; keep trying until the function exists.
  if not hooked and tryHook() then
    relayout()
  end
  if hooked and db then
    self:UnregisterEvent("ADDON_LOADED")
    self:UnregisterEvent("PLAYER_LOGIN")
  end
end)
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

------------------------------------------------------------------------------------------
-- Slash command
------------------------------------------------------------------------------------------

SLASH_LOOTROLLANCHOR1 = "/lootmove"
SLASH_LOOTROLLANCHOR2 = "/lootrollanchor"
SlashCmdList.LOOTROLLANCHOR = function(msg)
  local cmd = (msg or ""):match("^%s*(%S*)"):lower()
  if not db then
    p("not loaded yet.")
  elseif cmd == "" or cmd == "move" or cmd == "lock" then
    setUnlocked(not unlocked)
  elseif cmd == "up" then
    setGrowUp(true)
  elseif cmd == "down" then
    setGrowUp(false)
  elseif cmd == "reset" then
    reset()
  elseif cmd == "status" then
    printStatus()
  else
    p("/lootmove: show or lock the box to place the rolls | up | down: stacking | reset: game's position | status")
  end
end

------------------------------------------------------------------------------------------
-- Command menu (addon menu by the minimap), texts in Spanish. Each item runs the same
-- handler as its slash command.
------------------------------------------------------------------------------------------

local function run(cmd) SlashCmdList.LOOTROLLANCHOR(cmd) end

local function commandItem(parent, text, cmd, tip)
  local button = parent:CreateButton(text, function() run(cmd) end)
  if button.SetTooltip then
    button:SetTooltip(function(tooltip)
      tooltip:SetText(text)
      tooltip:AddLine(tip, 1, 1, 1, true)
      tooltip:AddLine("/lootmove" .. (cmd ~= "" and (" " .. cmd) or ""), 0.4, 0.8, 1)
    end)
  end
  return button
end

local function growthItem(parent, text, up)
  if parent.CreateRadio then
    return parent:CreateRadio(text,
      function() return (db.growUp ~= false) == up end,
      function() setGrowUp(up) end)
  end
  return commandItem(parent, text, up and "up" or "down", "Hacia dónde se apilan las votaciones cuando hay varias.")
end

local function buildMenu(_, root)
  root:CreateTitle("LootRollAnchor")
  root:CreateTitle("Colocar")
  commandItem(root, unlocked and "Bloquear posición" or "Mover las votaciones", "",
    "Muestra un recuadro de muestra para arrastrarlo a donde quieras que salgan las votaciones de botín, o lo bloquea.")
  growthItem(root, "Se apilan hacia arriba", true)
  growthItem(root, "Se apilan hacia abajo", false)
  commandItem(root, "Volver a la posición del juego", "reset",
    "Las votaciones vuelven a salir abajo en el centro, como sin el addon.")
  root:CreateDivider()
  root:CreateTitle("Diagnóstico")
  commandItem(root, "Estado", "status", "Escribe en el chat si el addon está activo y dónde coloca las votaciones.")
end

function LootRollAnchor_OnAddonCompartmentClick()
  if not db then return end
  if not (MenuUtil and MenuUtil.CreateContextMenu) then setUnlocked(not unlocked); return end
  -- Next frame, so the addon menu closing after this click does not close ours too.
  C_Timer.After(0, function() MenuUtil.CreateContextMenu(UIParent, buildMenu) end)
end

function LootRollAnchor_OnAddonCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("LootRollAnchor")
  GameTooltip:AddLine("Clic: menú para colocar las votaciones de botín.", 1, 1, 1)
  GameTooltip:Show()
end

function LootRollAnchor_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
