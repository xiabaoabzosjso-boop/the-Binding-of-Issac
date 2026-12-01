local C = include("scripts.constants")
local Streak = include("scripts.streak")
local Config = {}
Config.__index = Config
local ENHANCEMENTS = {
    {key = "enableMicroMotions", label = "Micro motions"},
    {key = "enableBubbles", label = "Head bubbles"},
    {key = "enableBadStreak", label = "Bad streaks"},
    {key = "enableBlindReveal", label = "Blind reveals"},
    {key = "enableSpecialItems", label = "Item reactions"},
}

local function readSettings(data)
    local settings = {}
    data = type(data) == "table" and data or {}
    for key, default in pairs(C.DEFAULTS) do
        if type(default) == "boolean" then
            local value = data[key]
            if type(value) ~= "boolean" then value = default end
            settings[key] = value
        else
            settings[key] = default
        end
    end
    for _, option in ipairs(ENHANCEMENTS) do
        settings[option.key] = data[option.key] ~= false
    end
    local threshold = data.qualityThreshold
    if threshold ~= 0 and threshold ~= 1 then threshold = data.maxQuality end
    settings.maxQuality = threshold == 1 and 1 or 0
    if data.multiplayerMode == "NEAREST" then settings.multiplayerMode = "NEAREST" end
    local volume = data.sfxVolume
    if type(volume) == "number" and volume >= 0.1 and volume <= 1 then
        settings.sfxVolume = math.floor(volume * 10 + 0.5) / 10
    end

    settings.whitelist = {}
    if type(data.whitelist) == "table" then
        for key, value in pairs(data.whitelist) do
            local id = value
            if value == true then id = tonumber(key) end
            if C.validCollectible(id) then settings.whitelist[id] = true end
        end
    end
    return settings
end

local function readRun(data, seed)
    local run = {seed = seed, roomSounds = {}, glassesFloors = {}, cooldown = 0, badStreaks = {}}
    if type(data) ~= "table" or data.seed ~= seed then return run end

    if type(data.roomSounds) == "table" then
        for key, value in pairs(data.roomSounds) do
            if type(key) == "string" and (value == "played" or value == "skipped") then
                run.roomSounds[key] = value
            end
        end
    end
    if type(data.glassesFloors) == "table" then
        for key, value in pairs(data.glassesFloors) do
            if type(key) == "string" and value == true then run.glassesFloors[key] = true end
        end
    end
    if type(data.cooldown) == "number" and math.tointeger(data.cooldown)
        and data.cooldown > 0 and data.cooldown <= C.SOUND_COOLDOWN then
        run.cooldown = data.cooldown
    end
    run.badStreaks = Streak.read(data.badStreaks)
    if type(data.streakFloor) == "string" and #data.streakFloor <= 100 then run.streakFloor = data.streakFloor end
    if type(data.resume) == "table" then run.resume = data.resume end
    return run
end

function Config.new(mod)
    local ok, json = pcall(require, "json")
    if not ok or type(json) ~= "table" or type(json.decode) ~= "function" or type(json.encode) ~= "function" then
        json = nil
    end
    local config = setmetatable({
        mod = mod,
        json = json,
    }, Config)
    config:reload()
    return config
end

function Config:reload()
    local saved = {}
    if self.json and self.mod:HasData() then
        local decoded, data = pcall(self.json.decode, self.mod:LoadData())
        if decoded and type(data) == "table" then saved = data end
    end
    self.settings = readSettings(saved.settings)
    self.savedRun = saved.run
end

function Config:startRun(seed, continued)
    self.savedRun = readRun(continued and self.savedRun or nil, seed)
    return self.savedRun
end

