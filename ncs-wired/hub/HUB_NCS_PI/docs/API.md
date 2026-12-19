# HUB_NCS – Server API (port 8001)

Base URL `http://<pi-ip>:8001`. 🔒 = HTTP Basic login (`admin:<ADMIN_PASS>` or `user:<USER_PASS>` from
`server/.env`). Public routes are listed in `publicPatterns` in `server/index.js`.

`:device` = two-digit server device number (`01`–`56`, see [ARCHITECTURE.md](ARCHITECTURE.md#bed-numbering)).

## Calls – public (used by the hub bridge)

| Method | Route | Effect | Status |
|---|---|---|---|
| PUT | `/call/:device` | Nurse call (bed must be idle) | 1 |
| PUT | `/extra1/:device` | Toilet | 2 |
| PUT | `/extra2/:device` | House keeping | 3 |
| PUT | `/extra3/:device` | Pantry | 4 |
| PUT | `/extra4/:device` | Maintenance | 6 |
| PUT | `/emergency/:device` | Upgrade an active call to emergency | 5 |
| PUT | `/reset/:device` | Clear call (then reminder). 404 if bed unknown | 0 |
| PUT | `/mute` | Silence the display alarm | – |

Response `200 {success:true}` or `400 {success:false}`. Test from the Pi:

```bash
curl -X PUT http://localhost:8001/call/07
curl -X PUT http://localhost:8001/reset/07
```

## Beds

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/beds` | public | All beds (+ `callStart` for active ones) |
| GET | `/beds/:device` | public | One bed |
| POST | `/beds` | public* | Add `{device, room, section}` – resets all beds |
| PUT | `/beds/:device` | public* | Edit – resets all beds |
| DELETE | `/beds/:device` | public* | Delete – resets all beds |

\* `/beds*` is whitelisted, so add/edit/delete also work without a login.

## Settings and system

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET / PUT | `/options` | GET public, PUT 🔒 | Read / save settings. `clientTimestamp` sets the Pi clock (`date -s`, `hwclock -w`) |
| GET | `/settings` | 🔒 | Settings page |
| GET / PUT | `/usersettings` | 🔒 | User settings; `resetTAT`, `resetTotalCalls` |
| GET | `/reboot` | public | Reboot the Pi after 1 s |
| PUT | `/cleanup/run` | 🔒 | Run the midnight cleanup now |

## Report

| Method | Route | Auth | Effect |
|---|---|---|---|
| GET | `/report.html` | public | Report page |
| GET | `/report/window` | public | Available date range (90 days) |
| GET | `/logs?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD` | public (GET only) | Events in range |
| DELETE | `/logs?days=N` | 🔒 | Delete log days older than N |
| DELETE | `/logs/all` | 🔒 | Delete all report data |

## Reminders

| Method | Route | Auth |
|---|---|---|
| GET `/reminders/active`, PUT `/reminder/reset/:device` | | public |
| GET / POST `/reminders`, PUT / DELETE `/reminders/:id`, PUT `/reminders/:id/test` | | 🔒 |

## Images, voices, audio (Settings page) – 🔒

| Method | Route |
|---|---|
| GET | `/getImages`, `/getVoices` |
| POST | `/addImage` (field `image`), `/addVoice` (field `voice`) – multipart, original file name kept |
| PUT | `/renameImage/:oldname`, `/renameVoice/:oldname` |
| DELETE | `/deleteImage/:filename`, `/deleteVoice/:filename` |
| GET / PUT | `/audio-output` – `{ "output": "tv" \| "speaker" \| "both" }` |
| PUT | `/audio-output/detect`, `/audio-output/test` |
| GET | `/audio-output/debug` |

## LoRa mesh (only with NCSwire + Mosquitto)

`GET /mesh`, `GET /mesh/state`, `PUT /mesh/cmd {cmd: nodes|beacon|build}` – public.

## Socket.IO events (server → browser)

| Event | When |
|---|---|
| `deviceUpdate` | any call / reset – `{device, status, bed, section, callStart, TAT, callCount}` |
| `bedsUpdate` | bed list changed |
| `optionsUpdate` | settings saved |
| `countersReset` | midnight cleanup |
| `mute` | `PUT /mute` |
| `reminderAnnounce`, `reminderUpdate`, `remindersUpdate` | reminders |
| `audioOutputChanged` | audio output changed |
| `meshState`, `meshEvent` | LoRa mesh (if present) |
