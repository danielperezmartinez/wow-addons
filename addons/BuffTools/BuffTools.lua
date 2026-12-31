-- BuffTools: a second buff box, with the look of the game's own, where buffs are grouped by
-- category and keep their order. The player can choose some buffs to show faded when missing,
-- by default only while somebody in the group could give them.
--
-- It only shows: it never reads an aura in combat, casts, warns or decides anything. The game's
-- own buff box can be hidden, and comes back by itself in Edit Mode or if ours fails.
--
-- Files: Theme.lua (look of the windows), Data.lua (spells, generated), Roster.lua (who can
-- give what), Strip.lua (the player's own line), Box.lua (the box), Options.lua (settings window), this file (saved options, events,
-- placing, commands, menu).
-- Saved: BuffToolsDB (position, size, direction, game's box hidden) and BuffToolsCharDB (chosen
-- buffs, per character).
-- Code in English; texts the player reads in Spanish.

local ADDON_NAME, ns = ...
local T, Box = ns.Theme, ns.Box

local function p(msg) print("|cff66ccffBuffTools|r " .. tostring(msg)) end
ns.p = p

-- As the game's own box comes: rows that go left and down.
local DEFAULTS = { scale = 1, perRow = 8, vertical = false, right = false, up = false,
  hideOriginal = false }
local DEFAULT_POS = { "TOPRIGHT", "TOPRIGHT", -230, -190 } -- under the game's own box

------------------------------------------------------------------------------------------
-- Placing
------------------------------------------------------------------------------------------

local root = Box.root
ns.unlocked = false

local sample = CreateFrame("Frame", nil, root, "BackdropTemplate")
sample:SetAllPoints(root)
sample:SetFrameStrata("DIALOG")
T.Panel(sample)
sample:SetBackdropColor(1, 1, 1, 0.8)
sample:Hide()
local lineNames = {}
for i, text in ipairs({ "Tu franja", "Curas y escudos", "Bufos de grupo", "Tus bufos", "Todo lo demás" }) do
  local name = sample:CreateFontString(nil, "OVERLAY")
  T.SetFont(name, "text", T.size.small)
  T.SetColor(name, T.color.gold)
  name:SetText(text)
  lineNames[i] = name
end
local hint = sample:CreateFontString(nil, "OVERLAY")
T.SetFont(hint, "text", T.size.small)
T.SetColor(hint, T.color.textMuted)
hint:SetPoint("TOP", sample, "BOTTOM", 0, -4)
hint:SetText("Arrastra. Clic derecho: bloquear.")

-- Writes the name of each line where its first icon goes.
local function updateSample()
  local g = Box.Geometry(ns.db, #ns.Strip.Entries() > 0)
  lineNames[1]:SetShown(g.first == 1)
  for i, name in ipairs(lineNames) do
    local x, y = Box.Offset(g, i - 2 + g.first, 0)
    name:ClearAllPoints()
    name:SetPoint(g.corner, sample, g.corner, x + (g.right and 6 or -6), y + (g.up and 12 or -12))
    name:SetWidth(g.vertical and g.stepX - 8 or g.perRow * g.stepX - 12)
    name:SetJustifyH(g.right and "LEFT" or "RIGHT")
  end
end

------------------------------------------------------------------------------------------
-- The game's own box
------------------------------------------------------------------------------------------

-- It is hung from a hidden frame of ours, so it goes on working as always, only unseen. In
-- Edit Mode it goes back to its place, to be able to select it.
local cellar = CreateFrame("Frame", nil, UIParent)
cellar:Hide()
local stored = false

local function updateOriginal()
  local editing = EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive()
  local hide = ns.db.hideOriginal and Box.Works() and not editing or false
  if hide == stored or not BuffFrame then return end
  if InCombatLockdown() and BuffFrame:IsProtected() then return end -- tried again after the fight
  local strata, level = BuffFrame:GetFrameStrata(), BuffFrame:GetFrameLevel()
  BuffFrame:SetParent(hide and cellar or UIParent)
  BuffFrame:SetFrameStrata(strata)
  BuffFrame:SetFrameLevel(level)
  stored = hide
end

-- After a change of the options of the box.
function ns.ApplyOptions()
  root:SetScale(ns.db.scale)
  updateSample()
  Box.Apply()
  updateOriginal()
end

local function applyPosition()
  local pos = ns.db.pos or DEFAULT_POS
  root:ClearAllPoints()
  root:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
end

local function savePosition()
  local point, _, relPoint, x, y = root:GetPoint(1)
  if point then ns.db.pos = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) } end
end

local function setUnlocked(on)
  ns.unlocked = on
  if not on then root:StopMovingOrSizing() end
  sample:SetShown(on)
  ns.RefreshOptions()
  p(on and "arrastra la caja a su sitio; clic derecho o /bufos mover para bloquearla." or "caja bloqueada.")
