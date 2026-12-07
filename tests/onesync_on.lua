local getNearbyPlayers = world.exports.GetNearbyPlayers
local triggerNearbyClientEvent = world.exports.TriggerNearbyClientEvent
local getPlayersInScope = world.exports.GetPlayersInScope

spawn(1, 0, 0)
spawn(2, 10, 0)
spawn(3, 50, 0)

local nearby, reads = countReads(function() return getNearbyPlayers(1, 20.0) end)
test('player online before start: full scan finds neighbour', sameSet(nearby, { 2 }))
test('player online before start: full scan reads every ped', reads >= 3)

world.buckets[2] = 5
test('full scan skips other routing buckets', sameSet(getNearbyPlayers(1, 20.0), {}))
world.buckets[2] = 0

test('scope is unknown for players online before start', getPlayersInScope(1) == nil)

join(10, 0, 0)
join(11, 5, 0)
join(12, 30, 0)
join(13, 3, 0)

for playerId = 14, 400 do join(playerId, 5000 + playerId, 0) end

enterScope(10, 11)
enterScope(11, 10)
enterScope(10, 12)
enterScope(12, 10)
enterScope(13, 10)

nearby, reads = countReads(function() return getNearbyPlayers(10, 20.0) end)
test('scope search finds players in range', sameSet(nearby, { 11, 13 }))
test('scope search only reads scoped peds', reads <= 4)
test('anchor is excluded by default', not sameSet(nearby, { 10, 11, 13 }))
test('includeSelf adds the anchor', sameSet(getNearbyPlayers(10, 20.0, { includeSelf = true }), { 10, 11, 13 }))

local sorted = getNearbyPlayers(10, 100.0, { sort = true })
test('sort orders nearest first', sorted[1] == 13 and sorted[2] == 11 and sorted[3] == 12)

local limited = getNearbyPlayers(10, 100.0, { limit = 1 })
test('limit keeps the nearest', #limited == 1 and limited[1] == 13)

test('coords accepts a table', sameSet(getNearbyPlayers(10, 4.0, { coords = { x = 30, y = 0, z = 0 } }), { 12 }))
test('coords accepts a vector3', sameSet(getNearbyPlayers(10, 4.0, { coords = vec3(30, 0, 0) }), { 12 }))

_, reads = countReads(function() return getNearbyPlayers(10, 500.0) end)
test('distance past culling range uses a full scan', reads > 50)

test('scope is the union of both directions', sameSet(getPlayersInScope(10), { 11, 12, 13 }))

leaveScope(10, 11)
leaveScope(11, 10)
test('leaving scope removes the player', sameSet(getNearbyPlayers(10, 20.0), { 13 }))

enterScope(10, 11)
world.packs = 0
world.sent = {}
local count = triggerNearbyClientEvent('test:event', 10, 20.0, nil, 'a', 1)
test('trigger sends to every nearby player', count == 2 and #world.sent == 2)
test('trigger packs arguments once', world.packs == 1)
test('trigger uses the event name', world.sent[1].eventName == 'test:event')

test('trigger rejects a non-string event name', not pcall(triggerNearbyClientEvent, nil, 10, 20.0))
test('search rejects a non-number distance', not pcall(getNearbyPlayers, 10, '20'))
test('search rejects invalid coords', not pcall(getNearbyPlayers, 10, 5.0, { coords = 'here' }))

drop(11)
test('dropped player leaves every scope', sameSet(getPlayersInScope(10), { 12, 13 }))

enterScope(10, 11)
test('late scope event for a dropped player is ignored', sameSet(getPlayersInScope(10), { 12, 13 }))
test('dropped anchor returns nothing', #getNearbyPlayers(11, 50.0) == 0)

drop(10)
test('reverse links are cleaned on drop', #getPlayersInScope(13) == 0)

test('search without anchor uses coords', sameSet(getNearbyPlayers(nil, 1.0, { coords = { x = 3, y = 0, z = 0 } }), { 13 }))
test('search without anchor or coords returns nothing', #getNearbyPlayers(nil, 10.0) == 0)

world.peds[12] = nil
test('anchor without a ped returns nothing', #getNearbyPlayers(12, 50.0) == 0)

join(500, 0, 0)
join(501, 2, 0)

for playerId = 14, 132 do enterScope(500, playerId) end

nearby, reads = countReads(function() return getNearbyPlayers(500, 5.0) end)
test('below the slot limit the scope is trusted', #nearby == 0 and reads < 140)

enterScope(500, 133)

nearby, reads = countReads(function() return getNearbyPlayers(500, 5.0) end)
local found = false

for i = 1, #nearby do
    if nearby[i] == 501 then found = true end
end

test('near the slot limit it falls back to a full scan', found and reads > 300)

for playerId = 14, 30 do leaveScope(500, playerId) end

_, reads = countReads(function() return getNearbyPlayers(500, 5.0) end)
test('scope is used again once slots free up', reads < 140)
