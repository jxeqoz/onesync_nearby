---@class NearbyOptions
---@field coords? vector3 | { x: number, y: number, z: number } Search around these coords instead of the player's ped.
---@field includeSelf? boolean Include the player the search is anchored to.
---@field sort? boolean Order the result from nearest to furthest.
---@field limit? integer Return at most this many players, nearest first.
---@field bucket? integer Routing bucket to match when the search falls back to every player.

local cullingRange = 400.0
local saturatedScopeSize = 120
local isOneSync = GetConvar('onesync', 'off') == 'on'

---@type table<number, table<number, true>>
local visiblePlayers = {}

---@type table<number, integer>
local visibleCounts = {}

---@type table<number, table<number, true>>
local watchingPlayers = {}

---@type table<number, true>
local scopeTracked = {}

---@type number[]
local activePlayers = {}

---@type table<number, integer>
local activePlayerSlots = {}

local stats = { scopeSearches = 0, fullSearches = 0 }

---@param playerId number?
local function addActivePlayer(playerId)
    if not playerId or activePlayerSlots[playerId] then return end

    local slot = #activePlayers + 1
    activePlayers[slot] = playerId
    activePlayerSlots[playerId] = slot
end

---@param playerId number
local function removeActivePlayer(playerId)
    local slot = activePlayerSlots[playerId]

    if not slot then return end

    local lastSlot = #activePlayers
    local lastPlayerId = activePlayers[lastSlot]

    activePlayers[slot] = lastPlayerId
    activePlayerSlots[lastPlayerId] = slot
    activePlayers[lastSlot] = nil
    activePlayerSlots[playerId] = nil
end

---@param sets table<number, table<number, true>>
---@param ownerId number
---@param memberId number
---@return boolean added
local function addToSet(sets, ownerId, memberId)
    local set = sets[ownerId]

    if not set then
        set = {}
        sets[ownerId] = set
    end

    if set[memberId] then return false end

    set[memberId] = true

    return true
end

---@param sets table<number, table<number, true>>
---@param ownerId number
---@param memberId number
---@return boolean removed
local function removeFromSet(sets, ownerId, memberId)
    local set = sets[ownerId]

    if not set or not set[memberId] then return false end

    set[memberId] = nil

    return true
end

---@param viewerId number
---@param targetId number
local function addVisible(viewerId, targetId)
    if addToSet(visiblePlayers, viewerId, targetId) then
        visibleCounts[viewerId] = (visibleCounts[viewerId] or 0) + 1
    end

    addToSet(watchingPlayers, targetId, viewerId)
end

---@param viewerId number
---@param targetId number
local function removeVisible(viewerId, targetId)
    if removeFromSet(visiblePlayers, viewerId, targetId) then
        visibleCounts[viewerId] = visibleCounts[viewerId] - 1
    end

    removeFromSet(watchingPlayers, targetId, viewerId)
end

---@param coords vector3 | table
---@return vector3
local function toVector(coords)
    local coordsType = type(coords)

    if coordsType == 'vector3' then return coords end

    if coordsType == 'table' or coordsType == 'vector4' then
        return vec3(coords[1] or coords.x, coords[2] or coords.y, coords[3] or coords.z)
    end

    error(("expected type 'vector3' or 'table' (received %s)"):format(coordsType))
end

---@param playerId number
---@return vector3?
local function getPlayerCoords(playerId)
    local ped = GetPlayerPed(playerId)

    if ped ~= 0 then return GetEntityCoords(ped) end
end

for _, playerId in ipairs(GetPlayers()) do
    addActivePlayer(tonumber(playerId))
end

AddEventHandler('playerJoining', function()
    local playerId = source

    addActivePlayer(playerId)
    scopeTracked[playerId] = true
end)

---@param data { player: string, for: string }
AddEventHandler('playerEnteredScope', function(data)
    local viewerId = tonumber(data['for'])
    local targetId = tonumber(data.player)

    if not activePlayerSlots[viewerId] or not activePlayerSlots[targetId] then return end

    addVisible(viewerId, targetId)
end)

---@param data { player: string, for: string }
AddEventHandler('playerLeftScope', function(data)
    local viewerId = tonumber(data['for'])
    local targetId = tonumber(data.player)

    if not viewerId or not targetId then return end

    removeVisible(viewerId, targetId)
end)

AddEventHandler('playerDropped', function()
    local playerId = source
    local visible = visiblePlayers[playerId]
    local watching = watchingPlayers[playerId]

    if visible then
        for targetId in pairs(visible) do
            removeFromSet(watchingPlayers, targetId, playerId)
        end
    end

    if watching then
        for viewerId in pairs(watching) do
            if removeFromSet(visiblePlayers, viewerId, playerId) then
                visibleCounts[viewerId] = visibleCounts[viewerId] - 1
            end
        end
    end

    visiblePlayers[playerId] = nil
    visibleCounts[playerId] = nil
    watchingPlayers[playerId] = nil
    scopeTracked[playerId] = nil
    removeActivePlayer(playerId)
end)

local proximity = {}

