-- LootRollAnchor: choose where the game's loot roll frames (Need / Greed / Pass) and the
-- "item won" toasts appear, and show a window with how each member of the group rolled.
--
-- Moving the roll frames: the game stacks them (GroupLootFrame1..4 and the bonus roll
-- frames) above GroupLootContainer, which the bottom-of-screen layout places at the
-- bottom centre; Edit Mode does not offer it. This addon post-hooks
-- GroupLootContainer_Update (hooksecurefunc), the one function that positions them, and
-- re-anchors each visible roll frame to its own anchor, same order and spacing.
--
-- Moving the toasts: the "item won" toasts (LootAlertSystem, with the item and the roll)
-- are placed by AlertFrame:UpdateAnchors. A post-hook re-anchors them next to the rolls.
-- Other toasts that happen to stack on top of a moved one follow it while it is shown.
--
-- It never touches GroupLootContainer, AlertFrame or the bottom layout manager, writes no
-- field on Blizzard frames and calls no Blizzard function that changes state, so the
-- game's own layout code is not tainted. It never rolls, clicks or decides anything.
-- Until the player places the anchor once, nothing is moved.
--
-- Files: Theme.lua (look), this file (anchor, placing, commands, menu), Window.lua (roll
-- window). Saved: LootRollAnchorDB (positions and options only; no data about players).
-- Code in English; texts the player reads on screen and in the menu in Spanish.

local ADDON_NAME, ns = ...
local T = ns.Theme

local hookedRolls, hookedToasts = false, false
ns.unlocked = false

local function p(msg) print("|cff66ccffLootRollAnchor|r " .. tostring(msg)) end
ns.p = p

local DEFAULT_STEP = 100 -- GroupLootContainer.reservedSize: vertical space per roll frame
local SAMPLE_WIDTH = 286  -- about the width of a roll frame
local TOAST_GAP = 10      -- gap between stacked toasts, as the game uses

------------------------------------------------------------------------------------------
-- Anchor and sample
------------------------------------------------------------------------------------------

-- The anchor is what the roll frames hang from: no visuals and never takes the mouse, so
-- it does not block clicks on what is underneath. The sample on top of it is only shown
-- while placing, and is what gets dragged.
local anchor = CreateFrame("Frame", "LootRollAnchorFrame", UIParent)
anchor:SetSize(SAMPLE_WIDTH, DEFAULT_STEP)
anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
anchor:SetMovable(true)
anchor:SetClampedToScreen(true)
anchor:EnableMouse(false)
if anchor.SetDontSavePosition then anchor:SetDontSavePosition(true) end
ns.anchor = anchor

local sample = CreateFrame("Frame", nil, anchor, "BackdropTemplate")
sample:SetAllPoints(anchor)
sample:SetFrameStrata("DIALOG")
T.Panel(sample)
sample:Hide()

local title = sample:CreateFontString(nil, "OVERLAY")
T.SetFont(title, "text", T.size.title)
T.SetColor(title, T.color.gold)
title:SetPoint("TOP", 0, -14)
title:SetText("Votaciones de botín")

local hint = sample:CreateFontString(nil, "OVERLAY")
T.SetFont(hint, "text", T.size.small)
T.SetColor(hint, T.color.textMuted)
hint:SetPoint("TOP", title, "BOTTOM", 0, -8)
hint:SetWidth(SAMPLE_WIDTH - 24)
hint:SetText("Arrastra para colocarlas.\nClic derecho o /lootmove: bloquear.")

