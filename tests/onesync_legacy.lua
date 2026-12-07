local getNearbyPlayers = world.exports.GetNearbyPlayers
local getPlayersInScope = world.exports.GetPlayersInScope

join(10, 0, 0)
join(11, 5, 0)
enterScope(10, 11)
leaveScope(10, 11)

test('legacy OneSync always scans every player', sameSet(getNearbyPlayers(10, 20.0), { 11 }))
test('legacy OneSync has no scope', getPlayersInScope(10) == nil)
