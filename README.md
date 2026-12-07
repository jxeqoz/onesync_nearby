# onesync_nearby

Find nearby players and send client events to them from server scripts, using the scope data OneSync already keeps instead of looping over every player on the server.

[![test](https://github.com/jxeqoz/onesync_nearby/actions/workflows/test.yml/badge.svg)](https://github.com/jxeqoz/onesync_nearby/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

```lua
local nearby = exports.onesync_nearby:GetNearbyPlayers(source, 25.0, { sort = true })

exports.onesync_nearby:TriggerNearbyClientEvent('myresource:client:effect', source, 40.0, nil, effectData)
```

## The problem

Server scripts often need the players around a point: who should see a paint spray, who hears a phone on speaker, who gets an area alert. The usual way is to loop over every online player and read their position:

```lua
-- ox_lib on the server, and most hand-written versions, do this
for _, playerId in ipairs(GetPlayers()) do
    local coords = GetEntityCoords(GetPlayerPed(playerId))

    if #(coords - origin) < maxDistance then
        -- ...
    end
end
```

Every search costs two native calls per online player, plus a list of every player, all on the server's main thread. With 64 players nobody notices. With 1,000 or 2,000 players, one search is thousands of native calls, and a script that searches often (a speaker refresh, an effect on every use) turns that into a steady load and hitches on the server thread.

## The idea

With OneSync enabled, the server already decides which players each client can see. It calls this the player's *scope*, and it fires two events whenever it changes:

- `playerEnteredScope` when a player becomes visible to another player
- `playerLeftScope` when they stop being visible

onesync_nearby listens to those events and keeps, for every player, the set of players in their scope. A search only reads the positions of those players, which is usually a few dozen, no matter how many people are on the server.

```lua
-- before: every online player
local nearby = lib.getNearbyPlayers(GetEntityCoords(GetPlayerPed(source)), 25.0)

-- after: only the players OneSync already put in scope
local nearby = exports.onesync_nearby:GetNearbyPlayers(source, 25.0)
```

## How much it saves

The cost of a search is the number of players whose position is read. The table counts native calls per search (`GetPlayerPed` + `GetEntityCoords` for each player checked):

| Online players | Players in scope | Loop over everyone | onesync_nearby | Fewer native calls |
| ---: | ---: | ---: | ---: | ---: |
| 128 | 20 | 256 | 40 | 6.4× |
| 512 | 40 | 1,024 | 80 | 12.8× |
| 1,024 | 50 | 2,048 | 100 | 20.5× |
| 2,048 | 50 | 4,096 | 100 | 41× |
| 2,048 | 120 or more | 4,096 | 4,096 (full scan) | 1× |

In short, the saving is *online players ÷ players in scope*. A busy city block keeps that ratio high; a crowd of more than 120 players around one person brings it down to the old cost, never above it (see [Limits](#limits)).

These numbers come from counting the calls each approach makes, not from timing a live server. To measure your own server, run `profiler record 500` in the server console before and after switching, then `profiler view`.

## What it changes

- **Less work on the main thread.** Searches cost as much as the players nearby, not the whole server.
- **No polling.** The scope sets change only when OneSync fires an event. Nothing runs on a timer.
- **Events to nearby players only.** `TriggerNearbyClientEvent` sends to the players in range instead of `-1`, and packs the arguments once for all targets, the same way `lib.triggerClientEvent` does.
- **Routing buckets are respected.** Players in another bucket are never in scope, so they are never returned.
- **Same answers.** Positions are read live with `GetEntityCoords`, so the distance check is as exact as the loop it replaces.

The cost is a small amount of memory for the scope sets (two entries per pair of players who can see each other) and one table write per scope event.

## When to use it

Use it in server code that runs often and asks "who is near this player?":

- effects other players should see: sprays, particles, sounds, explosions
- phone speakers, radios or other range-based audio
- area notifications and alerts
- spawn safety, anti-cheat or interaction range checks around a player

You do not need it for:

- a check between two known players: compare their two positions directly
- client scripts: the client only has nearby players already
- searches wider than 400 m: they fall back to the full loop anyway

## Requirements

- FXServer with `onesync on`. The scope events are not fired in `legacy` mode or without OneSync; the resource still works there, but every search becomes a full loop.
- FiveM (GTA V). RedM has a different number of player slots and is not supported.
- No other resources are required.

## Installation

1. Download the latest release, or clone the repository into your `resources` folder. Keep the folder name `onesync_nearby`.
2. Start it before the resources that use it:

   ```cfg
   ensure onesync_nearby
   ```

   or list it in their `fxmanifest.lua`:

   ```lua
   dependencies { 'onesync_nearby' }
   ```

3. Start it together with the server. Players who joined before it started have no scope history, so their searches use the full loop until they reconnect.

## API

All exports are server-side.

### GetNearbyPlayers

```lua
exports.onesync_nearby:GetNearbyPlayers(playerId, maxDistance, options?)
```

Returns the server ids of players within `maxDistance` meters.

| Parameter | Type | Description |
| --- | --- | --- |
| `playerId` | `number?` | Player to search around. Their scope decides who is checked. `nil` searches every player around `options.coords`. |
| `maxDistance` | `number` | Radius in meters. |
| `options` | `NearbyOptions?` | See [Options](#options). |

**Returns** `number[]`

```lua
local listeners = exports.onesync_nearby:GetNearbyPlayers(source, 8.0, { sort = true, limit = 8 })
```

### TriggerNearbyClientEvent

```lua
exports.onesync_nearby:TriggerNearbyClientEvent(eventName, playerId, maxDistance, options?, ...)
```

Triggers a client event for every player `GetNearbyPlayers` returns. The arguments are packed once and sent to each target.

| Parameter | Type | Description |
| --- | --- | --- |
| `eventName` | `string` | Client event to trigger. |
| `playerId` | `number?` | Player to search around. |
| `maxDistance` | `number` | Radius in meters. |
| `options` | `NearbyOptions?` | See [Options](#options). |
| `...` | `any` | Arguments passed to the event. |

**Returns** `integer`, the number of players the event was sent to.

```lua
local coords = GetEntityCoords(vehicle)

exports.onesync_nearby:TriggerNearbyClientEvent('carwash:client:foam', source, 30.0, { coords = coords }, coords)
```

### GetPlayersInScope

```lua
exports.onesync_nearby:GetPlayersInScope(playerId)
```

Returns every player in the scope of `playerId`: the players they can see and the players who can see them. Returns `nil` when OneSync is not `on` or the player joined before the resource started.

**Returns** `number[]?`

### Options

| Field | Type | Default | Description |
| --- | --- | --- | --- |
| `coords` | `vector3 \| { x, y, z }` | the player's ped | Search around this point instead of the player. |
| `includeSelf` | `boolean` | `false` | Include `playerId` in the result. |
| `sort` | `boolean` | `false` | Order the result from nearest to furthest. |
| `limit` | `integer` | none | Return at most this many players, nearest first. |
| `bucket` | `integer` | the player's bucket | Routing bucket to match when the search falls back to a full loop. |

Invalid arguments raise an error, as ox_lib does: a non-string event name, a non-number distance, or coords that are not a vector or table.

## When it falls back to a full loop

The scope can only be trusted when OneSync has tracked it from the start. In these cases the search loops over every player in the same routing bucket, which gives the same result as the old way at the old cost:

| Case | Why |
| --- | --- |
| OneSync is `legacy` or off | Scope events are only fired in `onesync on`. |
| `maxDistance` is over 400 m | Players are only in scope within 424 m. |
| No `playerId` | There is no scope to read. |
| The player joined before the resource started | Their earlier scope events were missed. |
| The player has 120 or more players in scope | A client holds at most 127 other players, so in a crowd some players near them may be left out of scope. |

## Limits

- **127 player slots per client.** FiveM creates at most 127 other players on a client. When more are in range, the extra players get no scope event. The resource switches to a full loop from 120 players in scope to stay safe.
- **424 m culling radius.** Scope is decided by the 2D distance from the player's ped, and from their camera when it is detached. If you lower it with `SetPlayerCullingRadius`, lower `cullingRange` in `server/main.lua` to match.
- **Restarting the resource** while players are online makes their searches use the full loop until they reconnect.

## Console

```text
onesync_nearby_stats
```

Prints the number of online players, players with a tracked scope, scope links, and how many searches used the scope or the full loop. Server console only.

## How it works

- `playerEnteredScope` gives `{ player, for }`: `player` became visible to `for`. The resource records it in two sets: who `for` can see, and who can see `player`.
- `playerLeftScope` removes the pair, and `playerDropped` clears everything that refers to the player.
- A search takes the union of both sets for the player, reads each position with `GetEntityCoords`, and keeps those within `maxDistance`.

### Source references

Everything above was checked against FiveM's server code. The links point at commit [`781f7aa`](https://github.com/citizenfx/fivem/tree/781f7aadcc2bd02094d137ce409b64531d62613d), so the line numbers stay valid when `master` moves.

`code/components/citizen-server-impl/src/state/ServerGameState.cpp`

| Lines | What it shows |
| --- | --- |
| [L628-L663](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L628-L663) | `GetPlayerFocusPos`: a player's focus is their ped position, plus their free camera or camera offset when they use one. |
| [L1087-L1101](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L1087-L1101) | Relevance compares the 2D distance (`x` and `y` only) between an entity and each focus position with `GetDistanceCullingRadius`. |
| [L1543](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L1543) | Player removal is handled inside `if (fx::IsBigMode())`, which is only true with `onesync on`. |
| [L1566-L1584](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L1566-L1584) | `playerLeftScope` is declared and queued with `{ player, for }` as strings. |
| [L1658](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L1658) | Player creation is also inside `if (fx::IsBigMode())`. |
| [L1672-L1700](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L1672-L1700) | Free slot search from 127 down to 0, skipping 31: at most 127 other players per client. |
| [L1716-L1734](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L1716-L1734) | `playerEnteredScope` is declared and queued with `{ player, for }` once a slot is assigned. |
| [L1736-L1740](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L1736-L1740) | With no free slot the player is not created (`canCreate = false`) and no event is fired. |
| [L8044](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/src/state/ServerGameState.cpp#L8044) | `onesync_distanceCulling` is on by default. |

`code/components/citizen-server-impl/include/state/ServerGameState.h`

| Lines | What it shows |
| --- | --- |
| [L982-L998](https://github.com/citizenfx/fivem/blob/781f7aadcc2bd02094d137ce409b64531d62613d/code/components/citizen-server-impl/include/state/ServerGameState.h#L982-L998) | `GetDistanceCullingRadius`: the entity override, then the player's culling radius, then the default of 424 m. |

## Tests

The tests run the resource in [fengari](https://github.com/fengari-lua/fengari) with fake natives and simulated scope events, in all three OneSync modes.

```sh
npm install
npm test
```

## License

[MIT](LICENSE)
