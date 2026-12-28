-- Plan: a list of things to do with each character's materials (collect from the mail, send
-- to another own character, sell, turn in a quest), prepared outside the game and pasted as
-- text (PlanPaste.lua). Window.lua shows it, with what is already done.
--
-- It only shows and keeps count: it never attaches items, fills in a mail or acts for the
-- player. The text is read line by line and never run as code.
--
-- Text, one order or item per line (blank lines and extra spaces are ignored):
--   rosterplan 1
--   from <full name> <epoch>     whose orders follow; epoch is that character's seen.bags in
--                                the data the plan was made from
--   collect                      then lines "<itemID> <count>"
--   send <full name>             then lines "<itemID> <count>"
--   sell                         then lines "<itemID> <count>"
--   quest                        then lines "<questID>"
--   note <text>                  only shown
--   + <text>                     goes on with the note above (the text has short lines, so that
--                                no program it is copied through breaks them)
--   end <n>                      number of lines between the first one and this one
--
-- Saved apart from RosterReportDB, whose format and export do not change:
--   RosterReportPlan = { v = 1,
--     plan = { pasted = epoch, chars = { ["First Surname"] = { task, ... } } },
--     log = { { t = epoch, from = key, to = key, items = { [itemID] = count } }, ... } }
-- A task is { kind, item, count, to, sent, at, quest, name, text, done, mark }: sent and at,
-- how many were mailed and when; done, seen as collected; mark, what the player ticked
-- (true) or unticked (false) by hand, over what was detected.
-- The log holds the items mailed between own characters, also with no plan, so that what
-- was sent between copying the data and pasting the plan is counted.

local _, ns = ...

local VERSION = 1
local LOG_DAYS, LOG_MAX = 30, 200
local NOTE_MAX = 1000       -- bytes
local ITEM_KINDS = { collect = true, send = true, sell = true }

local saved
local collectedNow = {}     -- tasks seen as collected during this visit to the mailbox

local function trimLog()
  local log, oldest = saved.log, time() - LOG_DAYS * 86400
  while #log > 0 and (#log > LOG_MAX or (log[1].t or 0) < oldest) do table.remove(log, 1) end
end

function ns.InitPlan()
  if type(RosterReportPlan) ~= "table" then RosterReportPlan = {} end
  saved = RosterReportPlan
  saved.v = VERSION
  if type(saved.log) ~= "table" then saved.log = {} end
  if type(saved.plan) ~= "table" or type(saved.plan.chars) ~= "table" then saved.plan = nil end
  trimLog()
end

function ns.GetPlan() return saved and saved.plan end

------------------------------------------------------------------------------------------
-- Reading the text
------------------------------------------------------------------------------------------