function Config:save()
    if not self.json then return end
    local settings = {}
    for key, value in pairs(self.settings) do settings[key] = value end
    local ids = {}
    for id, selected in pairs(self.settings.whitelist) do
        if selected and C.validCollectible(id) then ids[#ids + 1] = id end
    end
    table.sort(ids)
    settings.whitelist = ids
    local ok, encoded = pcall(self.json.encode, {settings = settings, run = self.savedRun})
    if ok then self.mod:SaveData(encoded) end
end

function Config:closeRun(shouldSave)
    if not shouldSave then self.savedRun = nil end
    self:save()
end

local function onOff(value)
    return value and "On" or "Off"
end

local function addWhitelistMenu(mcm, config)
    local ids, page = {}, 1
    for id in pairs(C.VANILLA_LOW_ITEM_NAMES) do ids[#ids + 1] = id end
    table.sort(ids)
    local pageSize = C.WHITELIST_PAGE_SIZE
    local pageCount = math.ceil(#ids / pageSize)
    mcm.AddSetting(C.MOD_NAME, "Whitelist", {
        Type = mcm.OptionType.NUMBER,
        Minimum = 1, Maximum = pageCount, ModifyBy = 1,
        CurrentSetting = function() return page end,
        Display = function() return ("Page %d / %d"):format(page, pageCount) end,
        OnChange = function(value) page = math.min(pageCount, math.max(1, value)) end,
        Info = "Whitelist entries silence the whole room.",
    })

    for row = 1, pageSize do
        local function itemId()
            return ids[(page - 1) * pageSize + row]
        end
        mcm.AddSetting(C.MOD_NAME, "Whitelist", {
            Type = mcm.OptionType.BOOLEAN,
            CurrentSetting = function()
                return config.settings.whitelist[itemId()] == true
            end,
            Display = function()
                local id = itemId()
                if not id then return " " end
                local selected = config.settings.whitelist[id] and "[x]" or "[ ]"
                return ("%s %s #%d"):format(selected, C.VANILLA_LOW_ITEM_NAMES[id], id)
            end,
            OnChange = function(value)
                local id = itemId()
                if id then
                    config.settings.whitelist[id] = value and true or nil
                    config:save()
                end
            end,
            Info = "Toggle the selected collectible.",
        })
    end
end

function Config:registerMcm()
    local mcm = ModConfigMenu
    if self.mcm and self.mcm == mcm then return true end
    if type(mcm) ~= "table" or type(mcm.AddSetting) ~= "function" or type(mcm.OptionType) ~= "table"
        or not mcm.OptionType.BOOLEAN or not mcm.OptionType.NUMBER then
        return false
    end

    local function boolean(key, name, section)
        mcm.AddSetting(C.MOD_NAME, section or "General", {
            Type = mcm.OptionType.BOOLEAN,
            CurrentSetting = function() return self.settings[key] end,
            Display = function() return name .. "  " .. onOff(self.settings[key]) end,
            OnChange = function(value)
                self.settings[key] = value == true
                self:save()
            end,
        })
    end

    boolean("enabled", "Enable reactions")
    mcm.AddSetting(C.MOD_NAME, "General", {
        Type = mcm.OptionType.NUMBER,
        Minimum = 0, Maximum = 1, ModifyBy = 1,
        CurrentSetting = function() return self.settings.maxQuality end,
        Display = function()
            return self.settings.maxQuality == 0 and "React to Q0" or "React to Q0 and Q1"
        end,
        OnChange = function(value)
            self.settings.maxQuality = value == 1 and 1 or 0
            self:save()
        end,
    })
    boolean("enableSfx", "Sound effects")
    mcm.AddSetting(C.MOD_NAME, "General", {
        Type = mcm.OptionType.NUMBER,
        Minimum = 1, Maximum = 10, ModifyBy = 1,
        CurrentSetting = function() return math.floor(self.settings.sfxVolume * 10 + 0.5) end,
        Display = function() return ("Sound volume  %.1f"):format(self.settings.sfxVolume) end,
        OnChange = function(value)
            self.settings.sfxVolume = value / 10
            self:save()
        end,
    })
    boolean("enableParticles", "Head particles")
    boolean("enableRerollEasterEgg", "Reroll reaction")
    boolean("enableTaintedCain", "Tainted Cain")
    mcm.AddSetting(C.MOD_NAME, "General", {
        Type = mcm.OptionType.BOOLEAN,
        CurrentSetting = function() return self.settings.multiplayerMode == "NEAREST" end,
        Display = function() return "Multiplayer  " .. self.settings.multiplayerMode end,
        OnChange = function(value)
            self.settings.multiplayerMode = value and "NEAREST" or "ALL"
            self:save()
        end,
    })
    for _, option in ipairs(ENHANCEMENTS) do
        boolean(option.key, option.label, "Enhancements")
    end
    addWhitelistMenu(mcm, self)
    self.mcm = mcm
    return true
end

return Config