end

ns.SetUnlocked = setUnlocked

sample:EnableMouse(true)
sample:RegisterForDrag("LeftButton")
sample:SetScript("OnDragStart", function() root:StartMoving() end)
sample:SetScript("OnDragStop", function()
  root:StopMovingOrSizing()
  savePosition()
end)
sample:SetScript("OnMouseUp", function(_, button)
  if button == "RightButton" then setUnlocked(false) end
end)

------------------------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON_NAME then return end
    self:UnregisterEvent("ADDON_LOADED")
    BuffToolsDB = BuffToolsDB or {}
    BuffToolsCharDB = BuffToolsCharDB or {}
    ns.db, ns.charDB = BuffToolsDB, BuffToolsCharDB
    for key, value in pairs(DEFAULTS) do
      if ns.db[key] == nil then ns.db[key] = value end
    end
    ns.charDB.missing = ns.charDB.missing or {}
    ns.charDB.always = ns.charDB.always or {}
    ns.Strip.Load()
    applyPosition()
    EventRegistry:RegisterCallback("EditMode.Enter", updateOriginal, ADDON_NAME)
    EventRegistry:RegisterCallback("EditMode.Exit", updateOriginal, ADDON_NAME)
    -- Everything that can change who gives a buff, or that ends a time of secret auras.
    for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "SPELLS_CHANGED",
      "PLAYER_LEVEL_UP", "UNIT_CONNECTION", "PLAYER_REGEN_ENABLED", "ADDON_RESTRICTION_STATE_CHANGED" }) do
      pcall(self.RegisterEvent, self, name)
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    ns.ApplyOptions()
    if Box.lastError then p("la caja no se ha podido crear; escribe /bufos estado y copia lo que salga.") end
  else
    Box.Schedule()
    updateOriginal()
  end
end)

------------------------------------------------------------------------------------------
-- Slash command
------------------------------------------------------------------------------------------

function ns.ResetBox()
  ns.db.pos = nil
  for key, value in pairs(DEFAULTS) do ns.db[key] = value end
  applyPosition()
  ns.ApplyOptions()
  ns.RefreshOptions()
  p("posición, tamaño y dirección de fábrica, y la caja del juego a la vista.")
end

local function printStatus()
  local version, build, _, interface = GetBuildInfo()
  p(("client %s.%s / %s"):format(tostring(version), tostring(build), tostring(interface)))
  p(Box.Status())
  p("last error: " .. (Box.lastError or "none"))
end

local COMMANDS = {
  [""] = function() ns.ToggleOptions() end,
  mover = function() setUnlocked(not ns.unlocked) end,
  reset = ns.ResetBox,
  estado = printStatus,
}

SLASH_BUFFTOOLS1 = "/bufos"
SLASH_BUFFTOOLS2 = "/bufftools"
SlashCmdList.BUFFTOOLS = function(msg)
  if not ns.db then return end
  local command = COMMANDS[(msg or ""):match("^%s*(%S*)"):lower()]
  if command then
    command()
  else
    p("/bufos: configuración | mover: colocar o bloquear la caja | reset: caja de fábrica | estado: diagnóstico")
  end
end

------------------------------------------------------------------------------------------
-- Command menu (addon menu by the minimap)
------------------------------------------------------------------------------------------

local function commandItem(parent, text, command, tip)
  local button = parent:CreateButton(text, function() SlashCmdList.BUFFTOOLS(command) end)
  button:SetTooltip(function(tooltip)
    tooltip:SetText(text)
    tooltip:AddLine(tip, 1, 1, 1, true)
    tooltip:AddLine(strtrim("/bufos " .. command), 0.4, 0.8, 1)
  end)
end

local function buildMenu(_, menu)
  menu:CreateTitle("BuffTools")
  commandItem(menu, "Configuración", "", "Abre la ventana con todas las opciones.")
  commandItem(menu, ns.unlocked and "Bloquear la caja" or "Mover la caja", "mover",
    "Muestra un recuadro para arrastrar la caja a donde quieras, o lo bloquea.")
  menu:CreateDivider()
  commandItem(menu, "Estado", "estado", "Escribe en el chat si la caja funciona y el último error, si lo hay.")
end

function BuffTools_OnAddonCompartmentClick()
  if not ns.db then return end
  -- Next frame, so the addon menu closing after this click does not close ours too.
  C_Timer.After(0, function() MenuUtil.CreateContextMenu(UIParent, buildMenu) end)
end

function BuffTools_OnAddonCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("BuffTools")
  GameTooltip:AddLine("Clic: configuración y mover la caja.", 1, 1, 1)
  GameTooltip:Show()
end

function BuffTools_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
