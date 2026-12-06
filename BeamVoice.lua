local API = {}
local apiVersion = "1.1.0"
local timeout = 10

local handshake = nil
local incompatible = false

API.error = {
    notReady = "notReady",
    incompatible = "incompatible",
    timeout = "timeout",
    unsupported = "unsupported",
    serviceDown = "serviceDown",
    invalidArgument = "invalidArgument",
    playerNotFound = "playerNotFound",
    playerNotInVoice = "playerNotInVoice",
    alreadyInVoice = "alreadyInVoice",
    accessDenied = "accessDenied",
    groupNotFound = "groupNotFound",
    groupCapReached = "groupCapReached",
    featureNotInPlan = "featureNotInPlan",
    featureDisabled = "featureDisabled",
    unknownError = "unknownError",
}
local errors = API.error

-- Helpers
local function logError(message)
    local log = Util.LogError or print
    log("BeamVoice API: " .. message)
end

local function pack(...)
    return { n = select("#", ...), ... }
end

local function lastIndex(results)
    local last = 0
    for key in pairs(results) do
        if type(key) == "number" and key > last then
            last = key
        end
    end
    return last
end

local function errorCode(code)
    if type(code) == "string" then return code end
    return errors.unknownError
end

local function trigger(eventName, args)
    local timer = MP.CreateTimer()
    local ok, future = pcall(MP.TriggerGlobalEvent, eventName, table.unpack(args, 1, args.n))
    if not ok then
        logError("calling " .. eventName .. " failed: " .. tostring(future))
        return nil, errors.unknownError
    end

    while not future:IsDone() do
        if timer:GetCurrent() >= timeout then
            return nil, errors.timeout
        end
        MP.Sleep(5)
    end
    return future:GetResults() or {}
end

-- another plugin may answer the same event, take the first real BeamVoice reply
local function decode(results)
    for i = 1, lastIndex(results) do
        local result = results[i]
        if type(result) == "string" and result:find("^%s*{") then
            local ok, envelope = pcall(Util.JsonDecode, result)
            if ok and type(envelope) == "table" and type(envelope.ok) == "boolean" then
                return envelope
            end
        end
    end
end

local function meta()
    return { v = apiVersion, deadline = os.time() + math.ceil(timeout) }
end

local function disable()
    incompatible = true
    handshake = nil
    logError("the BeamVoice plugin is not compatible with this version of the API, the API is disabled.")
end

local function getHandshake()
    if incompatible then return nil, errors.incompatible end
    if handshake then return handshake end

    local results, err = trigger("BeamVoiceAPI:hello", pack(meta(), apiVersion))
    if not results then return nil, err end
    if next(results) == nil then return nil, errors.notReady end

    local envelope = decode(results)
    if not envelope then return nil, errors.unknownError end
    if not envelope.ok then
        if envelope.error == errors.incompatible then disable() end
        return nil, errorCode(envelope.error)
    end
    local data = envelope.data
    if type(data) ~= "table" then return nil, errors.unknownError end
    if data.compatible == false then
        disable()
        return nil, errors.incompatible
    end
    if data.compatible ~= true then return nil, errors.unknownError end

    local methods = nil
    if type(data.methods) == "table" then
        methods = {}
        for _, name in pairs(data.methods) do
            methods[name] = true
        end
    end
    handshake = { methods = methods }
    return handshake
end

local function request(method, ...)
    local info, err = getHandshake()
    if not info then return nil, err end
    if info.methods and not info.methods[method] then
        return nil, errors.unsupported
    end

    local results, triggerErr = trigger("BeamVoiceAPI:" .. method, pack(meta(), ...))
    if not results then return nil, triggerErr end
    if next(results) == nil then
        handshake = nil
        return nil, errors.notReady
    end

    local envelope = decode(results)
    if not envelope then return nil, errors.unknownError end
    if not envelope.ok then return nil, errorCode(envelope.error) end
    return envelope
end

local function read(method, ...)
    local envelope, err = request(method, ...)
    if not envelope then return nil, err end
    if envelope.data == nil then return nil, errors.unknownError end
    return envelope.data
end

local function action(method, ...)
    local envelope, err = request(method, ...)
    if not envelope then return nil, err end
    return true
end

local function dispatch(event, ...)
    local listeners = BeamVoiceAPI_listeners and BeamVoiceAPI_listeners[event]
    if not listeners then return end

    for _, listener in ipairs({ table.unpack(listeners) }) do
        local ok, err = pcall(listener, ...)
        if not ok then
            logError("error in a " .. event .. " listener: " .. tostring(err))
        end
    end
end

-- Functions
API.isReady = function()
    local info, err = getHandshake()
    if not info then return false, err end
    return true
end

API.isDisabled = function()
    getHandshake()
    return incompatible
end

API.setTimeout = function(seconds)
    if type(seconds) ~= "number" or not (seconds > 0) or seconds == math.huge then
        return nil, errors.invalidArgument
    end
    timeout = seconds
    return true
end

API.getStatus = function() return read("getStatus") end
API.getCapabilities = function() return read("getCapabilities") end
API.isInVoice = function(playerId) return read("isInVoice", playerId) end
API.getVoicePlayers = function() return read("getVoicePlayers") end
API.getPlayerInfo = function(playerId) return read("getPlayerInfo", playerId) end
API.isSpeaking = function(playerId) return read("isSpeaking", playerId) end
API.getSpeakingPlayers = function() return read("getSpeakingPlayers") end
API.setVoiceAccess = function(playerId, access) return action("setVoiceAccess", playerId, access) end
API.getVoiceAccess = function(playerId) return read("getVoiceAccess", playerId) end
API.promptJoin = function(playerId) return action("promptJoin", playerId) end

