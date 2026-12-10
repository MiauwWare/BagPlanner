-- BagPlanner: Banking tab of the list window
-- Everything marked for the bank, drawn by ListWindow.lua. No value column (a bank trip earns
-- nothing): the total line counts the marked items in your bags instead. The footer button puts
-- them in the bank while it is open (Depositor.lua), for when auto-deposit is off or the bank was full.
-- An ordinary button: moving items into the bank is not a protected action, so no combat rules here.

local _, ns = ...
local window = ns.ListWindow
local BankMarks = ns.BankMarks

local FOOTER_H = 34 -- room for the button below the total

local button
local inBags = 0 -- marked items in the bags, as of the last refresh (button tooltip)

local function CountInBags(entries)
    local n = 0
    for i = 1, #entries do
        if entries[i].inBags then n = n + 1 end
    end
    return n
end

local function SyncButton(entries)
    inBags = CountInBags(entries)
    if not button then return end
    local text, enabled
    if ns.Depositor:IsRunning() then
        text, enabled = "Depositing...", false
    elseif not ns.bankOpen then
        text, enabled = "Open your bank to deposit", false
    elseif inBags > 0 then
        text, enabled = inBags == 1 and "Deposit 1 item" or ("Deposit %d items"):format(inBags), true
    elseif #entries > 0 then
        text, enabled = "No marked items in your bags", false
    else
        text, enabled = "Nothing to deposit", false
    end
    button:SetText(text)
    button:SetEnabled(enabled)
end

local function ButtonOnEnter(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Deposit in your bank", 1, 1, 1)
    local why
    if ns.Depositor:IsRunning() then
        why = "Putting the marked items in your bank..."
    elseif not ns.bankOpen then
        why = ns.db.autoDeposit and "Marked items go into your bank by themselves as soon as you open it."
            or "Open your bank, then click here to put the marked items in it (auto-deposit is off in the settings)."
    elseif inBags > 0 then
        why = "Click to put the marked items from your bags in your bank."
    else
        why = "Hover an item in your bags and press your bank key to add it to this list."
    end
    GameTooltip:AddLine(why, 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function CreateButton(frame)
    button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetHeight(24)
    button:SetPoint("BOTTOMLEFT", 12, 8)
    button:SetPoint("BOTTOMRIGHT", -26, 8) -- clear of the resize grip
    button:SetScript("OnClick", function() ns.Depositor:Start(true) end)
    button:SetScript("OnEnter", ButtonOnEnter)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
    button:SetText("Deposit")
    button:SetEnabled(false)
end

window:AddTab({
    key = "bank",
    label = "Banking",
    icon = ns.BANK_ICON,
    set = BankMarks,
    -- no valueOf: no value column
    totalLabel = "In your bags",
    totalText = function(entries)
        local n = CountInBags(entries)
        return n == #entries and tostring(n) or ("%d of %d"):format(n, #entries)
    end,
    emptyText = "Nothing is marked for the bank.\nHover an item in your bags and press your bank key.",
    notInBagsText = "Not in your bags. If you put it in your bank yourself, its mark goes away at your next bank visit.",
    removeText = "Right-click: remove from the bank list",
    footerHeight = FOOTER_H,
    onCreate = CreateButton,
    onSelect = function() if button then button:Show() end end,
    onDeselect = function() if button then button:Hide() end end,
    onEntries = function(_, entries) SyncButton(entries) end,
})

-- For the minimap tooltip: number of marks, number in bags.
function ns.GetBankSummary()
    local marked, n = window:Summary("bank")
    return marked, n
end

-- Toggles the window on the Banking tab.
function ns.ToggleBankList() window:Toggle("bank") end
