-- Tooltip: adds the auction price to item tooltips, with how long ago it was seen.
-- Items with no known price get no line.

local _, ns = ...

local function ageText(seen)
  local minutes = math.max(0, math.floor((time() - seen) / 60))
  if minutes < 60 then return ("hace %d min"):format(minutes) end
  if minutes < 24 * 60 then return ("hace %d h"):format(math.floor(minutes / 60)) end
  return ("hace %d d"):format(math.floor(minutes / (24 * 60)))
end

local function isSecret(value)
  return issecretvalue and issecretvalue(value)
end

-- Random suffix ("of the Bear"): 7th field after "item" in the link.
local function suffixOf(tooltip)
  if not (TooltipUtil and TooltipUtil.GetDisplayedItem) then return 0 end
  local _, link = TooltipUtil.GetDisplayedItem(tooltip)
  if not link or isSecret(link) then return 0 end
  return tonumber(link:match("item:%-?%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")) or 0
end

local function addLine(tooltip, label, side, itemID, suffix)
  local market = side and ns.GetMarket(ns.MarketKey(side))
  if not market then return end
  local price, seen, exact = ns.GetPrice(market, itemID, suffix)
  if not price then return end
  tooltip:AddDoubleLine(
    ("%s |cff808080(%s)|r"):format(label, ageText(seen)),
    (exact and "" or "desde ") .. GetMoneyString(price, true),
    0.4, 0.8, 1, 1, 1, 1)
end

local function onItemTooltip(tooltip, data)
  if not ns.db or not data or tooltip:IsForbidden() or not tooltip.AddDoubleLine then return end
  local itemID = data.id
  if isSecret(itemID) or not itemID then return end
  local suffix = suffixOf(tooltip)
  addLine(tooltip, "Subasta", ns.PlayerSide(), itemID, suffix)
  addLine(tooltip, "Subasta neutral", "Neutral", itemID, suffix)
end

function ns.InitTooltip()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onItemTooltip)
  end
end
