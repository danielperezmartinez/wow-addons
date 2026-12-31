-- Names: the name and quality of every item with a saved price, so that the window
-- (Window.lua) can search by name. Auction results only carry the item number.
--
-- The game gives the name at once if it already has the item at hand; if not, it has to be
-- requested and arrives later. Requests go out a few at a time and stop during combat.
-- What has been learnt is saved (see Prices.lua), so each item is requested only once.

local _, ns = ...

local TICK = 0.2
local PER_TICK = 10
local START_DELAY = 10  -- seconds after logging in
local RETRY = 5         -- seconds without an answer before asking again
local MAX_TRIES = 3

local queue, head, tail = {}, 1, 0 -- item numbers, in order of request
local waiting = {}         -- itemID -> { tries, notBefore } while its name is unknown
local gaveUp = {}          -- itemID -> true: no name this session
local ticker
local frame = CreateFrame("Frame")

local function push(itemID)
  tail = tail + 1
  queue[tail] = itemID
end

local function learn(itemID)
  local name = C_Item.GetItemNameByID(itemID)
  if not name or name == "" then return false end
  ns.db.names[itemID] = name
  ns.db.quality[itemID] = C_Item.GetItemQualityByID(itemID)
  waiting[itemID] = nil
  ns.PricesChanged()
  return true
end

local function giveUp(itemID)
  waiting[itemID] = nil
  gaveUp[itemID] = true
  ns.PricesChanged()
end

local function stop()
  ticker:Cancel()
  ticker = nil
  queue, head, tail = {}, 1, 0
  frame:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
end

local function tick()
  if InCombatLockdown() then return end
  for _ = 1, PER_TICK do
    local itemID = queue[head]
    if not itemID then stop(); return end
    local state = waiting[itemID]
    if state and state.notBefore > GetTime() then return end -- the rest are later still
    queue[head] = nil
    head = head + 1
    if state and not learn(itemID) then
      if state.tries >= MAX_TRIES then
        giveUp(itemID)
      else
        state.tries = state.tries + 1
        state.notBefore = GetTime() + RETRY
        push(itemID)
        C_Item.RequestLoadItemDataByID(itemID)
      end
    end
  end
end

frame:SetScript("OnEvent", function(_, _, itemID, success)
  if not waiting[itemID] then return end -- requested by the game or another addon
  if success then learn(itemID) else giveUp(itemID) end
end)

function ns.QueueName(itemID)
  if ns.db.names[itemID] or waiting[itemID] or gaveUp[itemID] then return end
  waiting[itemID] = { tries = 0, notBefore = 0 }
  push(itemID)
  if not ticker then
    frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    ticker = C_Timer.NewTicker(TICK, tick)
  end
end

-- True while the name may still arrive.
function ns.IsNamePending(itemID) return not ns.db.names[itemID] and not gaveUp[itemID] end

-- Prices saved by earlier versions have no name yet.
function ns.InitNames()
  C_Timer.After(START_DELAY, function()
    for _, market in pairs(ns.db.markets) do
      for key in pairs(market.price) do
        if type(key) == "number" then ns.QueueName(key) end
      end
    end
  end)
end
