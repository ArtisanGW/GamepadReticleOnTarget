-- /gprt debug tooltip (debug builds): turns the soft-target tooltip temp CVars
-- on (SetCVar under a temp value writes the saved one, reads back 0), logs
-- if the tooltip shows each soft target. Put back at the end; reload saves log.
local ReticleOnTarget = _G.GamepadReticleOnTarget
local Debug = ReticleOnTarget.Debug

local TooltipProbe = {
    SECONDS = 30,
    SAMPLES_KEPT = 60,
    SETTINGS = { "SoftTargetTooltipEnemy", "SoftTargetTooltipFriend", "SoftTargetTooltipInteract" },
    -- The ones the controller UI holds as temporary settings, at these values
    -- (forever branch Blizzard_Gamepad/Core.lua:24-25, SetupCVarsForInputMode).
    CONTROLLER_UI_VALUES = { SoftTargetTooltipEnemy = 0, SoftTargetTooltipFriend = 0 },
    -- event -> the soft target's unit token
    EVENTS = { PLAYER_SOFT_ENEMY_CHANGED = "softenemy", PLAYER_SOFT_FRIEND_CHANGED = "softfriend",
        PLAYER_SOFT_INTERACT_CHANGED = "softinteract" },
    -- seconds after the change: the game's tooltip has had a frame to show
    SAMPLE_DELAY = 0.15,
}
Debug.TooltipProbe = TooltipProbe

local function say(text) print("|cff88ccffgrt debug|r " .. text) end

local function probeStore()
    if type(GamepadReticleOnTargetDebugDB) ~= "table" then GamepadReticleOnTargetDebugDB = {} end
    return GamepadReticleOnTargetDebugDB
end

local function readSettings()
    local values = {}
    for _, name in ipairs(TooltipProbe.SETTINGS) do values[name] = tostring(C_CVar.GetCVar(name)) end
    return values
end

local probe   -- the check in progress, or nil
local eventFrame = CreateFrame("Frame")
local timerText

-- On for the check, as temporary settings over yours.
local function turnSettingsOn()
    for _, name in ipairs(TooltipProbe.SETTINGS) do pcall(C_CVar.SetTempCVar, name, 1) end
end

-- Back as SetupCVarsForInputMode has them: the controller UI's temp values,
-- else none, so your saved settings show again. Not in combat (false then):
-- once the fight ends.
local function putSettingsBack()
    if InCombatLockdown() then
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return false
    end
    local controllerUIOn = ReticleOnTarget.IsControllerUIOn()
    for _, name in ipairs(TooltipProbe.SETTINGS) do
        local controllerUIValue = TooltipProbe.CONTROLLER_UI_VALUES[name]
        if controllerUIOn and controllerUIValue ~= nil then
            pcall(C_CVar.SetTempCVar, name, controllerUIValue)
        else
            pcall(C_CVar.RemoveTempCVar, name)
        end
    end
    probeStore().tooltipSettingsToRestore = nil
    eventFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
    return true
end

-- What the game's tooltip shows now, and the soft target it should show.
local function sample(event, unitToken)
    if not probe or #probe.samples >= TooltipProbe.SAMPLES_KEPT then return end
    local tooltipUnitName = nil
    if GameTooltip:IsShown() and GameTooltip.GetUnit then tooltipUnitName = GameTooltip:GetUnit() end
    local owner = GameTooltip:IsShown() and GameTooltip:GetOwner() or nil
    table.insert(probe.samples, {
        at = math.floor((GetTime() - probe.startedAt) * 10) / 10,
        event = event,
        soft = UnitExists(unitToken) and UnitName(unitToken) or nil,
        tooltipShown = GameTooltip:IsShown(),
        tooltipUnit = tooltipUnitName,
        owner = owner and owner.GetName and owner:GetName() or (owner and "unnamed") or nil,
    })
end

local function finish()
    if not probe then return end
    eventFrame:UnregisterAllEvents()
    eventFrame:RegisterEvent("PLAYER_LOGIN")
    eventFrame:SetScript("OnUpdate", nil)
    if timerText then timerText:Hide() end
    local finished = probe
    probe = nil
    putSettingsBack()
    local withTooltip = 0
    for _, entry in ipairs(finished.samples) do
        if entry.soft and entry.tooltipUnit == entry.soft then withTooltip = withTooltip + 1 end
    end
    local summary = string.format("%d soft-target changes, %d showed that unit's tooltip. Settings read %s after setting them on.",
        #finished.samples, withTooltip, finished.afterSet.SoftTargetTooltipEnemy)
    finished.summary = summary
    say("tooltip check done. " .. summary)
    ReticleOnTarget.Popup.Show({ text = "Tooltip check done.\n" .. summary .. "\n\nReload to save the results.",
        buttons = { { text = RELOADUI or "Reload", reload = true }, { text = LATER or "Later" } } })
end

function TooltipProbe.Start()
    if probe then return say("the tooltip check is already running") end
    if InCombatLockdown() then return say("out of combat only") end
    local before = readSettings()
    -- a reload mid-check: put back at the next login
    probeStore().tooltipSettingsToRestore = true
    turnSettingsOn()
    probe = { startedAt = GetTime(), date = date("%Y-%m-%d %H:%M:%S"), before = before, afterSet = readSettings(),
        controllerUI = ReticleOnTarget.IsControllerUIOn(), samples = {} }
    probeStore().tooltipProbe = probe
    for event in pairs(TooltipProbe.EVENTS) do eventFrame:RegisterEvent(event) end
    eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
    if not timerText then
        timerText = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        timerText:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 12, -60)
    end
    timerText:Show()
    local pending = {}   -- { event, unitToken, due }, sampled a moment after
    eventFrame.pending = pending
    eventFrame:SetScript("OnUpdate", function()
        local now = GetTime()
        for i = #pending, 1, -1 do
            if now >= pending[i].due then
                sample(pending[i].event, pending[i].unitToken)
                table.remove(pending, i)
            end
        end
        timerText:SetText(string.format("tooltip check: %d s left", math.max(0, math.ceil(probe.startedAt + TooltipProbe.SECONDS - now))))
        if now >= probe.startedAt + TooltipProbe.SECONDS then finish() end
    end)
    say(string.format("tooltip check for %d s: turn toward enemies, NPCs and objects so the soft target changes.",
        TooltipProbe.SECONDS))
end

eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        if probeStore().tooltipSettingsToRestore and putSettingsBack() then
            say("a tooltip check was cut short: your tooltip settings are back")
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if probe then probe.stoppedBy = "combat" end
        -- Setting changes wait for the fight's end; so does the reload box.
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    elseif event == "PLAYER_REGEN_ENABLED" then
        if probe then
            finish()
        elseif probeStore().tooltipSettingsToRestore then
            putSettingsBack()   -- the check ended in the fight
        end
    elseif probe then
        table.insert(eventFrame.pending, { event = event, unitToken = TooltipProbe.EVENTS[event],
            due = GetTime() + TooltipProbe.SAMPLE_DELAY })
    end
end)
