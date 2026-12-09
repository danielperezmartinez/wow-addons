-- ErrorLog: keeps this addon's own Lua errors in the SavedVariable <Addon>Errors, so they
-- can be read on the development PC (format 1, see docs/Tareas/Registro de errores en los
-- addons.md; the installer app reads the same format).
-- It chains onto the existing error handler: the error is noted and then passed on, so
-- the usual error window (or any other error addon) keeps working. Only strings are
-- stored (message and stack), never variable values: secret values cannot reach disk.
-- Loaded before the rest of the addon so that its load-time errors are caught too.

local ADDON, ns = ...
local SV_NAME = ADDON .. "Errors"
local FORMAT = 1
local MAX_ERRORS = 20
local MAX_STACK = 2000

local pending = {}  -- errors seen before the SavedVariables are loaded
local db            -- the SavedVariable table, once loaded

local function isOurs(text)
  if type(text) ~= "string" then return false end
  return text:find("AddOns/" .. ADDON .. "/", 1, true) ~= nil
    or text:find("AddOns\\" .. ADDON .. "\\", 1, true) ~= nil
    or text:find("tainted by '" .. ADDON .. "'", 1, true) ~= nil
end

local function firstLine(text)
  return (text:match("^[^\n]*")) or ""
end

local function store(list, message, stack, now, combat)
  local key = message .. "\n" .. firstLine(stack)
  for _, e in ipairs(list) do
    if e.message .. "\n" .. firstLine(e.stack) == key then
      e.count = e.count + 1
      e.last = now
      e.combat = combat
      return
    end
  end
  if #list >= MAX_ERRORS then table.remove(list, 1) end
  list[#list + 1] = { message = message, stack = stack, first = now, last = now, count = 1, combat = combat }
end

local function record(msg)
  local message = type(msg) == "string" and msg or tostring(msg)
  local stack = debugstack and debugstack(3) or ""
  if not (isOurs(message) or isOurs(stack)) then return end
  if #stack > MAX_STACK then stack = stack:sub(1, MAX_STACK) end
  local combat = InCombatLockdown() and true or false
  store(db and db.errors or pending, message, stack, time(), combat)
end

local previous = geterrorhandler()
seterrorhandler(function(msg, ...)
  pcall(record, msg)  -- never let the log break the error chain
  if previous then return previous(msg, ...) end
end)

local function metadata(field)
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  return get and get(ADDON, field) or nil
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON then return end
  self:UnregisterEvent("ADDON_LOADED")
  db = _G[SV_NAME]
  if type(db) ~= "table" or db.format ~= FORMAT then db = { errors = {} } end
  db.format = FORMAT
  db.addon = ADDON
  db.version = metadata("Version")
  local version, build = GetBuildInfo()
  db.build = tostring(version) .. " " .. tostring(build)
  db.errors = type(db.errors) == "table" and db.errors or {}
  for _, e in ipairs(pending) do store(db.errors, e.message, e.stack, e.last, e.combat) end
  pending = {}
  _G[SV_NAME] = db
end)

-- A copyable window with the whole log (messages, counts, times and stacks), so it can
-- be pasted elsewhere with Ctrl+C. Same idea as RosterReport's export window.
local function stamp(t)
  return t and date("%Y-%m-%d %H:%M:%S", t) or "?"
end

local function reportText(list)
  local lines = {
    ADDON .. " errors (format " .. FORMAT .. ")",
    "version " .. tostring(db and db.version or metadata("Version"))
      .. ", build " .. tostring(db and db.build or "?"),
    #list .. " error(s)" .. (db and "" or " (SavedVariables not loaded yet)"),
  }
  for i = #list, 1, -1 do  -- newest first
    local e = list[i]
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("--- #%d: x%d, first %s, last %s%s ---"):format(
      i, e.count or 1, stamp(e.first), stamp(e.last), e.combat and ", in combat" or "")
    lines[#lines + 1] = tostring(e.message)
    if e.stack and e.stack ~= "" then lines[#lines + 1] = tostring(e.stack) end
  end
  return table.concat(lines, "\n")
end

local window
local function showWindow(list)
  if not window then
    local name = ADDON .. "ErrorsFrame"
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(640, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 12, -10)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetMaxLetters(0)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(580)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    -- Read only: typing puts the report back, so a stray key does not spoil the copy.
    edit:SetScript("OnTextChanged", function(self, userInput)
      if userInput then self:SetText(f.text or ""); self:HighlightText() end
    end)
    scroll:SetScrollChild(edit)
    f.edit = edit
    tinsert(UISpecialFrames, name)
    window = f
  end
  window.text = reportText(list)
  window.title:SetText(("%s: %d errores. Ctrl+C para copiar, Esc para cerrar."):format(ADDON, #list))
  window:Show()
  window.edit:SetText(window.text)
  window.edit:SetFocus()
  window.edit:HighlightText()
end

-- Used by the slash command of the addon: /<cmd> errors [clear|test]
function ns.errorsCommand(arg, print)
  local list = (db and db.errors) or pending
  if arg == "clear" then
    if db then db.errors = {} else pending = {} end
    print("error log cleared")
    if window and window:IsShown() then showWindow((db and db.errors) or pending) end
  elseif arg == "test" then
    -- A controlled, uncaught error from this addon, to check that the log works.
    C_Timer.After(0, function() error(ADDON .. ": controlled test error (/rsf errors test)") end)
    print("test error raised; check with /rsf errors")
  else
    print(#list .. " error(s) logged (saved on /reload or logout); Ctrl+C in the window to copy")
    showWindow(list)
  end
end
