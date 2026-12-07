local vectorMeta = {}

function vec3(x, y, z)
    return setmetatable({ x = x, y = y, z = z }, vectorMeta)
end

vectorMeta.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
vectorMeta.__len = function(a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end

world = {
    initialPlayers = { 1, 2, 3 },
    peds = {},
    coords = {},
    buckets = {},
    handlers = {},
    exports = {},
    sent = {},
    packs = 0,
    coordReads = 0,
}

function GetConvar(name, default)
    if name == 'onesync' then return ONESYNC_MODE end

    return default
end

function GetCurrentResourceName() return 'onesync_nearby' end

function GetPlayers()
    local players = {}

    for i, playerId in ipairs(world.initialPlayers) do
        players[i] = tostring(playerId)
    end

    return players
end

function GetPlayerPed(playerId) return world.peds[playerId] or 0 end

function GetEntityCoords(ped)
    world.coordReads = world.coordReads + 1
    local coords = world.coords[ped]

    return vec3(coords[1], coords[2], coords[3])
end

function GetPlayerRoutingBucket(playerId) return world.buckets[playerId] or 0 end

function TriggerClientEventInternal(eventName, target, payload)
    world.sent[#world.sent + 1] = { eventName = eventName, target = target, payload = payload }
end

msgpack = {
    pack_args = function(...)
        world.packs = world.packs + 1

        return table.concat({ ... }, '|')
    end,
}

function AddEventHandler(eventName, handler) world.handlers[eventName] = handler end

function exports(name, fn) world.exports[name] = fn end

function RegisterCommand() end

function emit(eventName, playerId, data)
    source = playerId
    world.handlers[eventName](data)
    source = nil
end

function spawn(playerId, x, y, bucket)
    local ped = 1000 + playerId
    world.peds[playerId] = ped
    world.coords[ped] = { x, y, 0.0 }
    world.buckets[playerId] = bucket or 0
end

function join(playerId, x, y, bucket)
    emit('playerJoining', playerId)
    spawn(playerId, x, y, bucket)
end

function drop(playerId)
    emit('playerDropped', playerId)
    world.peds[playerId] = nil
end

function enterScope(viewerId, targetId)
    emit('playerEnteredScope', 0, { ['for'] = tostring(viewerId), player = tostring(targetId) })
end

function leaveScope(viewerId, targetId)
    emit('playerLeftScope', 0, { ['for'] = tostring(viewerId), player = tostring(targetId) })
end

function countReads(fn)
    local before = world.coordReads
    local result = fn()

    return result, world.coordReads - before
end

function sameSet(list, expected)
    if #list ~= #expected then return false end

    local seen = {}

    for i = 1, #list do seen[list[i]] = true end

    for i = 1, #expected do
        if not seen[expected[i]] then return false end
    end

    return true
end

passes, failures = 0, 0

function test(name, ok)
    if ok then
        passes = passes + 1
    else
        failures = failures + 1
        print(('  FAIL %s'):format(name))
    end
end
