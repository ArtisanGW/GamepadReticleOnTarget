-- The reticle needs nameplates (friendly player ones are off by default): asked
-- once to turn the game's CVars on (as Options > Nameplates does), not without
-- "Turn on". Not in combat; if they don't take, the feature goes off.
local ReticleOnTarget = _G.GamepadReticleOnTarget

local Nameplates = {
    -- { cvar = the game's CVar, label = what the box calls it }
    SETTINGS = {
        { cvar = "nameplateShowEnemies", label = "enemy nameplates" },
        { cvar = "nameplateShowFriendlyPlayers", label = "friendly player nameplates" },
        { cvar = "nameplateShowFriendlyClassColor", label = "class colors on friendly player nameplates" },
        { cvar = "nameplateShowFriendlyNpcs", label = "friendly NPC nameplates" },
        { cvar = "nameplateShowFriendlyPlayerMinions", label = "friendly player minions (pets, guardians, totems)" },
    },
}
ReticleOnTarget.Nameplates = Nameplates

local function getCVar(name)
    local getter = (C_CVar and C_CVar.GetCVar) or GetCVar
    local succeeded, value = pcall(getter, name)
    return succeeded and value or nil
end

local function setCVar(name, value)
    if C_CVar and C_CVar.SetCVar then
        pcall(C_CVar.SetCVar, name, value)
    else
        pcall(SetCVar, name, value)
    end
end

-- The nameplate settings that are off now: a list of { cvar, label }.
function Nameplates.Missing()
    local missing = {}
    for _, entry in ipairs(Nameplates.SETTINGS) do
        local value = getCVar(entry.cvar)
        if value ~= nil and value ~= "1" then missing[#missing + 1] = entry end
    end
    return missing
end

-- One line each, as a list.
local function bulletList(entries)
    local lines = {}
    for _, entry in ipairs(entries) do lines[#lines + 1] = "• " .. entry.label end
    return table.concat(lines, "\n")
end

local function labels(entries)
    local names = {}
    for _, entry in ipairs(entries) do names[#names + 1] = entry.label end
    return table.concat(names, ", ")
end

-- Turns the missing settings on, then checks they took; if not, "Reticle on
-- your target" goes off. Values before are kept (nameplatesBefore) for
-- Nameplates.PutBack.
function Nameplates.TurnOn()
    local settings = ReticleOnTarget.GetSettings()
    if type(settings.nameplatesBefore) ~= "table" then settings.nameplatesBefore = {} end
    for _, entry in ipairs(Nameplates.Missing()) do
        if settings.nameplatesBefore[entry.cvar] == nil then
            settings.nameplatesBefore[entry.cvar] = getCVar(entry.cvar)
        end
        setCVar(entry.cvar, "1")
    end
    local stillMissing = Nameplates.Missing()
    if #stillMissing > 0 then
        ReticleOnTarget.GetSettings().enabled = false
        ReticleOnTarget.Reticle.Place()
        print("|cff88ccffGamepad Reticle On Target|r couldn't turn on " .. labels(stillMissing)
            .. ", so \"Reticle on your target\" is off. Turn them on in Options > Nameplates, then turn it back on.")
        return false
    end
    print("|cff88ccffGamepad Reticle On Target|r turned on the nameplates the reticle uses.")
    return true
end

-- Shows the popup if a setting is off; in a fight, the popup opens once it's
-- over. Returns whether there was something to ask.
function Nameplates.Ask()
    local missing = Nameplates.Missing()
    if #missing == 0 then return false end
    ReticleOnTarget.Popup.Show({
        text = "Gamepad Reticle On Target\n\n\"Reticle on your target\" puts the reticle under your target's nameplate. "
            .. "These are off:\n\n" .. bulletList(missing) .. "\n\nTurn them on? (Options > Nameplates)",
        buttons = {
            { text = "Turn on", onClick = function()
                -- after the fight
                if InCombatLockdown() then return Nameplates.Ask() end
                Nameplates.TurnOn()
            end },
            { text = "No thanks" },
        },
    })
    return true
end

-- Puts back the nameplate settings we turned on (one you changed since is left
-- as you set it). In a fight: once it's over, if the setting is still off.
-- Returns whether it ran.
local putBackAfterCombat
function Nameplates.PutBack()
    local settings = ReticleOnTarget.GetSettings()
    local before = settings.nameplatesBefore
    if type(before) ~= "table" or next(before) == nil then return false end
    if InCombatLockdown() then
        putBackAfterCombat = putBackAfterCombat or CreateFrame("Frame")
        putBackAfterCombat:SetScript("OnEvent", function(self)
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            if not ReticleOnTarget.GetSettings().enabled then Nameplates.PutBack() end
        end)
        putBackAfterCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
        return false
    end
    local putBack = false
    for cvar, value in pairs(before) do
        if getCVar(cvar) == "1" then setCVar(cvar, value); putBack = true end
    end
    settings.nameplatesBefore = nil
    if putBack then
        print("|cff88ccffGamepad Reticle On Target|r put the nameplate settings it turned on back as they were.")
    end
    return true
end

-- On first launch, once: only when the setting that needs them is on.
local function askOnFirstLaunch()
    local settings = ReticleOnTarget.GetSettings()
    if settings.nameplatesAsked or not (settings.enabled) then return end
    if #Nameplates.Missing() == 0 then return end
    settings.nameplatesAsked = true   -- asked now, or after the fight if in one
    Nameplates.Ask()
end

-- The page's button, added only if a setting is off when the page is built: an
-- AddShownPredicate function of ours would leave the controller's navigation
-- stuck on the first row of our settings pages.
function ReticleOnTarget.AddNameplatesButton(layout)
    if not (layout and type(CreateSettingsButtonInitializer) == "function") then return end
    if #Nameplates.Missing() == 0 then return end
    local initializer = CreateSettingsButtonInitializer("Nameplates", "Turn on nameplates",
        function()
            if not Nameplates.Ask() then print("|cff88ccffGamepad Reticle On Target|r the nameplates it uses are already on.") end
        end,
        "\"Reticle on your target\" uses the target's nameplate. It needs:\n\n"
        .. "• Enemy nameplates\n"
        .. "• Friendly player nameplates\n"
        .. "• Class colors on friendly ones\n"
        .. "• Friendly NPC nameplates\n"
        .. "• Friendly player minions\n\n"
        .. "Asks before turning on any that are off.", true)
    layout:AddInitializer(initializer)
end

Nameplates.eventFrame = CreateFrame("Frame")
Nameplates.eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
Nameplates.eventFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    askOnFirstLaunch()
end)
