# BeamVoice API

A small Lua file that lets your BeamMP server plugins use [BeamVoice](https://beamvoice.net): see who is in the voice chat, manage group chats, mute players, invite them to join and react to voice events.

This is version 1.1 of the API. It needs a BeamVoice server plugin with API 1.1 on the same BeamMP server and does not work with a plugin older than v1.2.0 (see [Compatibility](#compatibility)).

## Install

1. Copy `BeamVoice.lua` into the `lua/` folder of your plugin, and `LICENSE` next to it as `BeamVoice-LICENSE`:
```
Resources/Server/MyPlugin/main.lua
Resources/Server/MyPlugin/lua/BeamVoice.lua
Resources/Server/MyPlugin/lua/BeamVoice-LICENSE
```
The license must ship with every plugin that includes `BeamVoice.lua`.
2. Load it from your code:
```lua
local BeamVoice = require("BeamVoice")
```

Keep `BeamVoice.lua` out of your plugin's root folder: BeamMP runs every `.lua` file of that folder as a script.

`main.lua` in this repository is a complete example plugin (group chats with `/cat`, `/mouse` and `/leave`).

## Quick start

```lua
local BeamVoice = require("BeamVoice")

local teamGroup = nil

-- runs once BeamVoice is up, and again after each reconnection (the groups are gone by then)
BeamVoice.onReady(function()
    local groupId, err = BeamVoice.groupChat.create("Team")
    if not groupId then print("Could not create the group: " .. err) end
    teamGroup = groupId
end)

-- everyone who joins the voice chat lands in the team group
BeamVoice.on("playerJoinedVoice", function(playerId)
    if teamGroup then BeamVoice.groupChat.addPlayer(teamGroup, playerId) end
end)
```

Editing this file on a running server runs it again: the listeners of the previous run stay registered and another group is created. `main.lua` in this repository handles that (see [Events](#events)).

## How it works

- **Return values.** Every function returns its value on success and `nil, errorCode` on failure. Functions that change something return `true` (`groupChat.create` returns the new group id, `groupChat.addPlayers` a result table). Some functions can return `false` as a valid answer (`isInVoice`, `isSpeaking`), so compare with `nil` when you need to tell an error apart:
```lua
local inVoice, err = BeamVoice.isInVoice(playerId)
if inVoice == nil then
    print("BeamVoice error: " .. err)
end
```
- **Error codes** are strings, listed in [Error codes](#error-codes) and in the `BeamVoice.error` table (`BeamVoice.error.groupNotFound == "groupNotFound"`). Any function can also return `notReady`, `incompatible`, `timeout`, `unsupported` or `unknownError`; the other codes of each function are listed with it. Treat a code you don't know like `unknownError`.
- **Loading.** Loading the file does nothing. The wrapper looks for the BeamVoice plugin on the first call. If BeamVoice is not loaded yet, the call returns `notReady` and the next call tries again. BeamMP loads plugins in alphabetical order, so put your setup in `BeamVoice.onReady` (see [Waiting for BeamVoice](#waiting-for-beamvoice)), or call the API from `onInit` or later (commands, events, timers): by then every plugin is loaded, whatever the folder names.
- **Calls are synchronous.** Your plugin waits for the answer, up to a timeout (10 seconds by default, see [Timeouts](#timeouts)).
- **Ids.** Players are BeamMP player ids (numbers, the first player is `0`). Groups are strings such as `"g1"`.
- **Lists** are arrays of records (`{ { id = 0, name = "..." }, ... }`), never tables keyed by player id. Fields that have no value are `nil`.

## Functions

### Wrapper

| Function | Returns |
|---|---|
| `BeamVoice.isReady()` | `true` when a compatible BeamVoice plugin answered, else `false, errorCode` (`notReady`, `incompatible`, `timeout`...). |
| `BeamVoice.isDisabled()` | `true` only when the BeamVoice plugin answered that it is not compatible with this file. `false` while BeamVoice is not loaded yet, or is too old to answer (see [Compatibility](#compatibility)). |
| `BeamVoice.setTimeout(seconds)` | `true`. Sets the timeout of every later call of your plugin. `invalidArgument` unless `seconds` is a positive finite number. |
| `BeamVoice.onReady(listener)` | `true`, or `nil, "invalidArgument"` when `listener` is not a function. See [Waiting for BeamVoice](#waiting-for-beamvoice). |
| `BeamVoice.on(event, listener)` | `true`, or `nil, "invalidArgument"` when `event` is empty, `"ready"` (use `onReady`) or not a string, or `listener` not a function. See [Events](#events). |
| `BeamVoice.off(event, listener)` | `true` when the listener was removed, `false` when it was not registered. `BeamVoice.off(event)` removes every listener of that event, `BeamVoice.off("ready")` those of `onReady`. `nil, "invalidArgument"` when `event` is not a string, or `listener` is given and not a function. |

### Status

#### `BeamVoice.getStatus()`

Returns a table:

| Field | Type | Description |
|---|---|---|
| `enabled` | boolean | The voice chat is up on this server. |
| `epoch` | number | Goes up by 1 each time BeamVoice connects to its voice service, `0` before the first connection. Groups and voice sessions of an older epoch are gone. |
| `apiVersion` | string | API version of the BeamVoice plugin, for example `"1.1.0"`. |
| `pluginVersion` | string | Installed BeamVoice plugin version. |
| `playersInVoice` | number | Number of players in the voice chat. |

Works while the voice chat is down (`enabled = false`).

#### `BeamVoice.getCapabilities()`

What this server can do with its BeamVoice plan, audio node and config. Returns a table:

| Field | Type | Description |
|---|---|---|
| `maxPlayers` | number | Maximum players in the voice chat. |
| `maxGroups` | number | Maximum number of groups at the same time (`0`: no group chats in this plan). |
| `audioEffects` | boolean | Audio effects are on. |
| `radioSfx` | string or nil | Radio sound preset of the server (`"talkie"`, `"police"`, `"cb"` or `"race"`), `nil` when off. |
| `groupRadio` | boolean | Groups can use their own radio preset (`radio` option). |
| `groupOptions` | boolean | Group options (`radio`, `exclusive`) are available. |
| `groupRoles` | boolean | The `listener` role is available. |
| `groupBatch` | boolean | `addPlayers` adds everyone in one request (it still works without, one player at a time). |
| `voiceAccessListen` | boolean | `setVoiceAccess(playerId, "listen")` is available. |
| `presence` | boolean | BeamVoice knows when a player's voice page is connected (`connected` fields, `audioConnectedChanged`). |
| `speakingState` | boolean | The server owner turned on `api.speaking_state` (see [Privacy](#privacy)). |
| `voiceKeys` | boolean | The server owner turned on `api.voice_keys` (see [Privacy](#privacy)). |

While the voice chat is down, the values come from the last connection and unknown features are `false`.

### Players

#### `BeamVoice.isInVoice(playerId)`

`true` when the player is in the voice chat, else `false` (also for an id with no player on the game server).

Errors: `invalidArgument`.

#### `BeamVoice.getVoicePlayers()`

Every player in the voice chat, as a list of:

| Field | Type | Description |
|---|---|---|
| `id` | number | Player id. |
| `name` | string | Player name. |
| `connected` | boolean or nil | The player's voice page is connected. `nil` when unknown (older audio node). |
| `access` | string | `"full"` or `"listen"`. |
| `groupId` | string or nil | Group of the player. |
| `role` | string or nil | `"speaker"` or `"listener"` in that group, `nil` without a group. |

Empty while the voice chat is down.

#### `BeamVoice.getPlayerInfo(playerId)`

Same fields as `getVoicePlayers` plus `inVoice` (boolean), for any player on the game server. `access` can also be `"none"`.

Errors: `playerNotFound` (no such player on the game server), `invalidArgument`.

#### `BeamVoice.setVoiceAccess(playerId, access)`

Decides what a player may do in the voice chat. Returns `true`.

- `"full"`: talk and listen (default).
- `"listen"`: the player hears the others but nobody hears them. Applied at once if they are in the voice chat, else when they join. Needs the `voiceAccessListen` capability, else `unsupported` (and nothing changes). Set while the voice chat is down, it is stored without that check; if the audio node cannot enforce it at the next join, the player cannot join (they are told "Voice chat is temporarily unavailable for you on this server.").
- `"none"`: the player cannot join. If they are in the voice chat, they are removed (`playerLeftVoice` with reason `"kicked"`) and told "You are not allowed to use the voice chat on this server."

The access is kept until the player leaves the game server, also when BeamVoice reconnects. It can be set while the voice chat is down and applies at the next join. Fires `voiceAccessChanged` when it changes.

The access is stored before BeamVoice tells the audio node. If the player is in the voice chat and that call fails, you get the error but the access stays stored: it applies at their next join, and calling `setVoiceAccess` again with the same access retries it right away.

Errors: `playerNotFound`, `invalidArgument`, `unsupported`, and when the audio node call fails `serviceDown`, `playerNotInVoice` or `unknownError`.

#### `BeamVoice.getVoiceAccess(playerId)`

`"full"`, `"listen"` or `"none"`.

Errors: `playerNotFound`, `invalidArgument`.

#### `BeamVoice.promptJoin(playerId)`

Shows the BeamVoice join dialog to the player (the one they get when they join the server). Returns `true` once it is sent; the player still has to accept it.

Errors: `playerNotFound`, `alreadyInVoice`, `accessDenied` (voice access `"none"`), `invalidArgument`, `serviceDown`.

### Speaking

These need `api.speaking_state = true` in the BeamVoice config, else they return `featureDisabled` (see [Privacy](#privacy)). The state is refreshed with every position update BeamVoice sends to its audio node, several times per second.

#### `BeamVoice.isSpeaking(playerId)`

`true` while the player is talking (by proximity or in their group), else `false`. While the voice chat is down it returns `false`.

Errors: `featureDisabled`, `invalidArgument`.

#### `BeamVoice.getSpeakingPlayers()`

Players talking right now, as a list of `{ id, proximity, group }` (booleans: where they are heard). Empty while the voice chat is down.

Errors: `featureDisabled`.

### Group chats

A player is in one group at most, and must be in the voice chat to join one. Groups are lost when BeamVoice reconnects to its voice service (you get `groupChanged(groupId, "deleted")` for each of them), so create them in `BeamVoice.onReady`, it runs again after each reconnection. Group ids are never reused: an old id returns `groupNotFound`.

Changes return `serviceDown` while the voice chat is down.

#### `BeamVoice.groupChat.create(name, options)`

Creates a group and returns its id. `name`: 1 to 100 characters. `options` (optional):

- `radio`: radio sound preset of the group: `"talkie"`, `"police"`, `"cb"`, `"race"`, `"off"` (no radio sounds) or `"default"` (follow the server setting, the default). The four presets need the `groupRadio` capability.
- `exclusive`: `true` to make a closed channel: members only hear their group and nobody hears them by proximity. Default `false`.

Options other than the defaults need the `groupOptions` capability, else `unsupported`.

Errors: `invalidArgument`, `groupCapReached` (`maxGroups` reached), `featureNotInPlan` (no group chats or no radio presets in the BeamVoice plan), `featureDisabled` (radio sounds turned off with `audio.radio_sfx = "off"`), `unsupported`, `serviceDown`.

#### `BeamVoice.groupChat.delete(groupId)`

Deletes the group. Its members stay in the voice chat. Returns `true`.

Errors: `groupNotFound`, `invalidArgument`, `serviceDown`.

#### `BeamVoice.groupChat.rename(groupId, name)`

Returns `true`. Errors: `groupNotFound`, `invalidArgument`, `unsupported` (older audio node), `serviceDown`.

#### `BeamVoice.groupChat.setOptions(groupId, options)`

Changes `radio` and/or `exclusive` (same values as `create`, missing fields stay as they are). Returns `true`.

Errors: `groupNotFound`, `invalidArgument` (also when `options` is missing), `featureNotInPlan` (no radio presets in the BeamVoice plan), `featureDisabled`, `unsupported`, `serviceDown`.

#### `BeamVoice.groupChat.addPlayer(groupId, playerId, options)`

Puts the player in the group, moving them out of their current group. Returns `true`. `options` (optional): `role = "speaker"` (default for new members) or `"listener"` (hears the group, cannot talk in it; needs the `groupRoles` capability). Adding a member again only changes the role when `role` is given.

Errors: `groupNotFound`, `playerNotFound`, `playerNotInVoice`, `invalidArgument`, `unsupported`, `serviceDown`.

#### `BeamVoice.groupChat.addPlayers(groupId, playerIds, options)`

Adds a list of players. Returns `{ added = { playerId, ... }, failed = { { id = playerId, error = errorCode }, ... } }`.

Each `failed` entry has the code `addPlayer` would give for that player (`playerNotFound`, `playerNotInVoice`...).

Errors (for the whole call): `groupNotFound`, `invalidArgument`, `unsupported`, `serviceDown`.

#### `BeamVoice.groupChat.removePlayer(groupId, playerId)`

Takes the player out of the group (they stay in the voice chat). Returns `true`.

Errors: `groupNotFound`, `playerNotFound`, `playerNotInVoice`, `invalidArgument` (the player is not in that group), `serviceDown`.

#### `BeamVoice.groupChat.getGroups()`

Every group, as a list of `{ id, name, radio, exclusive, memberCount }`. `radio` is `nil` when the group follows the server setting. Empty while the voice chat is down.

#### `BeamVoice.groupChat.getGroup(groupId)`

Returns `{ id, name, radio, exclusive, members = { { id, name, role }, ... } }`.

Errors: `groupNotFound` (also while the voice chat is down: its groups are gone), `invalidArgument`.

#### `BeamVoice.groupChat.getMembers(groupId)`

Returns the `members` list of `getGroup`.

Errors: `groupNotFound` (also while the voice chat is down: its groups are gone), `invalidArgument`.

## Waiting for BeamVoice

```lua
BeamVoice.onReady(function(epoch)
    -- create your groups, set voice access...
end)
```

`listener(epoch)` runs once each time the voice chat comes up: right away when it already is, else as soon as it does, then again after every reconnection (a new `epoch`, your groups are gone by then). It works whatever the plugin load order: call it when your `main.lua` loads, even before BeamVoice is loaded. If BeamVoice is too busy to answer within the timeout, `onReady` still returns `true` and asks again every second until it answers. It can run before your `onInit`, so define what it uses above the call. An error in the listener is logged. A listener that already ran for the current epoch is not run again, even if you register it again. When you edit your `main.lua` on a running server, call `BeamVoice.off("ready")` first, otherwise the listeners of the previous run stay registered and run again at each reconnection.

## Events

```lua
BeamVoice.on("playerLeftVoice", function(playerId, reason)
    print(MP.GetPlayerName(playerId) .. " left the voice chat (" .. reason .. ")")
end)
```

`BeamVoice.on(event, listener)` can be called at any time, even before BeamVoice is loaded. Registering the same function twice for an event does nothing. Listeners run in your plugin, a moment after the change (so a call made from a listener may already see a newer state). An error in a listener is logged and does not stop the other listeners. You can call the API from a listener. BeamMP runs your `main.lua` again when you edit it while the server runs, and the listeners of the previous run stay registered: call `BeamVoice.off(event)` before `BeamVoice.on` if you edit your plugin on a running server. The groups it created stay too; `main.lua` in this repository finds them again by name with `groupChat.getGroups()`.

| Event | Arguments | When |
|---|---|---|
| `serviceStateChanged` | `enabled` (boolean), `epoch` (number) | The voice chat goes down, or comes up after a (re)connection (new epoch). |
| `playerJoinedVoice` | `playerId` | A player joined the voice chat. |
| `playerLeftVoice` | `playerId`, `reason` | A player left the voice chat. `reason`: `"left"` (used `/vc` again), `"disconnected"` (left the game server), `"timeout"` (their game stopped sending positions), `"kicked"` (voice access set to `"none"`), `"serviceDown"` (the voice chat went down or reconnected). |
| `audioConnectedChanged` | `playerId`, `connected` (boolean) | The player's voice page connected or disconnected. Needs the `presence` capability. |
| `speakingChanged` | `playerId`, `speaking` (boolean), `detail` (`{ proximity, group }` booleans) | The player started or stopped talking, or now talks somewhere else. Only with `api.speaking_state = true`. |
| `voiceKey` | `playerId`, `key` | The player pressed a BeamVoice key: `"mute"`, `"group_mute"`, `"group_deafen"`, `"ptt_in"` (push to talk pressed) or `"ptt_out"` (released). Only with `api.voice_keys = true`. |
| `voiceAccessChanged` | `playerId`, `access` | `setVoiceAccess` changed the player's access. |
| `groupChanged` | `groupId`, `change`, `playerId` | `change`: `"created"`, `"deleted"`, `"renamed"`, `"options"`, `"memberJoined"`, `"memberLeft"` or `"roleChanged"`. `playerId` is set for the three member changes, else `nil`. |

When a player leaves the voice chat the events come in this order: `speakingChanged(playerId, false, ...)` if they were talking, `audioConnectedChanged(playerId, false)` if they were connected, `groupChanged(groupId, "memberLeft", playerId)` if they were in a group, then `playerLeftVoice`.

When the voice chat goes down or reconnects, every group gets `groupChanged(groupId, "deleted")` and every player `playerLeftVoice(playerId, "serviceDown")`.

## Error codes

| Code | Meaning |
|---|---|
| `notReady` | The BeamVoice plugin is not loaded (yet), did not answer, or is too old for this file (see [Compatibility](#compatibility)). The next call tries again. |
| `incompatible` | The BeamVoice plugin answered that it is not compatible with this file. The API stays disabled (`isDisabled()` is `true`). |
| `timeout` | No answer in time. For a change, the result is unknown (see [Timeouts](#timeouts)). |
| `unsupported` | The installed BeamVoice plugin or its audio node is too old for this function or option. |
| `serviceDown` | The voice chat is currently unavailable on this server. |
| `invalidArgument` | Wrong argument: type, unknown value, group name empty or longer than 100 characters... |
| `playerNotFound` | No such player on the game server. |
| `playerNotInVoice` | The player is not in the voice chat. |
| `alreadyInVoice` | The player is already in the voice chat. |
| `accessDenied` | The player's voice access is `"none"`. |
| `groupNotFound` | No such group (deleted, or created before BeamVoice reconnected). |
| `groupCapReached` | The group limit of the BeamVoice plan is reached (`maxGroups`). |
| `featureNotInPlan` | The server's BeamVoice plan does not include this feature. |
| `featureDisabled` | The server owner turned this off in the BeamVoice config. |
| `unknownError` | Anything else. The BeamVoice console logs usually say more. |

## Privacy

BeamVoice never gives other plugins any audio. Who is in the voice chat, groups and voice access are always available. Two kinds of voice data are off by default, and only the server owner can turn them on, in `configs/BeamVoice.toml`:

```toml
[api]
speaking_state = false
voice_keys = false
```

- `speaking_state`: who is talking. When off, `isSpeaking` and `getSpeakingPlayers` return `featureDisabled` and `speakingChanged` never fires. It can be changed while the server runs: turning it off sends `speakingChanged(playerId, false, ...)` for everyone talking, turning it on sends `true` for everyone talking.
- `voice_keys`: BeamVoice key presses (push to talk, mute, group mute and deafen). When off, `voiceKey` never fires.

`getCapabilities()` tells you both settings (`speakingState`, `voiceKeys`). If your plugin acts on this data (logs it, shows it, sends it somewhere, rewards or punishes players for it), tell your players, for example in the server description or rules.

## Timeouts

- Every call waits at most 10 seconds by default (real time). `BeamVoice.setTimeout(seconds)` changes it for your plugin.
- While a call waits, your plugin does nothing else: BeamMP runs each plugin on its own thread and the wrapper sleeps on yours. Most calls answer in a few milliseconds. Calls that change something on the voice chat (groups, voice access) talk to the audio node and can take longer.
- BeamVoice handles calls one at a time, so a slow call delays the next ones, also those of other plugins.
- Each call carries a deadline. BeamVoice skips a call that waited past it, but a call it already started keeps going even if your plugin gave up. So `timeout` on a change (create, delete, rename, setOptions, addPlayer, addPlayers, removePlayer, setVoiceAccess, promptJoin) means the outcome is unknown: read the state again (`getGroup`, `getPlayerInfo`, `getVoiceAccess`...) before trying again. A read can simply be retried.

## Compatibility

- **This file needs a BeamVoice plugin with API 1.1.** It does not work with a plugin older than v1.2.0: such a plugin never answers this file and looks like a plugin that is not loaded. `isReady()` and every function that asks BeamVoice return `notReady` on every call, `isDisabled()` stays `false` and no event fires. Features that need a newer audio node or plan show up in `getCapabilities()` and return `unsupported` or `featureNotInPlan` when missing.
- **Load order** does not matter with `onReady`, or when you call the API from `onInit` or later.
- **BeamMP 3.9.3 or newer is recommended.** Older servers pass values between plugins in a less safe way.
