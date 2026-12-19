# WIFI_NCS – Architecture

## Components

| Component | Process | Port | Role |
|---|---|---|---|
| Mosquitto | `mosquitto.service` | 1883 (MQTT) | Broker for Wi-Fi units, the bridge, the server and the LoRa gateway bridge |
| Wi-Fi bridge | `cumanager.service` → `wifi-bridge/main.py` | – | Subscribes to `call/#` and `reset/#`, turns each message into an HTTP `PUT` on the server |
| NCS server | `nodeuimanager.service` → `server/index.js` | 8001 (HTTP + Socket.IO) | Bed state, pages, voice, report logs, reverse signalling, XMPP to central server |
| Redis | `redis-server.service` | 6379 | Persistent storage of beds, options, reminders and counters |
| TV display | Chromium kiosk | – | Opens `http://localhost:8001/` full screen |
| NCSwire / LoRa gateway bridge (optional, separate repo folder `ncs-lora`) | – | – | Publishes `mesh/nodes`, `mesh/event`, forwards LoRa calls with `rssi` |
| Central server (optional) | XMPP | 5222 | Receives every call when *Enable central* is set in Settings |

## How a call travels

1. Patient presses the **nurse** button on Wi-Fi calling unit 05.
2. The ESP publishes `call/dev05` with payload `nurse`.
3. `wifi-bridge/main.py` receives it, converts `dev05` → device `05` and calls `PUT http://localhost:8001/call/05`.
4. `server/index.js`:
   - sets bed `05` status to `1` (only if it was idle – a second press is ignored),
   - writes a JSON line to `server/logs/YYYY-MM-DD.log` (used by the Report page),
   - increments the monthly call counter and stores the call start time in Redis (`callStart:05`),
   - emits `deviceUpdate` over Socket.IO → every open page updates and the display plays the voice,
   - publishes the reverse signal on MQTT (see below),
   - if central is enabled, sends an XMPP message to `nurse@localhost` on the central server.
5. Nurse attends and presses **reset** on the unit (`reset/dev05`) or on the tablet / settings page →
   `PUT /reset/05` → status `0`, response time (TAT) averaged in Redis, `led/dev05` → `off`.

## MQTT topics

### Calling unit → Pi (handled by `wifi-bridge/main.py`)

| Topic | Payload | Server call | Bed status |
|---|---|---|---|
| `call/devNN` | `nurse` | `PUT /call/NN` | 1 |
| `call/devNN` | `toilet` | `PUT /extra1/NN` | 2 |
| `call/devNN` | `house` | `PUT /extra2/NN` | 3 |
| `call/devNN` | `pantry` | `PUT /extra3/NN` | 4 |
| `call/devNN` | `emergency` | `PUT /emergency/NN` | 5 |
| `reset/devNN` | any | `PUT /reset/NN` | 0 |
| `call/dev00` or `reset/dev00` | any | `PUT /reset/<each active bed>` | all 0 |

`NN` is `01`–`32` (the bridge accepts `dev1` and `dev01`). Payloads are case-insensitive.
`extra4` (status 6) exists on the server but has no MQTT payload; it is used from the browser caller page.

### Pi → calling units (published by `server/index.js`)

| Topic | Payload | Retained | Who listens |
|---|---|---|---|
| `devNN` and `devN` | `nurse`, `emer`, `reset` | no | Old Wi-Fi ESP firmware (legacy). toilet / house / pantry are sent as `nurse` |
| `led/devNN` | `off`, `on`, `blink` | **yes**, QoS 1 | New Wi-Fi ESP firmware and the LoRa gateway bridge. `blink` = emergency, `on` = any other call |
| `call/devN` | `nurse`, `emergency`, `toilet`, `house`, `pantry` | no | LoRa gateway bridge (downlink to LoRa unit) |
| `reset/devN` | `reset` | no | LoRa gateway bridge |
| `mesh/cmd` | `nodes`, `beacon`, `build` | no | NCSwire gateway bridge (from `PUT /mesh/cmd`) |

