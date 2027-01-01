local api = require("api")

-- GuildChat: keeps the last guild chat messages in .data/chatlog.dat, but only while the active
-- player is in the guild named in guild.txt. Chat comes through the ChatBus addon.
local GuildChat = {
    name = "GuildChat",
    author = "Madpeter",
    version = "1.0.1",
    desc = "Records guild chat to file for one selected guild"
}

local DEFAULT_GUILD = "Tell No Tales"
local GUILD_PATH = "GuildChat/guild.txt"
local LOG_PATH = "GuildChat/.data/chatlog.dat"
-- the guild the log belongs to, so an edit of guild.txt made outside the game is noticed
local LOG_GUILD_PATH = "GuildChat/.data/logguild.dat"
local CHAT_BUS_KEY = "GuildChat"
local GUILD_CHANNEL = 7
local MAX_MESSAGES = 25
-- player info is not always ready when addons load: retry before deciding there is no guild
local CHECK_DELAY_MS = 2000
local MAX_CHECKS = 10

local selectedGuild = DEFAULT_GUILD
local messages = {} -- oldest first: {time, speaker, message}, all strings
local chatBus = nil -- the ChatBus module while registered with it
local checkId = 0 -- DoIn can't be cancelled: bumped to make older timers do nothing
local writeWarned = false

local function log(text)
    api.Log:Info("[GuildChat] " .. text)
end

local function trim(text)
    return (string.gsub(string.gsub(text, "^%s+", ""), "%s+$", ""))
end

local function readTable(path)
    local ok, tbl = pcall(function() return api.File:Read(path) end)
    if ok and type(tbl) == "table" then return tbl end
    return nil
end

local function writeTable(path, tbl)
    return pcall(function() api.File:Write(path, tbl) end)
end

-- The active player's guild name, or nil when they have none or it cannot be read (yet).
local function getPlayerGuild()
    local ok, info = pcall(function()
        return api.Unit:GetUnitInfoById(api.Unit:GetUnitId("player"))
    end)
    local guild = ok and type(info) == "table" and info.expeditionName or nil
    if type(guild) ~= "string" or trim(guild) == "" then return nil end
    return trim(guild)
end

-- Unix seconds as a digit string, or nil. Never tonumber() it: the game's Lua numbers are 32-bit
-- floats, which only hold a time this large in steps of 128 seconds.
local function getTimeText()
    local ok, value = pcall(function() return api.Time:GetLocalTime() end)
    if not ok or value == nil then return nil end
    if type(value) == "number" then value = string.format("%.0f", value) end
    return string.match(tostring(value), "^%d+")
end

-- ignores case, so a hand-edited guild.txt is forgiving
local function isSelectedGuild(guild)
    return guild ~= nil and string.lower(guild) == string.lower(selectedGuild)
end

local function loadGuild()
    selectedGuild = DEFAULT_GUILD
    local saved = readTable(GUILD_PATH)
    if saved ~= nil and type(saved.guild) == "string" and trim(saved.guild) ~= "" then
        selectedGuild = trim(saved.guild)
    else
        log("Could not read a guild name from guild.txt, using \"" .. DEFAULT_GUILD .. "\"")
    end
end

local function trimMessages()
    while #messages > MAX_MESSAGES do
        table.remove(messages, 1)
    end
end

local function saveLogGuild()
    local ok, err = writeTable(LOG_GUILD_PATH, {guild = selectedGuild})
    if not ok then
        log("Could not write logguild.dat: " .. tostring(err))
    end
end

-- Empties the log and marks it as belonging to the selected guild.
local function wipeLog()
    messages = {}
    local ok, err = writeTable(LOG_PATH, messages)
    if not ok then
        -- the old guild stays marked, so the next load tries again
        log("Could not clear chatlog.dat: " .. tostring(err))
        return
    end
    saveLogGuild()
end

local function loadMessages()
    messages = {}
    local saved = readTable(LOG_GUILD_PATH)
    if saved == nil or type(saved.guild) ~= "string" then
        saveLogGuild()
    elseif not isSelectedGuild(saved.guild) then
        wipeLog()
        return
    end
    for _, entry in ipairs(readTable(LOG_PATH) or {}) do
        if type(entry) == "table" and entry.message ~= nil then
            messages[#messages + 1] = {time = entry.time, speaker = entry.speaker, message = entry.message}
        end
    end
    trimMessages()
end

-- ChatBus listener: the CHAT_MESSAGE arguments. ChatBus only sends guild chat, but versions before the
-- channel filter send every channel, so the channel is still checked here.
local function onChat(channelId, unit, isHostile, speakerName, message)
    if tonumber(channelId) ~= GUILD_CHANNEL or type(message) ~= "string" then return end
    -- checked per message, so leaving or changing guild stops recording straight away
    if not isSelectedGuild(getPlayerGuild()) then return end
    local now = getTimeText()
    if now == nil then return end
    messages[#messages + 1] = {
        time = now,
        speaker = tostring(speakerName or ""),
        message = message
    }
    trimMessages()
    local ok, err = writeTable(LOG_PATH, messages)
    if not ok and not writeWarned then
        writeWarned = true
        log("Could not write chatlog.dat: " .. tostring(err))
    end
end

local function startChat()
    local ok, bus = pcall(require, "ChatBus/bus")
    if not ok or type(bus) ~= "table" or type(bus.Register) ~= "function" then
        log("WARNING: the ChatBus addon is not installed. No messages are recorded.")
        return
    end
    local called, registered, reason = pcall(bus.Register, CHAT_BUS_KEY, onChat, {GUILD_CHANNEL})
    if called and registered then
        chatBus = bus
    else
        log("WARNING: could not register with ChatBus, no messages are recorded: "
            .. tostring(called and reason or registered))
    end
end

local function stopChat()
    if chatBus ~= nil then
        pcall(chatBus.Unregister, CHAT_BUS_KEY)
        chatBus = nil
    end
end

-- Warns when the player is not in the selected guild, once their guild is known.
local function queueGuildCheck(id, attempt)
    api:DoIn(CHECK_DELAY_MS, function()
        if id ~= checkId then return end
        local guild = getPlayerGuild()
        if isSelectedGuild(guild) then return end
        if guild == nil and attempt < MAX_CHECKS then
            queueGuildCheck(id, attempt + 1)
            return
        end
        local current = guild and ("your guild is \"" .. guild .. "\"") or "you are not in a guild"
        log("WARNING: set to record \"" .. selectedGuild .. "\" but " .. current
            .. ". No messages are recorded. Click this addon's settings cog to switch to your current guild (this clears the log).")
    end)
end

function GuildChat.OnLoad()
    loadGuild()
    loadMessages()
    startChat()
    checkId = checkId + 1
    queueGuildCheck(checkId, 1)
end

function GuildChat.OnUnload()
    checkId = checkId + 1
    stopChat()
end

-- Settings cog in the addon manager: record the current player's guild from now on
function GuildChat.OnSettingToggle()
    local guild = getPlayerGuild()
    if guild == nil then
        log("You are not in a guild, still set to record \"" .. selectedGuild .. "\"")
        return
    end
    local changed = not isSelectedGuild(guild)
    selectedGuild = guild
    if changed then wipeLog() end
    checkId = checkId + 1 -- a pending load warning no longer applies
    local ok, err = writeTable(GUILD_PATH, {guild = guild})
    if not ok then
        log("Could not save guild.txt: " .. tostring(err))
    end
    if chatBus ~= nil then
        log("Now recording guild chat for \"" .. guild .. "\"")
    else
        log("Guild set to \"" .. guild .. "\", but nothing is recorded without ChatBus")
    end
end

return GuildChat
