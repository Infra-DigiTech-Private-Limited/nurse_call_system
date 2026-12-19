# WIFI_NCS – Server API (port 8001)

Base URL: `http://<pi-ip>:8001`. All bodies are JSON unless stated.

**Login:** routes marked 🔒 need HTTP Basic auth – `admin:<ADMIN_PASS>` or `user:<USER_PASS>` from `server/.env`.
Public routes are listed in `publicPatterns` in `server/index.js`.

`:device` is the two-digit device number as stored in the bed list (`01`…`32`).

## Calls (used by calling units, the Wi-Fi bridge and the LoRa bridge) – public

| Method | Route | Effect | Status set |
|---|---|---|---|
| PUT | `/call/:device` | Nurse call (only if bed is idle) | 1 |
| PUT | `/extra1/:device` | Extra 1 / toilet | 2 |
| PUT | `/extra2/:device` | Extra 2 / house keeping | 3 |
| PUT | `/extra3/:device` | Extra 3 / pantry | 4 |
| PUT | `/extra4/:device` | Extra 4 | 6 |
| PUT | `/emergency/:device` | Upgrade an **active** call on the bed to emergency | 5 |
| PUT | `/reset/:device` | Clear the call; a second press clears an active reminder. 404 if the bed is unknown | 0 |
| PUT | `/mute` | Silence the display's alarm sound (Socket.IO `mute`) | – |

Optional body for call routes: `{ "battery": 87, "rssi": -92 }`. If `rssi` is present the call is treated as coming
from the LoRa mesh and the LoRa downlink echo is suppressed. Responses: `200 {success:true}` or
`400 {success:false}` (bed already active / not found).

Example:

```bash
curl -X PUT http://192.168.0.50:8001/call/05
curl -X PUT http://192.168.0.50:8001/reset/05
```

## Beds

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/beds` | public | All beds; active beds include `callStart` (unix s) |
| GET | `/beds/:device` | public | One bed |
| POST | `/beds` | public* | Add bed `{device, room, section}` – **resets all beds** |
| PUT | `/beds/:device` | public* | Edit bed – **resets all beds** |
| DELETE | `/beds/:device` | public* | Remove bed and clear its retained `led/devNN` – **resets all beds** |

\* `/beds*` is in the public list so calling units can read it, which also leaves add/edit/delete without a login.
See *Known issues* in [OPERATIONS.md](OPERATIONS.md).

## Options / settings

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/options` | public | Current options |
| PUT | `/options` | 🔒 | Save all options. If `clientTimestamp` is sent, sets the Pi clock (`sudo date -s`, `hwclock -w`) |
| GET | `/settings` | 🔒 | Settings page |
| GET/PUT | `/usersettings` | 🔒 | User settings page / save a subset of options; `resetTAT`, `resetTotalCalls` clear counters |
| GET | `/reboot` | public | Reboots the Pi after 1 s |

## Report

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/report/window` | 🔒 | First and last date available (rolling 90 days) |
| GET | `/logs?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD` | 🔒 | Call events in range (max 60 MB of raw log → 413-style error `REPORT_TOO_LARGE`) |
| DELETE | `/logs?days=N` | 🔒 | Delete log days older than N days |
| DELETE | `/logs/all` | 🔒 | Delete all report data |
| PUT | `/cleanup/run` | 🔒 | Run the midnight cleanup now |

## Reminders

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/reminders/active` | public | Reminders ringing now (display + units) |
| PUT | `/reminder/reset/:device` | public | Clear the reminder on one bed |
| GET | `/reminders` | 🔒 | List reminders |
| POST | `/reminders` | 🔒 | Add |
| PUT | `/reminders/:id` | 🔒 | Edit |
| DELETE | `/reminders/:id` | 🔒 | Delete |
| PUT | `/reminders/:id/test` | 🔒 | Fire now |
| GET | `/reminders-page` | 🔒 | Admin page |

## Images and voices (Settings page)

| Method | Route | Effect |
|---|---|---|
| GET | `/getImages`, `/getVoices` | List files in `static/img/`, `static/voice/` |
| POST | `/addImage` (form field `image`), `/addVoice` (field `voice`) | Upload (multipart) – saved with the original file name |
| PUT | `/renameImage/:oldname`, `/renameVoice/:oldname` | Rename |
| DELETE | `/deleteImage/:filename`, `/deleteVoice/:filename` | Delete |

All 🔒.

## Audio output

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/audio-output` | 🔒 | Current output + what was detected |
| PUT | `/audio-output` | 🔒 | `{ "output": "tv" \| "speaker" \| "both" }`, saved in Redis |
| PUT | `/audio-output/detect` | 🔒 | Re-scan PulseAudio sinks/ports |
| PUT | `/audio-output/test` | 🔒 | Play a test sound |
| GET | `/audio-output/debug` | 🔒 | Raw `pactl` information |

## LoRa mesh (with NCSwire)

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/mesh` | public | Mesh dashboard page |
| GET | `/mesh/state` | public | `{ state, events, beds }` – last node table, last 100 events, bed list |
| PUT | `/mesh/cmd` | public | `{ "cmd": "nodes" \| "beacon" \| "build" }` → MQTT `mesh/cmd` |

## Pages

| Route | Page |
|---|---|
| `/` | TV display (`static/index.html`) |
| `/report.html` 🔒, `/mini.html` 🔒, `/dash.html` 🔒 | Report, mini board, dashboard |
| `/nursehead` | Head nurse dashboard (escalations) |
| `/tablet` | Tablet board with RESET buttons |
| `/bed/:id` | Browser calling unit, bed heading (`views/bed.ejs`) |
| `/room/:id` | Browser calling unit, room/ward heading (`views/room.ejs`) |
| `/advanced/:id`, `/patient/:id` | Caller page with all buttons (`views/caller.ejs`) |

## Socket.IO events (server → browser)

| Event | Payload | When |
|---|---|---|
| `deviceUpdate` | `{device, status, bed, section, callStart, TAT, callCount, battery?, rssi?}` | Any call / reset |
| `bedsUpdate` | full bed list | Bed added / edited / deleted |
| `optionsUpdate` | options | Settings saved |
| `countersReset` | `{TAT, callCount}` | Midnight cleanup |
| `mute` | `{}` | `PUT /mute` |
| `reminderAnnounce`, `reminderUpdate`, `remindersUpdate` | reminder data | Reminder fires / cleared / list changed |
| `audioOutputChanged` | output | Audio output changed |
| `meshState`, `meshEvent` | mesh JSON | From MQTT `mesh/nodes`, `mesh/event` |
| `message` | any | Re-broadcast of a client `message` |

## XMPP (optional central server)

When `options.enableCentral` is true the server logs in to `xmpp://<serverIp>:5222` with `userName` / `passWord`
and sends every call to `nurse@localhost` as JSON:

```json
{ "type": "nurse_call", "deviceId": "05", "deviceName": "Bed 5", "unitNo": "1", "section": "ICU", "command": "screen" }
```

Reconnects with exponential back-off.