-- A faint second box shows where the next roll frame goes (up or down).
local ghost = CreateFrame("Frame", nil, sample, "BackdropTemplate")
ghost:SetBackdrop({ bgFile = T.white, edgeFile = T.white, edgeSize = 1 })
ghost:SetBackdropColor(0, 0, 0, 0.25)
ghost:SetBackdropBorderColor(T.color.ghost[1], T.color.ghost[2], T.color.ghost[3], T.color.ghost[4])
ghost:SetSize(SAMPLE_WIDTH, DEFAULT_STEP - 8)
local ghostText = ghost:CreateFontString(nil, "OVERLAY")
T.SetFont(ghostText, "text", T.size.small)
T.SetColor(ghostText, T.color.textDisabled)
ghostText:SetPoint("CENTER")
ghostText:SetText("Siguiente votación o cartel de objeto ganado")

local function db() return ns.db end

local function updateGhost()
  ghost:ClearAllPoints()
  if db() and db().growUp == false then
    ghost:SetPoint("TOP", sample, "BOTTOM", 0, -4)
  else
    ghost:SetPoint("BOTTOM", sample, "TOP", 0, 4)
  end
end

local function applyPosition()
  anchor:ClearAllPoints()
  local pos = db() and db().pos
  if pos then
    anchor:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
end

local function savePosition()
  local point, _, relPoint, x, y = anchor:GetPoint(1)
  if point then db().pos = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) } end
end

------------------------------------------------------------------------------------------
-- Moving the roll frames and the toasts
------------------------------------------------------------------------------------------

local function gamepadUI()
  return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
end

-- Highest slot in use by the game's roll frames (0 if none is shown).
local function rollSlots()
  local container = GroupLootContainer
  local last = 0
  if container and container.rollFrames then
    for i = 1, container.maxIndex or 0 do
      if container.rollFrames[i] then last = i end
    end
  end
  return last
end

-- Puts the "item won" toasts right after the roll frames, stacking the same way.
-- Only the BOTTOM point is set, the same point the game sets (without clearing the
-- others): the game's next placement replaces it entirely, so a pooled toast reused
-- after turning this off or resetting comes back to the game's place, never stretched.
local function placeToasts()
  local d = db()
  if not (d and d.pos and d.toasts ~= false) then return end
  local system = LootAlertSystem
  if not (system and system.alertFramePool and system.alertFramePool.EnumerateActive) then return end
  local step = (GroupLootContainer and GroupLootContainer.reservedSize) or DEFAULT_STEP
  local offset = rollSlots() * step
  local up = d.growUp ~= false
  local previous
  for toast in system.alertFramePool:EnumerateActive() do
    if up then
      if previous then
        toast:SetPoint("BOTTOM", previous, "TOP", 0, TOAST_GAP)
      else
        toast:SetPoint("BOTTOM", anchor, "BOTTOM", 0, offset)
      end
    elseif previous then
      toast:SetPoint("BOTTOM", previous, "BOTTOM", 0, -(TOAST_GAP + toast:GetHeight()))
    else
      toast:SetPoint("BOTTOM", anchor, "TOP", 0, -(offset + toast:GetHeight()))
    end
    previous = toast
  end
end

-- Re-anchors the roll frames the game is showing. With no saved position they go back
-- exactly where GroupLootContainer_Update puts them.
local function relayout()
  local container = GroupLootContainer
  local d = db()
  if not (d and container and container.rollFrames) or gamepadUI() then return end
  local step = container.reservedSize or DEFAULT_STEP
  for i = 1, container.maxIndex or 0 do
    local rollFrame = container.rollFrames[i]
    if rollFrame then
      rollFrame:ClearAllPoints()
      if not d.pos then
        rollFrame:SetPoint("CENTER", container, "BOTTOM", 0, step * (i - 0.5))
      elseif d.growUp == false then
        rollFrame:SetPoint("CENTER", anchor, "TOP", 0, -step * (i - 0.5))
      else
        rollFrame:SetPoint("CENTER", anchor, "BOTTOM", 0, step * (i - 0.5))
      end
    end
  end
  placeToasts()
end

