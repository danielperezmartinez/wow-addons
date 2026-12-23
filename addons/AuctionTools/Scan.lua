-- Scan: reads prices from the auction house while its window is open.
--
-- It uses the same search the game's window uses, with an empty text
-- (C_AuctionHouse.SendBrowseQuery), and asks for the next page until there are no more.
-- Each result already carries the lowest price of an item. Requests wait for the game's
-- own limit (IsThrottledMessageSystemReady). The results of the player's own searches are
-- stored too.
--
-- It only reads: it never buys, bids, posts or cancels. If the player searches for
-- something, the update stops and gives way. The bar on the window (StatusBar.lua) tells
-- how it goes; the chat only gets a warning when the window closes before the end.

local _, ns = ...

local AUTO_INTERVAL = 15 * 60 -- seconds between automatic updates of a market
local START_DELAY = 0.5       -- lets the game's window send its own first search
local TICK = 0.2
local TIMEOUT = 10            -- seconds without an answer before asking again
local MAX_RETRIES = 3

local isOpen = false
local market        -- price list of the auction house that is open
local batch = {}    -- lowest prices of the current search (see StoreResults)
local scan          -- update in progress: { step, since, retries, count, ticker }
local sending = false
local problem       -- why the last update of this visit did not finish, if so

local function setStep(step)
  scan.step = step
  scan.since = GetTime()
end

-- reason: why it did not finish; nil when it did.
local function stopScan(reason)
  if not scan then return end
  scan.ticker:Cancel()
  scan = nil
  problem = reason
  ns.RefreshStatusBar()
end

-- step "send" / "more": a request is due; "waitSend" / "waitMore": waiting for its answer.
local function tick()
  if not scan then return end
  if scan.step == "send" or scan.step == "more" then
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
    if scan.step == "send" then
      setStep("waitSend")
      sending = true
      C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
      sending = false
    else
      setStep("waitMore")
      C_AuctionHouse.RequestMoreBrowseResults()
    end
  elseif GetTime() - scan.since > TIMEOUT then
    scan.retries = scan.retries + 1
    if scan.retries > MAX_RETRIES then
      stopScan("la subasta no responde")
    else
      setStep(scan.step == "waitSend" and "send" or "more")
    end
  end
end

local function onResults(results, isNewSearch)
  if not market then return end
  if isNewSearch then batch = {} end
  ns.StoreResults(market, results, batch)
  if not scan then return end
  -- An answer to a search sent before ours (the favourites the window loads on opening).
  if scan.step == "send" then return end
  scan.count = isNewSearch and #results or scan.count + #results
  scan.retries = 0
  if C_AuctionHouse.HasFullBrowseResults() then
    if scan.count > 0 then
      market.lastScan = time()
      market.lastCount = scan.count
      ns.Prune(market)
      stopScan()
    else
      stopScan("la subasta no ha dado resultados")
    end
  else
    setStep("more")
    ns.RefreshStatusBar()
  end
end

function ns.StartScan()
  if not isOpen then ns.p("abre la subasta para actualizar los precios."); return end
  if scan then ns.p("ya se están actualizando los precios."); return end
  scan = { retries = 0, count = 0, ticker = C_Timer.NewTicker(TICK, tick) }
  problem = nil
  setStep("send")
  ns.RefreshStatusBar()
end

function ns.ScanState()
  local lastScan = market and market.lastScan or 0
  return {
    open = isOpen,
    reading = scan ~= nil,
    step = scan and scan.step,
    count = scan and scan.count or 0,
    problem = problem,
    lastScan = lastScan,
    lastCount = market and market.lastCount,
    fresh = time() - lastScan < AUTO_INTERVAL,
  }
end

-- Any search that is not ours comes from the player (or another addon): give way.
local function onForeignSearch()
  if sending or not scan or scan.step == "send" then return end
  stopScan("la interrumpió otra búsqueda")
end

local function onOpen()
  isOpen = true
  market = ns.GetMarket(ns.MarketKey(ns.AuctioneerSide()), true)
  batch = {}
  problem = nil
  -- Next frame: the game may not have created its window yet.
  C_Timer.After(0, function() if isOpen then ns.ShowStatusBar() end end)
  if not ns.db.auto or time() - market.lastScan < AUTO_INTERVAL then return end
  C_Timer.After(START_DELAY, function()
    if isOpen and not scan then ns.StartScan() end
  end)
end

local function onClose()
  if not isOpen then return end -- the game may fire the event twice
  isOpen = false
  if scan then
    stopScan("se cerró la subasta")
    ns.p("la subasta se cerró antes de terminar de leer los precios; los ya leídos quedan guardados.")
  end
  ns.HideStatusBar()
  market = nil
end

function ns.InitScan()
  if not (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery) then return end
  hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", onForeignSearch)
  hooksecurefunc(C_AuctionHouse, "SearchForFavorites", onForeignSearch)
  local frame = CreateFrame("Frame")
  frame:RegisterEvent("AUCTION_HOUSE_SHOW")
  frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
  frame:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  frame:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  frame:RegisterEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  frame:SetScript("OnEvent", function(_, event, added)
    if event == "AUCTION_HOUSE_SHOW" then
      onOpen()
    elseif event == "AUCTION_HOUSE_CLOSED" then
      onClose()
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
      onResults(C_AuctionHouse.GetBrowseResults(), true)
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
      onResults(added, false)
    else
      stopScan("la subasta ha dado un error")
    end
  end)
end
