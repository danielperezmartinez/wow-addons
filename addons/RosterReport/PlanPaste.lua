-- PlanPaste: the window where the player pastes a plan (Plan.lua) with Ctrl+V. It says
-- whether the text is right before it replaces the plan in use.

local _, ns = ...
local T = ns.Theme

local WIDTH, HEIGHT, PAD, TITLE_H = 500, 390, 12, 36
local CHECK_DELAY = 0.1     -- seconds to group the changes of one paste

local frame, edit, status, detail, useButton
local plan                  -- the plan read from the text, nil while it is not right
local checkPending = false

local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

local function check()
  checkPending = false
  local result, info = ns.ParsePlan(edit:GetText())
  plan = result
  if plan then
    T.SetColor(status, T.color.good)
    status:SetText(("Correcto: %s, %s."):format(plural(info.chars, "personaje", "personajes"),
      plural(info.tasks, "tarea", "tareas")))
    local lines = {}
    if info.sent > 0 then
      lines[1] = ("Enviado después de copiar el reporte: %s. Se descuenta."):format(plural(info.sent, "objeto", "objetos"))
    end
    if info.unknown > 0 then
      lines[#lines + 1] = ("Ningún personaje tiene %s del reparto."):format(plural(info.unknown, "objeto", "objetos"))
    end
    if ns.GetPlan() then lines[#lines + 1] = "Sustituye al reparto que tienes ahora." end
    detail:SetText(table.concat(lines, "\n"))
  else
    T.SetColor(status, T.color.bad)
    status:SetText(info)
    detail:SetText("")
  end
  useButton:SetEnabled(plan ~= nil)
  useButton:SetAlpha(plan and 1 or 0.4)
end

local function button(text, onClick)
  local b = T.Button(frame, text, onClick)
  b:SetSize(110, 24)
  return b
end

local function create()
  frame = CreateFrame("Frame", "RosterReportPlanFrame", UIParent)
  frame:Hide()
  frame:SetSize(WIDTH, HEIGHT)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("DIALOG")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  T.Panel(frame)

  local bar = CreateFrame("Frame", nil, frame)
  bar:SetPoint("TOPLEFT", 2, -2)
  bar:SetPoint("TOPRIGHT", -2, -2)
  bar:SetHeight(TITLE_H - 2)
  T.Well(bar, T.color.header, T.color.divider)
  local title = T.Text(bar, T.size.title, T.color.gold)
  title:SetPoint("CENTER")
  title:SetText("Pegar reparto")
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() frame:StartMoving() end)
  bar:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
  T.CloseButton(bar, function() frame:Hide() end):SetPoint("RIGHT", -7, 0)

  local hint = T.Text(frame, T.size.text, T.color.textMuted)
  hint:SetPoint("TOPLEFT", PAD, -(TITLE_H + 10))
  hint:SetText("Pega aquí el texto del reparto con Ctrl+V.")

  local well = CreateFrame("Frame", nil, frame)
  well:SetPoint("TOPLEFT", PAD, -(TITLE_H + 32))
  well:SetSize(WIDTH - 2 * PAD, 200)
  T.Well(well, T.color.field, T.color.fieldBorder)
  well:EnableMouse(true)
  local area = T.ScrollArea(well, 60)
  area:SetPoint("TOPLEFT", 8, -8)
  area:SetSize(WIDTH - 2 * PAD - 28, 184)
  edit = CreateFrame("EditBox", nil, area.child)
  edit:SetPoint("TOPLEFT")
  edit:SetWidth(WIDTH - 2 * PAD - 28)
  area.child:SetWidth(WIDTH - 2 * PAD - 28)
  edit:SetMultiLine(true)
  edit:SetMaxLetters(0)
  edit:SetAutoFocus(false)
  T.SetFont(edit, "numbers", T.size.numbers)
  edit:SetTextColor(1, 1, 1)
  edit:SetScript("OnEscapePressed", function() frame:Hide() end)
  edit:SetScript("OnTextChanged", function()
    -- What was read before no longer matches the text.
    plan = nil
    useButton:SetEnabled(false)
    if checkPending then return end
    checkPending = true
    C_Timer.After(CHECK_DELAY, check)
  end)
  edit:SetScript("OnSizeChanged", function(_, _, height) area:SetContentHeight(height) end)
  well:SetScript("OnMouseDown", function() edit:SetFocus() end)

  status = T.Text(frame, T.size.text, T.color.good)
  status:SetPoint("TOPLEFT", well, "BOTTOMLEFT", 0, -10)
  status:SetWidth(WIDTH - 2 * PAD)
  status:SetJustifyH("LEFT")
  status:SetWordWrap(true)
  detail = T.Text(frame, T.size.text, T.color.textMuted)
  detail:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -4)
  detail:SetWidth(WIDTH - 2 * PAD)
  detail:SetJustifyH("LEFT")
  detail:SetWordWrap(true)

  useButton = button("Usar reparto", function()
    if not plan then return end
    ns.UsePlan(plan)
    frame:Hide()
    ns.ShowPlanView()
  end)
  useButton:SetPoint("BOTTOMRIGHT", -PAD, PAD)
  button("Cancelar", function() frame:Hide() end):SetPoint("RIGHT", useButton, "LEFT", -8, 0)

  frame:SetScript("OnHide", function() edit:ClearFocus() end)
  tinsert(UISpecialFrames, "RosterReportPlanFrame")   -- Esc closes it
end

function ns.ShowPlanPaste()
  if not ns.GetData() then return end
  if not frame then create() end
  frame:Show()
  frame:Raise()
  edit:SetText("")
  check()
  edit:SetFocus()
end