Notes:
- Both `dev05` and `dev5` are published, because older firmware subscribed to the unpadded form.
- When a call arrives **from the LoRa mesh** (the HTTP body contains `rssi`), the `call/` and `reset/` downlink is
  not sent back, so the LoRa unit that reported is not commanded again.
- `led/devNN` is retained, so a unit that reconnects immediately gets its bed's current LED state. When a bed is
  deleted its retained message is cleared.
- The Wi-Fi bridge itself subscribes to `call/#`, so the server's own `call/devN` downlink is also seen by the
  bridge; the server ignores a call on a bed that is already active, so this does not double-count.

### LoRa mesh → Pi

| Topic | Payload | Effect |
|---|---|---|
| `mesh/nodes` (retained) | JSON node table `{gateway, updated, nodes:{…}}` | cached, sent to browsers as `meshState` |
| `mesh/event` | JSON event | last 100 kept, sent to browsers as `meshEvent` |

## Bed status codes

| Status | Meaning | Route | LED |
|---|---|---|---|
| 0 | idle / reset | `/reset/:device` | off |
| 1 | nurse call | `/call/:device` | on |
| 2 | extra 1 (toilet) | `/extra1/:device` | on |
| 3 | extra 2 (house keeping) | `/extra2/:device` | on |
| 4 | extra 3 (pantry) | `/extra3/:device` | on |
| 5 | emergency | `/emergency/:device` | blink |
| 6 | extra 4 | `/extra4/:device` | on |

Button labels for the extras come from `options.extraText1..3` (Settings page).

## Data storage (Redis keys)

| Key | Content |
|---|---|
| `data` | JSON array of beds: `{device, room, section, status, alternate, …}` |
| `options` | JSON object of all Settings values (hospital name, logo, voice, extra texts, `escalationTime`, `notResetTime`, `escalationEmergencyNow`, `enableCentral`, `serverIp`, `userName`, `passWord`, `unitNo`, …) |
| `reminders` | JSON array of scheduled reminders |
| `TAT` | running average response time |
| `callCount`, `callCountResetMonth` | total calls this month |
| `callStart:<device>` | unix time the current call on that bed started |
| `audioOutput` | selected audio output (`tv` / `speaker` / `both`) |

`tools/factoryreset.sh` sets `data` to `[]` – this **deletes all beds**.

## Logs and report

- Every event is written by pino as one JSON line to `server/logs/YYYY-MM-DD.log` (a new file each day).
- The Report page reads them through `GET /logs` for a date range inside a rolling **90-day** window
  (`LOG_PERIOD_DAYS`). A single request may load at most 60 MB of raw log.
- **Midnight cleanup** (inside `index.js`, `DAILY_CLEANUP`): deletes log days older than 90 days, resets TAT and
  call count, drops stale `callStart:*` keys. Reboot at midnight is available but off (`reboot: false`).
- `server/cleanup-logs.sh` (cron, monthly) deletes `*.log` older than 60 days – stricter than the 90-day window;
  adjust one of them if you need the full 90 days.
- "Reset All Report Data" on the Settings page calls `DELETE /logs/all`.

## Escalation (Head nurse dashboard)

- `escalationTime` (minutes, default 2): a call not attended in this time is escalated on `/nursehead`.
- `notResetTime` (minutes, default 5): a call left un-reset this long is flagged.
- `escalationEmergencyNow` (default true): emergencies escalate immediately.

## Audio

The server plays announcements through PulseAudio (`pactl`). `GET/PUT /audio-output` selects `tv` (HDMI), `speaker`
(3.5 mm jack) or `both`; it handles both "one sink, two ports" and "two sinks" Pi images and restores the saved choice at start-up.
Voices are WAV files in `server/static/voice/` (digits in `eng/ hin/ tam/ tel/ kan/`).
