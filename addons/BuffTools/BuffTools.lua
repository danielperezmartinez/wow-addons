-- BuffTools: a second buff box, with the look of the game's own, where buffs are grouped by
-- category and keep their order. The player can choose some buffs to show faded when missing,
-- by default only while somebody in the group could give them.
--
-- It only shows: it never reads an aura in combat, casts, warns or decides anything. The game's
-- own buff box is left as it is.
--
-- Files: Theme.lua (look of the windows), Data.lua (spells, generated), Roster.lua (who can
-- give what), Box.lua (the box), Options.lua (window), this file (saved options, events,
-- placing, commands, menu).
-- Saved: BuffToolsDB (position and size) and BuffToolsCharDB (chosen buffs, per character).
-- Code in English; texts the player reads in Spanish.

local ADDON_NAME, ns = ...
local T, Box = ns.Theme, ns.Box

local function p(msg) print("|cff66ccffBuffTools|r " .. tostring(msg)) end
ns.p = p

local SCALES = { 0.8, 1, 1.2, 1.4, 1.6 }
local PER_ROW = { 6, 8, 10, 12, 16 }
local DEFAULT_POS = { "TOPRIGHT", "TOPRIGHT", -230, -190 } -- under the game's own box

------------------------------------------------------------------------------------------
-- Placing
------------------------------------------------------------------------------------------

local root = Box.root
local unlocked = false

local sample = CreateFrame("Frame", nil, root, "BackdropTemplate")
sample:SetAllPoints(root)
sample:SetFrameStrata("DIALOG")
T.Panel(sample)
sample:SetBackdropColor(1, 1, 1, 0.8)
sample:Hide()
for i, text in ipairs({ "Curas y escudos", "Bufos de grupo", "Tus bufos", "Todo lo demás" }) do
  local line = sample:CreateFontString(nil, "OVERLAY")
  T.SetFont(line, "text", T.size.text)
  T.SetColor(line, T.color.gold)
  line:SetPoint("TOPRIGHT", -10, -(i - 1) * Box.STEP_Y - 12)
  line:SetText(text)
end
local hint = sample:CreateFontString(nil, "OVERLAY")
T.SetFont(hint, "text", T.size.small)
T.SetColor(hint, T.color.textMuted)
hint:SetPoint("BOTTOM", 0, 5)
hint:SetText("Arrastra. Clic derecho: bloquear.")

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
  unlocked = on
  if not on then root:StopMovingOrSizing() end
  sample:SetShown(on)
  p(on and "arrastra la caja a su sitio; clic derecho o /bufos mover para bloquearla." or "caja bloqueada.")
end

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
    ns.db.scale = ns.db.scale or 1
    ns.db.perRow = ns.db.perRow or 8
    ns.charDB.missing = ns.charDB.missing or {}
    ns.charDB.always = ns.charDB.always or {}
    applyPosition()
    -- Everything that can change who gives a buff, or that ends a time of secret auras.
    for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "SPELLS_CHANGED",
      "PLAYER_LEVEL_UP", "UNIT_CONNECTION", "PLAYER_REGEN_ENABLED", "ADDON_RESTRICTION_STATE_CHANGED" }) do
      pcall(self.RegisterEvent, self, name)
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    Box.ApplyLook()
    Box.Apply()
    if Box.lastError then p("la caja no se ha podido crear; escribe /bufos estado y copia lo que salga.") end
  else
    Box.Schedule()
  end
end)

------------------------------------------------------------------------------------------
-- Slash command
------------------------------------------------------------------------------------------

local function reset()
  ns.db.pos, ns.db.scale, ns.db.perRow = nil, 1, 8
  applyPosition()
  Box.ApplyLook()
  p("posición y tamaño de fábrica.")
end

local function printStatus()
  local version, build, _, interface = GetBuildInfo()
  p(("client %s.%s / %s"):format(tostring(version), tostring(build), tostring(interface)))
  p(Box.Status())
  p("last error: " .. (Box.lastError or "none"))
end

local COMMANDS = {
  [""] = function() ns.ToggleOptions() end,
  mover = function() setUnlocked(not unlocked) end,
  reset = reset,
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
    p("/bufos: elegir bufos | mover: colocar o bloquear la caja | reset: posición y tamaño de fábrica | estado: diagnóstico")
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

local function choices(parent, text, values, key, format)
  local submenu = parent:CreateButton(text)
  for _, value in ipairs(values) do
    submenu:CreateRadio(format(value),
      function() return ns.db[key] == value end,
      function()
        ns.db[key] = value
        Box.ApplyLook()
      end)
  end
end

local function buildMenu(_, menu)
  menu:CreateTitle("BuffTools")
  commandItem(menu, "Elegir bufos apagados", "",
    "Qué bufos quieres ver apagados cuando te faltan, y si solo cuando alguien te los puede dar.")
  menu:CreateDivider()
  menu:CreateTitle("Caja")
  commandItem(menu, unlocked and "Bloquear la caja" or "Mover la caja", "mover",
    "Muestra un recuadro para arrastrar la caja a donde quieras, o lo bloquea.")
  choices(menu, "Tamaño", SCALES, "scale", function(v) return ("%d %%"):format(v * 100 + 0.5) end)
  choices(menu, "Iconos por fila en «Todo lo demás»", PER_ROW, "perRow", tostring)
  commandItem(menu, "Posición y tamaño de fábrica", "reset", "Devuelve la caja a su sitio inicial.")
  menu:CreateDivider()
  menu:CreateTitle("Diagnóstico")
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
  GameTooltip:AddLine("Clic: elegir bufos, mover la caja y cambiar su tamaño.", 1, 1, 1)
  GameTooltip:Show()
end

function BuffTools_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