---Returns the players within `maxDistance`, checking only the players in the OneSync scope of `playerId`.
---Falls back to every player in the same routing bucket when OneSync is not `on`, the distance is past the
---culling range, the player joined before this resource started, or their scope is close to the 127 player slots.
---@param playerId? number Player to search around; nil searches every player around `options.coords`.
---@param maxDistance number
---@param options? NearbyOptions
---@return number[]
function proximity.getNearbyPlayers(playerId, maxDistance, options)
    if type(maxDistance) ~= 'number' then
        error(("expected type 'number' (received %s)"):format(type(maxDistance)))
    end

    options = options or {}
    playerId = tonumber(playerId)

    if playerId and not activePlayerSlots[playerId] then return {} end

    local origin = options.coords and toVector(options.coords) or playerId and getPlayerCoords(playerId)

    if not origin then return {} end

    local includeSelf = options.includeSelf == true
    local nearby = {}
    local distances = {}
    local count = 0

    local function addIfNearby(targetId)
        if targetId == playerId and not includeSelf then return end

        local targetCoords = getPlayerCoords(targetId)

        if not targetCoords then return end

        local distance = #(targetCoords - origin)

        if distance <= maxDistance then
            count = count + 1
            nearby[count] = targetId
            distances[targetId] = distance
        end
    end

    if isOneSync and playerId and scopeTracked[playerId] and maxDistance <= cullingRange
        and (visibleCounts[playerId] or 0) < saturatedScopeSize then
        stats.scopeSearches = stats.scopeSearches + 1

        if includeSelf then addIfNearby(playerId) end

        local visible = visiblePlayers[playerId]
        local watching = watchingPlayers[playerId]

        if visible then
            for targetId in pairs(visible) do
                addIfNearby(targetId)
            end
        end

        if watching then
            for targetId in pairs(watching) do
                if not visible or not visible[targetId] then addIfNearby(targetId) end
            end
        end
    else
        stats.fullSearches = stats.fullSearches + 1

        local bucket = options.bucket or playerId and GetPlayerRoutingBucket(playerId)

        for i = 1, #activePlayers do
            local targetId = activePlayers[i]

            if not bucket or GetPlayerRoutingBucket(targetId) == bucket then addIfNearby(targetId) end
        end
    end

    local limit = options.limit

    if count > 1 and (options.sort or limit) then
        table.sort(nearby, function(a, b) return distances[a] < distances[b] end)
    end

    if limit and count > limit then
        for i = count, limit + 1, -1 do
            nearby[i] = nil
        end
    end

    return nearby
end

---Triggers a client event for the players `proximity.getNearbyPlayers` returns, msgpacking the arguments once.
---@param eventName string
---@param playerId? number
---@param maxDistance number
---@param options? NearbyOptions
---@param ... any
---@return integer count Players the event was sent to.
function proximity.triggerNearbyClientEvent(eventName, playerId, maxDistance, options, ...)
    if type(eventName) ~= 'string' then
        error(("expected type 'string' (received %s)"):format(type(eventName)))
    end

    local targetIds = proximity.getNearbyPlayers(playerId, maxDistance, options)
    local count = #targetIds

    if count == 0 then return 0 end

    local payload = msgpack.pack_args(...)
    local payloadLen = #payload

    for i = 1, count do
        TriggerClientEventInternal(eventName, targetIds[i] --[[@as string]], payload, payloadLen)
    end

    return count
end

---Returns the players `playerId` can see or is seen by, or nil when their scope has not been tracked since they joined.
---@param playerId number
---@return number[]?
function proximity.getPlayersInScope(playerId)
    playerId = tonumber(playerId)

    if not isOneSync or not playerId or not scopeTracked[playerId] then return end

    local visible = visiblePlayers[playerId]
    local watching = watchingPlayers[playerId]
    local players = {}
    local count = 0

    if visible then
        for targetId in pairs(visible) do
            count = count + 1
            players[count] = targetId
        end
    end

    if watching then
        for targetId in pairs(watching) do
            if not visible or not visible[targetId] then
                count = count + 1
                players[count] = targetId
            end
        end
    end

    return players
end

exports('GetNearbyPlayers', proximity.getNearbyPlayers)
exports('TriggerNearbyClientEvent', proximity.triggerNearbyClientEvent)
exports('GetPlayersInScope', proximity.getPlayersInScope)

local resourceName = GetCurrentResourceName()

RegisterCommand(('%s_stats'):format(resourceName), function(source)
    if source ~= 0 then return end

    local trackedCount = 0
    local scopeLinks = 0

    for _ in pairs(scopeTracked) do
        trackedCount = trackedCount + 1
    end

    for _, visible in pairs(visiblePlayers) do
        for _ in pairs(visible) do
            scopeLinks = scopeLinks + 1
        end
    end

    print(('[%s] online: %d, tracked: %d, scope links: %d, scope searches: %d, full searches: %d')
        :format(resourceName, #activePlayers, trackedCount, scopeLinks, stats.scopeSearches, stats.fullSearches))
end, true)
