# HUB_NCS – Architecture

## Components

| Component | Service | Port | Role |
|---|---|---|---|
| socat | `socat-ttyS0.service` | TCP 1234 | `socat TCP-LISTEN:1234,fork,reuseaddr /dev/ttyS0,raw,echo=0,b2400` – exposes the serial port as a TCP socket |
| Hub bridge | `ncswire.service` → `hub-bridge/main.py` | – | Connects to `localhost:1234`, parses frames, sends HTTP `PUT` to the server |
| NCS server | `nodeuimanager.service` → `server/index.js` | 8001 | Bed state, pages, voice, report logs, optional XMPP / MQTT |
| Redis | `redis-server.service` | 6379 | Beds, options, reminders, counters |
| TV display | Chromium kiosk | – | `http://localhost:8001/` full screen |

## Hub serial frames

2400 baud, 8N1, ASCII. Sent by the hub firmware (`MVV1.ASM` = panel 01, `MVV12.ASM` = panel 02).

| Frame | Meaning | Example |
|---|---|---|
| `*GGTDD#` | Call. `GG` = panel/hub 01–99, `T` = type letter, `DD` = bed on that hub 01–28 | `*01R07#` = nurse call, hub 1 bed 7 |
| `-GGDD#` | Reset | `-0107#` = reset hub 1 bed 7 |

| Letter | Call type | Server route | Bed status |
|---|---|---|---|
| `R` | Nurse call | `PUT /call/NN` | 1 |
| `T` | Toilet (extra 1) | `PUT /extra1/NN` | 2 |
| `H` | House keeping (extra 2) | `PUT /extra2/NN` | 3 |
| `P` | Pantry (extra 3) | `PUT /extra3/NN` | 4 |
| `E` | Emergency | `PUT /emergency/NN` | 5 |
| `M` | Maintenance (extra 4) | `PUT /extra4/NN` | 6 |
| reset frame | Reset | `PUT /reset/NN` | 0 |

## Bed numbering

The bridge turns the hub's panel + bed into one server device number:

```
device = (GG - 1) × 28 + DD        (zero-padded to 2 digits)
```

| Hub | Frame bed `DD` | Server device |
|---|---|---|
| Hub 1 (panel 01) | 01 – 28 | `01` – `28` |
| Hub 2 (panel 02) | 01 – 28 | `29` – `56` |

Beds in Settings must use exactly these device numbers. `DD` outside 1–28 or `GG` = 00 is ignored and logged.

For 56 beds the two hubs are wired to the STM32 Blue Pill combiner (hub 1 on USART2 PA2/PA3, hub 2 on USART3
PB10/PB11, Pi on USART1 PA9/PA10). The combiner forwards frames unchanged; the panel number in the frame tells
the hubs apart. See [../../README.md](../../README.md).

## Hub bridge (`hub-bridge/main.py`) in detail

- **Strict frame matching** – regex `\*(\d{2})([REPTHM])(\d{2})#|-(\d{2})(\d{2})#`. Anything else is logged as
  `discarded garbage` and the reader re-syncs on the next `*` or `-`. A partial frame split across two TCP reads is
  kept until the rest arrives (max 7 bytes).
- **Duplicate filter** – the same (device, call type) within **5 s** (`COOLDOWN`) is ignored, because the hub
  repeats frames while a line is active. If the HTTP request fails the entry is cleared so the next press retries.
- **HTTP in a worker thread** – one keep-alive session to `127.0.0.1:8001`, 3 s timeout, so a slow server never
  blocks reading the serial stream.
- **Reconnect** – if socat is down or the socket closes, retry every 2 s.
- **Log** – `hub_bridge.log` (in the bridge's working folder), rotating 1 MB × 4. Every `RAW` chunk, parsed frame,
  HTTP result and time taken is logged, so a wrong call type can be traced to the hub or the bridge.

Typical log lines:

```
10:42:05.118 RAW b'*01R07#'
10:42:05.119 frame *01R07# -> call device 07
10:42:05.141 PUT http://127.0.0.1:8001/call/07 -> 200 in 22 ms (frame *01R07#)
```

## Server behaviour

- A call is accepted only when the bed is idle (status 0); a second call on an active bed returns 400.
- **Emergency** (`E`) only upgrades an **already active** call on that bed to status 5.
- **Reset** clears the call; if a reminder is also active on the bed, a second reset clears the reminder.
- Each event: JSON line in `server/logs/YYYY-MM-DD.log`, Socket.IO `deviceUpdate` to every page, voice
  announcement on the display, optional XMPP message to a central server (`options.enableCentral`).
- MQTT (optional, `mqtt://localhost`): the server publishes `devN` (`nurse`/`emer`/`reset`), `call/devN` and
  `reset/devN`, and relays `mesh/nodes` / `mesh/event` for a LoRa mesh dashboard. Not needed for the wired hub.

## Redis keys

| Key | Content |
|---|---|
| `data` | JSON array of beds `{device, room, section, status, …}` |
| `options` | Settings (hospital name, logo, voices, extra texts, escalation times, central server, …) |
| `reminders` | Scheduled reminders |
| `TAT` | Average response time |
| `callCount`, `callCountResetMonth` | Calls this month |
| `callStart:<device>` | Start time of the active call |
| `audioOutput` | `tv` / `speaker` / `both` |

## Logs and report

- Server: one JSON line per event in `server/logs/YYYY-MM-DD.log`, rolling **90-day** window
  (`LOG_PERIOD_DAYS`), max 60 MB loaded per report request.
- Midnight cleanup (`DAILY_CLEANUP` in `index.js`): deletes log days older than 90, resets TAT and call count,
  drops stale `callStart:*` keys. Midnight reboot available but off.
- Bridge: `hub-bridge/hub_bridge.log` (rotating). Service output also in `journalctl -u ncswire`.
