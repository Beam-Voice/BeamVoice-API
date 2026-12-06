local BeamVoice = require("BeamVoice")

local groups = {
    cats = { name = "Cats Group" },
    mouses = { name = "Mouses Group" },
}

local function createGroupChats()
    -- after a hot reload of this file, the groups of the previous run still exist
    local existing = {}
    for _, group in ipairs(BeamVoice.groupChat.getGroups() or {}) do
        existing[group.name] = group.id
    end

    for _, group in pairs(groups) do
        group.id = group.id or existing[group.name]
        if not group.id then
            local groupId, err = BeamVoice.groupChat.create(group.name)
            if not groupId then
                print("Error creating " .. group.name .. ": " .. err)
            else
                group.id = groupId
                print(group.name .. " created with ID: " .. groupId)
            end
        end
    end
end

local function joinGroupChat(player_id, group)
    -- its create failed or timed out, BeamVoice may still have made it
    if not group.id then createGroupChats() end
    if not group.id then
        MP.SendChatMessage(player_id, "Can't find the " .. group.name .. "!")
        return
    end

    local success, err = BeamVoice.groupChat.addPlayer(group.id, player_id)
    if success then
        MP.SendChatMessage(player_id, "Joined the " .. group.name .. "!")
    elseif err == BeamVoice.error.playerNotInVoice then
        MP.SendChatMessage(player_id, "Join the voice chat first with /vc")
    else
        MP.SendChatMessage(player_id, "Error joining the " .. group.name .. ": " .. err)
    end
end

function TestOnChatMessageHandler(player_id, _, message)
    if message == "/cat" then
        joinGroupChat(player_id, groups.cats)
    end

    if message == "/mouse" then
        joinGroupChat(player_id, groups.mouses)
    end

    if message == "/leave" then
        local player, err = BeamVoice.getPlayerInfo(player_id)

        if not player then
            MP.SendChatMessage(player_id, "Error: " .. err)
        elseif not player.groupId then
            MP.SendChatMessage(player_id, "You are not in a group chat!")
        else
            local success, leaveErr = BeamVoice.groupChat.removePlayer(player.groupId, player_id)
            if not success then MP.SendChatMessage(player_id, "Error leaving group chat: " .. leaveErr) end
        end
    end
end
MP.RegisterEvent("onChatMessage", "TestOnChatMessageHandler")

-- BeamMP runs this file again when it changes, drop the listeners of the previous run
BeamVoice.off("playerJoinedVoice")
BeamVoice.on("playerJoinedVoice", function(player_id)
    MP.SendChatMessage(player_id, "Type /cat or /mouse to join a group chat!")
end)

BeamVoice.off("groupChanged")
BeamVoice.on("groupChanged", function(groupId, change)
    if change ~= "deleted" then return end
    for _, group in pairs(groups) do
        if group.id == groupId then group.id = nil end
    end
end)

-- once BeamVoice is up, and again after a reconnection (groupChanged "deleted" came first)
BeamVoice.off("ready")
BeamVoice.onReady(createGroupChats)