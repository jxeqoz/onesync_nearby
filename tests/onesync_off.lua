local getNearbyPlayers = world.exports.GetNearbyPlayers
local getPlayersInScope = world.exports.GetPlayersInScope

join(10, 0, 0)
join(11, 5, 0)

test('without OneSync every player is scanned', sameSet(getNearbyPlayers(10, 20.0), { 11 }))
test('without OneSync there is no scope', getPlayersInScope(10) == nil)
