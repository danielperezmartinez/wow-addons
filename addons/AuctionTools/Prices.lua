-- Prices: the saved price list, one per market.
--
-- A market is realm + faction, or realm + "Neutral" for the goblin auction houses, which
-- have their own auctions. For each item only the lowest unit price last seen and when it
-- was seen are kept; nothing about sellers or other players.
--
-- AuctionToolsDB = {
--   format = 1,
--   auto = true,                      -- update when the auction house opens
--   markets = { ["<realm>|<side>"] = {
--     lastScan = <time()>,            -- last complete update
--     lastCount = <number>,           -- results in that update (progress estimate)
--     price = { [key] = copper },     -- key: itemID, or "itemID:suffix" for items with a
--     seen  = { [key] = <time()> },   --   random suffix ("of the Bear"); the plain itemID
--   } },                              --   then holds the cheapest of its variants
--   locale = "esES",                  -- language of the names; they are dropped if it changes
--   names = { [itemID] = <name> },    -- of the items with a price (Names.lua)
--   quality = { [itemID] = <0-8> },
--   window = { side = "Neutral" or nil, pos = { point, relPoint, x, y } }, -- Window.lua
-- }

local _, ns = ...

local FORMAT = 1
local MAX_AGE = 30 * 24 * 60 * 60 -- prices not seen for this long are dropped

-- Forgets the names of items that no longer have a price in any market.
local function pruneNames(db)
  local used = {}
  for _, market in pairs(db.markets) do
    for key in pairs(market.price) do used[key] = true end
  end
  for itemID in pairs(db.names) do
    if not used[itemID] then
      db.names[itemID] = nil
      db.quality[itemID] = nil
    end
  end
end

function ns.InitDB()
  local db = AuctionToolsDB
  if type(db) ~= "table" or db.format ~= FORMAT then db = { format = FORMAT, auto = true } end
  db.markets = db.markets or {}
  db.window = db.window or {}
  if db.locale ~= GetLocale() or not db.names or not db.quality then
    db.locale, db.names, db.quality = GetLocale(), {}, {}
  end
  pruneNames(db)
  AuctionToolsDB = db
  ns.db = db
end

-- side: "Alliance", "Horde" or "Neutral".
function ns.MarketKey(side)
  return (GetRealmName() or "?") .. "|" .. (side or "Neutral")
end

function ns.PlayerSide()
  return (UnitFactionGroup("player"))
end

-- The market of the auctioneer being talked to. Goblin auctioneers belong to neither
-- faction.
function ns.AuctioneerSide()
  if not UnitExists("npc") then return ns.PlayerSide() end
  local side = UnitFactionGroup("npc")
  if side == "Alliance" or side == "Horde" then return side end
  return "Neutral"
end

function ns.GetMarket(key, create)
  local market = ns.db.markets[key]
  if not market and create then
    market = { lastScan = 0, price = {}, seen = {} }
    ns.db.markets[key] = market
  end
  return market
end

-- Stores one page of browse results. "batch" is a table shared by all the pages of one
-- search: within a search the lowest price of a key wins, and a new search replaces the
-- old price.
function ns.StoreResults(market, results, batch)
  local now = time()
  local function store(key, price)
    if batch[key] and batch[key] <= price then return end
    batch[key] = price
    market.price[key] = price
    market.seen[key] = now
  end
  for _, result in ipairs(results) do
    local itemKey, price = result.itemKey, result.minPrice
    -- Battle pets share one itemID for every species, so they have no single price.
    if itemKey and price and price > 0 and (itemKey.battlePetSpeciesID or 0) == 0 then
      store(itemKey.itemID, price)
      ns.QueueName(itemKey.itemID)
      local suffix = itemKey.itemSuffix or 0
      if suffix ~= 0 then store(itemKey.itemID .. ":" .. suffix, price) end
    end
  end
  ns.PricesChanged()
end

function ns.Thousands(n)
  local text = tostring(n)
  if n < 10000 then return text end -- Spanish style: no separator with four digits
  return (text:reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", ""))
end

function ns.AgeText(seen)
  local minutes = math.max(0, math.floor((time() - seen) / 60))
  if minutes < 1 then return "hace un momento" end
  if minutes < 60 then return ("hace %d min"):format(minutes) end
  if minutes < 24 * 60 then return ("hace %d h"):format(math.floor(minutes / 60)) end
  return ("hace %d d"):format(math.floor(minutes / (24 * 60)))
end

function ns.Prune(market)
  local limit = time() - MAX_AGE
  for key, seen in pairs(market.seen) do
    if seen < limit then
      market.seen[key] = nil
      market.price[key] = nil
    end
  end
end

-- Returns price, time seen, exact. "exact" is false when the item has a random suffix with
-- no price of its own and the price is that of its cheapest variant.
function ns.GetPrice(market, itemID, suffix)
  if suffix and suffix ~= 0 then
    local key = itemID .. ":" .. suffix
    if market.price[key] then return market.price[key], market.seen[key], true end
    return market.price[itemID], market.seen[itemID], false
  end
  return market.price[itemID], market.seen[itemID], true
end