local function tryHooks()
  if not hookedRolls and type(GroupLootContainer_Update) == "function" then
    hooksecurefunc("GroupLootContainer_Update", relayout)
    hookedRolls = true
  end
  if not hookedToasts and AlertFrame and type(AlertFrame.UpdateAnchors) == "function" then
    hooksecurefunc(AlertFrame, "UpdateAnchors", placeToasts)
    hookedToasts = true
  end
  return hookedRolls and hookedToasts
end

------------------------------------------------------------------------------------------
-- Placing
------------------------------------------------------------------------------------------

local function setUnlocked(on)
  ns.unlocked = on and true or false
  if ns.unlocked then
    updateGhost()
    sample:Show()
    p("drag the boxes to where the rolls and the roll window should appear; right-click or /lootmove to lock.")
  else
    anchor:StopMovingOrSizing()
    sample:Hide()
    savePosition()
    relayout()
    p("positions locked.")
  end
  if ns.Window_SetSample then ns.Window_SetSample(ns.unlocked) end
end
ns.SetUnlocked = setUnlocked

sample:EnableMouse(true)
sample:RegisterForDrag("LeftButton")
sample:SetScript("OnDragStart", function() anchor:StartMoving() end)
sample:SetScript("OnDragStop", function()
  anchor:StopMovingOrSizing()
  if anchor.SetUserPlaced then anchor:SetUserPlaced(false) end
  savePosition()
  relayout()
end)
sample:SetScript("OnMouseUp", function(_, button)
  if button == "RightButton" then setUnlocked(false) end
end)

local function setGrowUp(up)
  db().growUp = up and true or false
  updateGhost()
  relayout()
  p(up and "new rolls stack upwards." or "new rolls stack downwards.")
end

local function setToasts(on)
  db().toasts = on and true or false
  if on then
    placeToasts()
    p("'item won' toasts appear next to the rolls.")
  else
    p("'item won' toasts stay where the game puts them (from the next one).")
  end
end

local function reset()
  if ns.unlocked then setUnlocked(false) end
  db().pos = nil
  applyPosition()
  relayout()
  p("rolls back to the game's position (bottom centre).")
end

local function printStatus()
  local container = GroupLootContainer
  local d = db()
  local pos = d.pos
  p(("hooks: rolls %s, toasts %s · GroupLootContainer: %s · roll slots: %d"):format(
    tostring(hookedRolls), tostring(hookedToasts), container and "yes" or "no", rollSlots()))
  p(("position: %s · grows: %s · toasts moved: %s · window: %s · gamepad UI: %s"):format(
    pos and ("%s %s %d %d"):format(pos[1], pos[2], pos[3], pos[4]) or "game default",
    d.growUp == false and "down" or "up", tostring(d.toasts ~= false),
    d.window == false and "off" or "auto", tostring(gamepadUI() and true or false)))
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
    ns.db = LootRollAnchorDB
    if ns.db.growUp == nil then ns.db.growUp = true end
    applyPosition()
    updateGhost()
    if ns.Window_Init then ns.Window_Init() end
  end
  -- The roll frames and alerts come with the base UI; keep trying until they exist.
  if tryHooks() then relayout() end
  if hookedRolls and hookedToasts and ns.db then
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
  local d = db()
  if not d then
    p("not loaded yet.")
  elseif cmd == "" or cmd == "move" or cmd == "lock" then
    setUnlocked(not ns.unlocked)
  elseif cmd == "up" then
    setGrowUp(true)
  elseif cmd == "down" then
    setGrowUp(false)
  elseif cmd == "toasts" then
    setToasts(d.toasts == false)
  elseif cmd == "window" then
    ns.Window_Toggle()
  elseif cmd == "auto" then
    ns.Window_SetAuto(d.window == false)
  elseif cmd == "reset" then
    reset()
  elseif cmd == "status" then
    printStatus()
  elseif cmd == "debug" then
    ns.Window_Debug()
  else
    p("/lootmove: place or lock | up | down: stacking | toasts: move 'item won' toasts on/off"
      .. " | window: show or hide the roll window | auto: open it on new rolls on/off"
      .. " | reset: game's position | status | debug: loot history data")
  end