-- Group Chats
API.groupChat = {
    create = function(name, options)
        return read("createGroup", name, options)
    end,
    delete = function(groupId)
        return action("deleteGroup", groupId)
    end,
    rename = function(groupId, name)
        return action("renameGroup", groupId, name)
    end,
    setOptions = function(groupId, options)
        return action("setGroupOptions", groupId, options)
    end,
    addPlayer = function(groupId, playerId, options)
        return action("addToGroup", groupId, playerId, options)
    end,
    addPlayers = function(groupId, playerIds, options)
        return read("addPlayersToGroup", groupId, playerIds, options)
    end,
    removePlayer = function(groupId, playerId)
        return action("removeFromGroup", groupId, playerId)
    end,
    getGroups = function()
        return read("getGroups")
    end,
    getGroup = function(groupId)
        return read("getGroup", groupId)
    end,
    getMembers = function(groupId)
        local group, err = read("getGroup", groupId)
        if not group then return nil, err end
        return group.members or {}
    end,
}

-- Events
-- global so every copy of this file in the plugin shares the same listeners
local function addListener(event, listener)
    BeamVoiceAPI_listeners = BeamVoiceAPI_listeners or {}
    local listeners = BeamVoiceAPI_listeners[event]
    if not listeners then
        listeners = {}
        BeamVoiceAPI_listeners[event] = listeners
    end
    for _, existing in ipairs(listeners) do
        if existing == listener then return end
    end
    table.insert(listeners, listener)
end

-- runs the ready listeners (or only those given) that did not run for this epoch or a newer one
local function fireReady(epoch, only)
    BeamVoiceAPI_readyEpochs = BeamVoiceAPI_readyEpochs or setmetatable({}, { __mode = "k" })
    local listeners = only or (BeamVoiceAPI_listeners and BeamVoiceAPI_listeners.ready)
    if type(epoch) ~= "number" or not listeners then return end

    for _, listener in ipairs({ table.unpack(listeners) }) do
        if (BeamVoiceAPI_readyEpochs[listener] or -1) < epoch then
            BeamVoiceAPI_readyEpochs[listener] = epoch
            local ok, err = pcall(listener, epoch)
            if not ok then
                logError("error in a ready listener: " .. tostring(err))
            end
        end
    end
end

-- runs every second until BeamVoice answers, for the listeners whose check in onReady timed out
local function retryReady()
    if not BeamVoiceAPI_readyPending then return end
    local status, err = read("getStatus")
    if err == errors.timeout then return end
    MP.CancelEventTimer("BeamVoiceAPI:readyRetry")

    local pending = BeamVoiceAPI_readyPending
    BeamVoiceAPI_readyPending = nil
    if not (status and status.enabled) then return end

    local listeners = {}
    for _, listener in ipairs(BeamVoiceAPI_listeners.ready) do
        if pending[listener] then table.insert(listeners, listener) end
    end
    fireReady(status.epoch, listeners)
end

API.on = function(event, listener)
    if type(event) ~= "string" or event == "" or event == "ready" or type(listener) ~= "function" then
        return nil, errors.invalidArgument
    end
    addListener(event, listener)

    local handlerName = "BeamVoiceAPI_on_" .. event
    if type(_G[handlerName]) ~= "function" then
        _G[handlerName] = function(...) dispatch(event, ...) end
        MP.RegisterEvent("BeamVoice:" .. event, handlerName)
    end
    return true
end

-- listener(epoch) runs once per epoch while BeamVoice is up: right away when it already is, else when it comes up
API.onReady = function(listener)
    if type(listener) ~= "function" then return nil, errors.invalidArgument end
    addListener("ready", listener)

    if type(BeamVoiceAPI_readyHandler) ~= "function" then
        BeamVoiceAPI_readyHandler = function(enabled, epoch)
            if enabled then fireReady(epoch) end
        end
        MP.RegisterEvent("BeamVoice:serviceStateChanged", "BeamVoiceAPI_readyHandler")
    end

    -- only this one, the others run from the queued event, after the groupChanged ones
    local status, err = read("getStatus")
    if status and status.enabled then fireReady(status.epoch, { listener }) end

    -- BeamVoice was too busy to answer and may have sent its serviceStateChanged already
    if err == errors.timeout then
        if not BeamVoiceAPI_readyPending then
            BeamVoiceAPI_readyPending = {}
            BeamVoiceAPI_readyRetry = retryReady
            MP.RegisterEvent("BeamVoiceAPI:readyRetry", "BeamVoiceAPI_readyRetry")
            MP.CreateEventTimer("BeamVoiceAPI:readyRetry", 1000)
        end
        BeamVoiceAPI_readyPending[listener] = true
    end
    return true
end

API.off = function(event, listener)
    if type(event) ~= "string" or (listener ~= nil and type(listener) ~= "function") then
        return nil, errors.invalidArgument
    end

    local listeners = BeamVoiceAPI_listeners and BeamVoiceAPI_listeners[event]
    if not listeners then return false end
    if listener == nil then
        BeamVoiceAPI_listeners[event] = {}
        return #listeners > 0
    end
    for i, existing in ipairs(listeners) do
        if existing == listener then
            table.remove(listeners, i)
            return true
        end
    end
    return false
end

return API
