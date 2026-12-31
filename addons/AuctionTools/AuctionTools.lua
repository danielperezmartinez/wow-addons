-- AuctionTools: auction house helpers: the auction price in item tooltips, and a window to
-- look prices up from anywhere.
--
-- Files: Theme.lua (look), Prices.lua (saved price list), Names.lua (item names), Scan.lua (reads prices while the
-- auction house is open), StatusBar.lua (how the reading goes), Tooltip.lua (the tooltip
-- line), Window.lua and Bindings.xml (the window and its key), this file (start-up, commands, menu).
-- It only shows information: it never buys, bids, posts or cancels.
-- Code in English; texts the player reads in Spanish.

local ADDON_NAME, ns = ...

function ns.p(msg) print("|cff66ccffAuctionTools|r " .. tostring(msg)) end
local p = ns.p

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON_NAME then return end
  self:UnregisterEvent("ADDON_LOADED")
  ns.InitDB()
  ns.InitScan()
  ns.InitTooltip()
  ns.InitNames()
end)

local function printStatus()
  local s = ns.ScanState()
  p(("actualizar al abrir la subasta: %s · subasta abierta: %s · en curso: %s"):format(
    ns.db.auto and "sí" or "no", s.open and ("sí (%s)"):format(ns.AuctioneerSide() or "?") or "no",
    s.reading and ("%s, %d resultados"):format(s.step, s.count) or "no"))
  local any = false
  for key, market in pairs(ns.db.markets) do
    any = true
    local items = 0
    for _ in pairs(market.price) do items = items + 1 end
    p(("%s: %d precios, última actualización completa %s"):format(key, items,
      market.lastScan > 0 and date("%Y-%m-%d %H:%M", market.lastScan) or "nunca"))
  end
  if not any then p("todavía no hay precios: visita a un subastador.") end
  local version, build, _, interface = GetBuildInfo()
  p(("cliente %s %s / %s"):format(tostring(version), tostring(build), tostring(interface)))
end

SLASH_AUCTIONTOOLS1 = "/auctiontools"
SLASH_AUCTIONTOOLS2 = "/subasta"
SlashCmdList.AUCTIONTOOLS = function(msg)
  if not ns.db then return end
  local cmd = (msg or ""):lower():match("^%s*(%S*)")
  if cmd == "window" then
    ns.ToggleWindow()
  elseif cmd == "scan" then
    ns.StartScan()
  elseif cmd == "auto" then
    ns.db.auto = not ns.db.auto
    p(ns.db.auto and "los precios se actualizan al abrir la subasta."
      or "los precios solo se actualizan con /subasta scan y con tus búsquedas.")
  elseif cmd == "status" then
    printStatus()
  else
    p("/subasta window: consultar precios | scan: actualizar precios (con la subasta abierta) | auto: actualizar al abrirla, sí/no | status: estado")
  end
end

------------------------------------------------------------------------------------------
-- Command menu (addon menu by the minimap). Each item runs its slash command.
------------------------------------------------------------------------------------------

local function run(cmd) SlashCmdList.AUCTIONTOOLS(cmd) end

local function withTooltip(item, text, tip, cmd)
  item:SetTooltip(function(tooltip)
    tooltip:SetText(text)
    tooltip:AddLine(tip, 1, 1, 1, true)
    tooltip:AddLine("/subasta " .. cmd, 0.4, 0.8, 1)
  end)
end

local function buildMenu(_, root)
  root:CreateTitle("AuctionTools")
  local text = "Consultar precios"
  withTooltip(root:CreateButton(text, function() run("window") end), text,
    "Abre la ventana para buscar el precio de un objeto desde cualquier sitio.", "window")
  root:CreateDivider()
  text = "Actualizar precios ahora"
  withTooltip(root:CreateButton(text, function() run("scan") end), text,
    "Lee los precios de la subasta. Hay que tenerla abierta.", "scan")
  text = "Actualizar al abrir la subasta"
  withTooltip(root:CreateCheckbox(text, function() return ns.db.auto end, function() run("auto") end), text,
    "Lee los precios al visitar a un subastador, como mucho cada 15 minutos.", "auto")
  root:CreateDivider()
  text = "Estado"
  withTooltip(root:CreateButton(text, function() run("status") end), text,
    "Escribe en el chat cuántos precios hay y de cuándo son.", "status")
end

function AuctionTools_OnAddonCompartmentClick()
  if not ns.db then return end
  if not (MenuUtil and MenuUtil.CreateContextMenu) then printStatus(); return end
  -- Next frame, so the addon menu closing after this click does not close ours too.
  C_Timer.After(0, function() MenuUtil.CreateContextMenu(UIParent, buildMenu) end)
end

function AuctionTools_OnAddonCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("AuctionTools")
  GameTooltip:AddLine("Clic: menú para consultar y actualizar los precios de la subasta.", 1, 1, 1)
  GameTooltip:Show()
end

function AuctionTools_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