local function cleanLines(text)
  text = text:gsub("\239\187\191", ""):gsub("\226\128\139", ""):gsub("\194\160", " "):gsub("\r", "\n")
  local lines = {}
  for line in text:gmatch("[^\n]+") do
    line = line:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if line ~= "" then lines[#lines + 1] = line end
  end
  return lines
end

local function questName(db, id)
  for _, c in pairs(db.chars) do
    local quest = c.quests and c.quests[id]
    if quest and quest.title then return quest.title end
  end
end

-- What was mailed after the data of the plan was copied.
local function countSent(from, task, since)
  for _, entry in ipairs(saved.log) do
    local n = entry.t > since and entry.from == from and entry.to == task.to and entry.items[task.item]
    if n then task.sent, task.at = task.sent + n, entry.t end
  end
end

-- Returns the plan and { chars, tasks, sent, unknown } (how many of each), or nil and what
-- is wrong. Nothing is saved until ns.UsePlan.
function ns.ParsePlan(text)
  local db = ns.GetData()
  local lines = cleanLines(text)
  if #lines == 0 then return nil, "" end
  if lines[1] ~= "rosterplan " .. VERSION then
    if lines[1]:match("^rosterplan %d+$") then
      return nil, "Este reparto es de otra versión. Actualiza RosterReport o pide el reparto otra vez."
    end
    return nil, "Esto no es un reparto: la primera línea tiene que ser «rosterplan 1»."
  end

  local plan = { pasted = time(), chars = {} }
  local info = { chars = 0, tasks = 0, sent = 0, unknown = 0 }
  local since, known, unknown = {}, {}, {}
  local from, kind, to, ended
  local function wrong(i, why)
    return nil, ("Línea %d («%s»): %s"):format(i, lines[i]:gsub("|", ""):sub(1, 60), why)
  end

  for i = 2, #lines do
    local line = lines[i]
    local word, rest = line:match("^(%S+) ?(.*)$")
    if word == "end" then
      if tonumber(rest) ~= i - 2 then
        return nil, "El texto no está entero. Cópialo otra vez desde «rosterplan» hasta «end»."
      end
      ended = true
      break
    elseif word == "from" then
      local name, epoch = rest:match("^(.+) (%d+)$")
      if not name then return wrong(i, "falta el nombre o la fecha.") end
      if not db.chars[name] then return wrong(i, "no conozco a ese personaje.") end
      from, kind = name, nil
      since[name] = tonumber(epoch)
      if not plan.chars[name] then
        plan.chars[name] = {}
        known[name] = {}
        info.chars = info.chars + 1
      end
    elseif not from then
      return wrong(i, "antes tiene que ir una línea «from».")
    elseif word == "send" then
      if not db.chars[rest] then return wrong(i, "no conozco a ese personaje.") end
      if rest == from then return wrong(i, "es el mismo personaje que lo envía.") end
      kind, to = word, rest
    elseif word == "note" then
      local note = rest:gsub("|", "")
      if note == "" then return wrong(i, "la nota está vacía.") end
      if #note > NOTE_MAX then return wrong(i, "la nota es demasiado larga.") end
      table.insert(plan.chars[from], { kind = "note", text = note })
    elseif word == "+" then
      local tasks = plan.chars[from]
      local last = tasks[#tasks]
      if not (last and last.kind == "note" and lines[i - 1]:match("^[n+]")) then
        return wrong(i, "no sigue a ninguna nota.")
      end
      last.text = last.text .. " " .. rest:gsub("|", "")
      if #last.text > NOTE_MAX then return wrong(i, "la nota es demasiado larga.") end
    elseif (word == "collect" or word == "sell" or word == "quest") and rest == "" then
      kind, to = word, nil
    else
      local id, count = line:match("^(%d+) ?(%d*)$")
      id, count = tonumber(id), tonumber(count)
      if not id or id <= 0 or id > 2147483647 then return wrong(i, "no la entiendo.") end
      if not kind then return wrong(i, "no dice qué hacer con esto.") end
      local isItem = ITEM_KINDS[kind]
      if isItem and not (count and count > 0) then return wrong(i, "falta la cantidad.") end
      if not isItem and count then return wrong(i, "una misión no lleva cantidad.") end
      -- The same item twice in one order is one task.
      local slot = kind .. ":" .. (to or "") .. ":" .. id
      local task = known[from][slot]
      if task then
        if isItem then task.count = task.count + count end
      else
        task = { kind = kind, to = to }
        if isItem then
          task.item, task.count = id, count
          if kind == "send" then task.sent = 0 end
          if not db.items[id] and not unknown[id] then
            unknown[id] = true
            info.unknown = info.unknown + 1
          end
        else
          task.quest, task.name = id, questName(db, id)
        end
        known[from][slot] = task
        table.insert(plan.chars[from], task)
        info.tasks = info.tasks + 1
      end
    end
  end
  if not ended then return nil, "Falta el final: la última línea tiene que ser «end» y un número." end
  if info.chars == 0 then return nil, "El reparto está vacío." end

  for name, tasks in pairs(plan.chars) do
    for _, task in ipairs(tasks) do
      if task.kind == "send" then
        countSent(name, task, since[name])
        if task.sent > 0 then info.sent = info.sent + 1 end
      end
    end
  end
  return plan, info
end

function ns.UsePlan(plan)
  saved.plan = plan
  collectedNow = {}
end

------------------------------------------------------------------------------------------
-- What is done
------------------------------------------------------------------------------------------

local function detected(c, task)
  if task.kind == "send" then return task.sent >= task.count end
  if task.kind == "collect" then return task.done == true end
  if task.kind == "quest" then
    -- Still in the log: a repeatable quest turned in some other day.
    if c.quests and c.quests[task.quest] then return false end
    for _, id in ipairs(c.questsDone or {}) do
      if id == task.quest then return true end
    end
  end
  return false
end

function ns.IsTaskDone(c, task)
  if task.mark ~= nil then return task.mark end
  return detected(c, task)
end

-- The player's own tick, over what was detected.
function ns.ToggleTask(c, task)
  local want = not ns.IsTaskDone(c, task)
  task.mark = nil
  if detected(c, task) ~= want then task.mark = want end
end

-- done, total of a character. Notes are not tasks.
function ns.CountTasks(c, tasks)
  local done, total = 0, 0
  for _, task in ipairs(tasks or {}) do
    if task.kind ~= "note" then
      total = total + 1
      if ns.IsTaskDone(c, task) then done = done + 1 end
    end
  end
  return done, total
end

------------------------------------------------------------------------------------------
-- Called by RosterReport.lua
------------------------------------------------------------------------------------------

-- The game confirmed a mail from an own character to another.
function ns.PlanMailSent(from, to, items)
  local now, copy = time(), {}
  for id, count in pairs(items) do copy[id] = count end
  table.insert(saved.log, { t = now, from = from, to = to, items = copy })
  trimLog()
  for _, task in ipairs(saved.plan and saved.plan.chars[from] or {}) do
    local n = task.kind == "send" and task.to == to and items[task.item]
    if n then
      task.sent, task.at = task.sent + n, now
      if task.mark == false then task.mark = nil end
    end
  end
end

function ns.PlanMailOpened() collectedNow = {} end

-- The inbox was read: totals per item, and whether that was all of it. An item that is no
-- longer there was collected, and stays so even if more arrives another day. The list can
-- come empty for a moment when the mailbox opens, so within a visit it can be undone.
function ns.PlanInboxRead(key, totals, complete)
  for _, task in ipairs(saved.plan and saved.plan.chars[key] or {}) do
    if task.kind == "collect" then
      if totals[task.item] then
        if collectedNow[task] then task.done, collectedNow[task] = nil, nil end
      elseif complete and not task.done then
        task.done = true
        collectedNow[task] = true
      end
    end
  end
end

-- Items whose names the plan still needs.
function ns.AddPlanItems(used)
  for _, tasks in pairs(saved and saved.plan and saved.plan.chars or {}) do
    for _, task in ipairs(tasks) do
      if task.item then used[task.item] = true end
    end
  end
end

function ns.ForgetInPlan(key)
  if saved.plan then saved.plan.chars[key] = nil end
end
