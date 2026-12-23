-- StatusBar: a small bar on top of the auction house window that tells whether the prices
-- have been read. It hangs from the game's window, so it shows, hides and moves with it.

local _, ns = ...
local T = ns.Theme

local WIDTH, HEIGHT, PAD = 470, 32, 6
local BUTTON_WIDTH = 110
local REFRESH = 20 -- seconds between updates of the "x min ago" text

local panel, bar, button, ticker

local function thousands(n)
  local text = tostring(n)
  if n < 10000 then return text end -- Spanish style: no separator with four digits
  return (text:reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", ""))
end

local function create()
  local window = AuctionHouseFrame
  panel = T.Panel(window or UIParent)
  panel:SetSize(WIDTH, HEIGHT)
  if window then
    panel:SetPoint("BOTTOMRIGHT", window, "TOPRIGHT", 0, 2)
  else -- another addon may replace the game's window
    panel:SetPoint("TOP", UIParent, "TOP", 0, -8)
  end
  panel:EnableMouse(true)

  button = T.Button(panel, function() ns.StartScan() end)
  button:SetSize(BUTTON_WIDTH, HEIGHT - 2 * PAD)
  button:SetPoint("RIGHT", -PAD, 0)

  bar = T.Bar(panel)
  bar:SetPoint("TOPLEFT", PAD, -PAD)
  bar:SetPoint("BOTTOMLEFT", PAD, PAD)
end

-- buttonLabel: nil hides the button and lets the bar take its room.
local function show(text, value, fill, buttonLabel)
  bar:Set(text, value, fill)
  bar:SetWidth(WIDTH - 2 * PAD - (buttonLabel and BUTTON_WIDTH + PAD or 0))
  button:SetShown(buttonLabel ~= nil)
  if buttonLabel then button:SetLabel(buttonLabel) end
end

function ns.RefreshStatusBar()
  if not panel then return end
  local s = ns.ScanState()
  if not s.open then return end
  if s.reading then
    -- The game does not tell how many items there are: the last complete read is the
    -- estimate, and the bar is never full before the end.
    local value = s.lastCount and math.min(s.count / s.lastCount, 0.97) or 0
    show(("Leyendo precios… %s objetos"):format(thousands(s.count)), value, "progress")
  elseif s.problem then
    show("Lectura incompleta: " .. s.problem, 1, "warn", "Leer de nuevo")
  elseif s.lastScan == 0 then
    show("Precios sin leer", 0, "warn", "Leer precios")
  elseif s.fresh then
    local count = s.lastCount and (thousands(s.lastCount) .. " objetos, ") or ""
    show(("Precios al día (%s%s)"):format(count, ns.AgeText(s.lastScan)), 1, "good")
  else
    show(("Precios leídos %s"):format(ns.AgeText(s.lastScan)), 1, "warn", "Leer de nuevo")
  end
end

function ns.ShowStatusBar()
  if not panel then create() end
  panel:Show()
  ns.RefreshStatusBar()
  if not ticker then ticker = C_Timer.NewTicker(REFRESH, ns.RefreshStatusBar) end
end

function ns.HideStatusBar()
  if ticker then ticker:Cancel(); ticker = nil end
  if panel then panel:Hide() end
end