end

------------------------------------------------------------------------------------------
-- Command menu (addon menu by the minimap), texts in Spanish. Each item runs the same
-- handler as its slash command.
------------------------------------------------------------------------------------------

local function run(cmd) SlashCmdList.LOOTROLLANCHOR(cmd) end

local function tooltipFor(button, text, tip, cmd)
  if button.SetTooltip then
    button:SetTooltip(function(tooltip)
      tooltip:SetText(text)
      tooltip:AddLine(tip, 1, 1, 1, true)
      tooltip:AddLine("/lootmove" .. (cmd ~= "" and (" " .. cmd) or ""), 0.4, 0.8, 1)
    end)
  end
  return button
end

local function commandItem(parent, text, cmd, tip)
  return tooltipFor(parent:CreateButton(text, function() run(cmd) end), text, tip, cmd)
end

local function growthItem(parent, text, up)
  if parent.CreateRadio then
    return parent:CreateRadio(text,
      function() return (db().growUp ~= false) == up end,
      function() setGrowUp(up) end)
  end
  return commandItem(parent, text, up and "up" or "down", "Hacia dónde se apilan las votaciones cuando hay varias.")
end

local function checkItem(parent, text, cmd, tip, isOn)
  if parent.CreateCheckbox then
    return tooltipFor(parent:CreateCheckbox(text, isOn, function() run(cmd) end), text, tip, cmd)
  end
  return commandItem(parent, text, cmd, tip)
end

local function buildMenu(_, root)
  root:CreateTitle("LootRollAnchor")
  root:CreateTitle("Colocar")
  commandItem(root, ns.unlocked and "Bloquear posiciones" or "Mover las votaciones y la ventana", "",
    "Muestra recuadros de muestra para arrastrar las votaciones de botín y la ventana de votaciones a donde quieras, o los bloquea.")
  growthItem(root, "Se apilan hacia arriba", true)
  growthItem(root, "Se apilan hacia abajo", false)
  checkItem(root, "Mover también el cartel de objeto ganado", "toasts",
    "El cartel con el objeto que te llevas y tu tirada sale junto a las votaciones, no en su sitio de siempre.",
    function() return db().toasts ~= false end)
  commandItem(root, "Volver a la posición del juego", "reset",
    "Las votaciones vuelven a salir abajo en el centro, como sin el addon.")
  root:CreateDivider()
  root:CreateTitle("Ventana de votaciones")
  commandItem(root, "Mostrar u ocultar la ventana", "window",
    "Qué ha elegido cada uno en las votaciones en curso y en las que acaban de terminar.")
  checkItem(root, "Abrirla sola con cada votación", "auto",
    "La ventana aparece cuando empieza una votación y se cierra sola cuando terminan todas.",
    function() return db().window ~= false end)
  root:CreateDivider()
  root:CreateTitle("Diagnóstico")
  commandItem(root, "Estado", "status", "Escribe en el chat si el addon está activo y dónde coloca las cosas.")
  commandItem(root, "Datos de las votaciones", "debug",
    "Escribe en el chat lo que da el juego de las votaciones recientes, para revisar fallos.")
end

function LootRollAnchor_OnAddonCompartmentClick()
  if not db() then return end
  if not (MenuUtil and MenuUtil.CreateContextMenu) then setUnlocked(not ns.unlocked); return end
  -- Next frame, so the addon menu closing after this click does not close ours too.
  C_Timer.After(0, function() MenuUtil.CreateContextMenu(UIParent, buildMenu) end)
end

function LootRollAnchor_OnAddonCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("LootRollAnchor")
  GameTooltip:AddLine("Clic: menú para colocar las votaciones de botín y ver quién ha elegido qué.", 1, 1, 1)
  GameTooltip:Show()
end

function LootRollAnchor_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
