# RF Remote Nurse Call System (NCS) – Documentation

This document covers everything in `ncs-remote-rf/`: the hardware chain, the RF remote bridge, the server, every page and setting, voice announcements, audio output, reports, the HTTP API, installation, testing and troubleshooting.

This is the **433 MHz RF remote** version of the nurse call system. It shares the same server and pages as the LoRa version (`ncs-lora/`), with an RF remote bridge in place of the LoRa bridge and two extra pages (Tablet and Dashboard). Differences from the LoRa version are listed in [section 20](#20-differences-from-the-lora-version).

The ESP32 receiver firmware is **not** in this folder.

---

## Table of contents

1. [System overview](#1-system-overview)
2. [Folder layout](#2-folder-layout)
3. [How a call flows through the system](#3-how-a-call-flows-through-the-system)
4. [RF remote bridge (remote_to_backend.py)](#4-rf-remote-bridge-remote_to_backendpy)
5. [nodeUiManager (server)](#5-nodeuimanager-server)
6. [Web pages](#6-web-pages)
7. [Settings reference](#7-settings-reference)
8. [Voice announcements](#8-voice-announcements)
9. [Audio output (TV / speaker)](#9-audio-output-tv--speaker)
10. [Call report, logs and data retention](#10-call-report-logs-and-data-retention)
11. [HTTP API reference](#11-http-api-reference)
12. [Socket.IO events](#12-socketio-events)
13. [Data storage (Redis)](#13-data-storage-redis)
14. [Kiosk display and Wi-Fi watchdog](#14-kiosk-display-and-wi-fi-watchdog)
15. [system/ folder: services and cron](#15-system-folder-services-and-cron)
16. [Installing on a new Raspberry Pi](#16-installing-on-a-new-raspberry-pi)
17. [Testing and verification](#17-testing-and-verification)
18. [Troubleshooting](#18-troubleshooting)
19. [Security notes](#19-security-notes)
20. [Differences from the LoRa version](#20-differences-from-the-lora-version)
21. [Known issues and things to check](#21-known-issues-and-things-to-check)

---

## 1. System overview

Each bed has a small **3-button 433 MHz RF remote**. An **ESP32 receiver** hears the remotes and prints one line per button press on serial (115200 baud) to the Raspberry Pi. On the Pi:

- `remote_to_backend.py` turns each press into an HTTP request to the server,
- `nodeUiManager` shows the call on the wall display, tablet and nurse boards, announces it by voice, times the wait, escalates unanswered calls to the Head Nurse board, and keeps a 90-day report.

```
 RF remote (3 buttons) ──433 MHz──> ESP32 receiver(s)
                                         │ serial 115200 baud
                                         ▼
 ┌──────────────────────── Raspberry Pi ───────────────────────────┐
 │                                                                 │
 │ remote_to_backend.py ──HTTP PUT/GET──> nodeUiManager (Node.js)  │
 │  (ncs-remote service)                   port 8001               │
 │                                          │     │     │          │
 │                                     Redis│ logs/   Socket.IO    │
 │                                                      │          │
 │ Chromium kiosk (TV) ◄────── pages + live events ─────┘          │
 └─────────────────────────────────────────────────────────────────┘
                 ▲
   Tablet at the nurse station, Head Nurse PC, Dashboard, Report
```

| Component | Language | Runs as | Purpose |
|---|---|---|---|
| `remote_to_backend.py` | Python 3 | systemd `ncs-remote.service` | Reads ESP32 receiver(s), sends presses to the server |
| `nodeUiManager` | Node.js 22 (Express + Socket.IO) | systemd `nodeuimanager.service` | Server, pages, voice, report, settings |
| Redis | — | `redis-server` | Beds, options, counters, audio choice |
| `kiosk` | Bash + HTML | Desktop autostart | Opens the display full screen at boot |
| `check.sh` | Bash | cron, every minute | Restarts Wi-Fi if the network drops |

### Remote buttons

| Button | ESP32 sends | Default action | With `--button2 emergency` |
|---|---|---|---|
| 1 | `NCS,<unit>,CALL` | Nurse call | Nurse call |
| 2 | `NCS,<unit>,EMER` | **Toilet** call | **Emergency** |
| 3 | `NCS,<unit>,RESET` | Clear the call | Clear the call |

---

## 2. Folder layout

```
ncs-remote-rf/
├── README.md                       Short overview (original)
├── Documentation-Remote-RF-NCS.md  This document
├── .gitignore                      Keeps .env, node_modules/, logs/ out of git
├── nodeUiManager/
│   ├── index.js                    Server
│   ├── package.json / package-lock.json
│   ├── .env.example                Login password template
│   ├── cleanup-logs.sh             Monthly cron log cleanup
│   ├── BLANK.png
│   ├── remote/
│   │   └── remote_to_backend.py    RF remote → server bridge
│   └── static/
│       ├── index.html              Main wall display
│       ├── tablet.html             Tablet display with RESET buttons
│       ├── dash.html               Dashboard: all beds, reset, mute
│       ├── head.html               Head Nurse dashboard
│       ├── mini.html               Mini nurse board
│       ├── report.html             Report dashboard
│       ├── settings.html           Admin settings
│       ├── usersettings.html       Limited user settings
│       ├── css/ js/                Bootstrap, jQuery, jQuery-UI, Moment, Socket.IO client
│       ├── img/                    Logos, call icons, battery/signal icons
│       └── voice/                  Announcement WAV files
│           ├── eng/                Spoken 0–9, A–Z (used for numbers)
│           ├── hin/ kan/ tam/ tel/ Digits in other languages (not used by pages)
│           ├── 8bit/
│           └── *.wav               bed, room, emergency, toilet, bells 1–9, etc.
├── kiosk/
│   ├── kiosk.sh                    Boot: black screen, splash, Chromium kiosk
│   ├── index.html                  Splash page (3 s, then opens the display)
│   ├── splash.png
│   └── check.sh                    Wi-Fi watchdog
└── system/
    ├── nodeuimanager.service       systemd unit for the server
    ├── ncs-remote.service          systemd unit for the RF bridge
    └── crontab.txt                 Cron jobs for user digitech
```

Not in the repository on purpose: `nodeUiManager/.env` (passwords), `nodeUiManager/node_modules/`, `nodeUiManager/logs/` (patient call history).

---

## 3. How a call flows through the system

1. Patient presses **button 1** on remote unit 4.
2. ESP32 prints `NCS,4,CALL`.
3. `remote_to_backend.py` maps unit 4 → device `04`, checks it is not a repeat of the same press, and sends `PUT http://localhost:8001/call/04`.
4. Server checks bed `04` exists and is idle, sets status `1`, logs it, counts it, stores the call start time, and emits `deviceUpdate`.
5. Display, Tablet, Mini, Dashboard and Head Nurse pages update; Display/Tablet/Mini announce it.
6. The bridge reads the bed back (`GET /beds/04`) and logs `device 04: bed is now CALLING (nurse)`.
7. Nurse presses **button 3** on the remote, or the **RESET** button on the Tablet / Dashboard → `PUT /reset/04` → status `0`, TAT updated, cards removed, queued voice dropped.

### Status values

| Status | Meaning | Created by |
|---|---|---|
| `0` | Idle | reset |
| `1` | Nurse call | button 1 → `/call` |
| `2` | Toilet (Extra 1) | button 2 (default) → `/extra1` |
| `3` | House keeping (Extra 2) | `/extra2` (not used by remotes) |
| `4` | Pantry (Extra 3) | `/extra3` (not used by remotes) |
| `5` | Emergency | button 2 with `--button2 emergency` → `/emergency` |
| `6` | Extra 4 | `/extra4` (not used by remotes) |

Server rules:

- A new call (`call`, `extra1–4`) is accepted only when the bed is **idle**. Otherwise 400.
- `emergency` is accepted only on top of an **active** call that is not already an emergency.
- `reset` with nothing active → 400; unknown bed → 404.

---

## 4. RF remote bridge (remote_to_backend.py)

File: `nodeUiManager/remote/remote_to_backend.py`. Needs `python3-serial` and `python3-requests`.

### Input line

```
NCS,<unit>,<CALL|EMER|RESET>
```

- `unit` 1–100. Anything else the ESP32 prints (boot text, debug) is ignored.
- Baud rate is fixed at **115200**.

### Command-line options

| Option | Default | Description |
|---|---|---|
| `--remote-port PORT [PORT …]` | required | One or more ESP32 serial ports, e.g. `/dev/serial0` or `/dev/serial0 /dev/ttyUSB0` |
| `--url URL` | `http://localhost:8001` | Server address |
| `--map 1=4,2=5` | none (unit N → device N) | Map remote unit numbers to bed device numbers. Units not in the map are ignored. |
| `--button2 toilet\|emergency` | `toilet` | What button 2 does |
| `--no-emergency-from-idle` | off | With `--button2 emergency`: ignore emergency on an idle bed |

These go on the `ExecStart` line of `system/ncs-remote.service` (there is no separate config file). After changing: `sudo systemctl daemon-reload && sudo systemctl restart ncs-remote`.

### What each button does

- **CALL** → `PUT /call/<device>`.
- **EMER (toilet mode, default)** → `PUT /extra1/<device>`. Only accepted when the bed is idle; otherwise ignored and the reason logged.
- **EMER (emergency mode)** → `PUT /emergency/<device>`. If the bed is idle, the bridge first raises a nurse call and then the emergency (because the server only accepts emergency on an active call). Turn this off with `--no-emergency-from-idle`.
- **RESET** → `PUT /reset/<device>`.

### Duplicate filter

A held button repeats its code, and a broken frame can look like two presses. A line is skipped **only** if the **same unit** sent the **same button** within **0.8 s** (`DUPLICATE_WINDOW`). A different button or a different remote always goes through, so CALL → RESET → CALL quickly all work, and two remotes pressed together both count.

### Two receivers (recommended for long wards)

All remotes share one 433 MHz channel. If two remotes transmit at the same moment, one receiver hears only the stronger one. Put a second ESP32 at the other end of the ward:

```
--remote-port /dev/serial0 /dev/ttyUSB0
```

Each port is read in its own thread, and both feed the same duplicate filter, so a press heard by both receivers is sent **once**.

### Reliability behaviour

- Each HTTP request: 4 s timeout, up to **3 tries** with 1 s between. If the server is still unreachable the press is **lost** and logged as `button press LOST`.
- After a 400 the bridge asks the server why (`GET /beds/<device>`) and logs a clear reason: bed not in the list, or the bed's current status.
- If the serial port disappears, it reconnects every 5 s forever.
- DTR and RTS are held low so opening the port doesn't reset the ESP32.

### Example log

```
remote unit 4 pressed button 1 (CALL) -> device 04
device 04: CALL sent
device 04: bed is now CALLING (nurse)
remote unit 4 button 1: repeat of the same press - skipped
remote unit 4 pressed button 3 (RESET) -> device 04
device 04: RESET sent
device 04: bed is now IDLE
```

### Wiring the ESP32 to the Pi header (`/dev/serial0`)

| Pi pin | ESP32 |
|---|---|
| Pin 10 (GPIO15, RX) | TX |
| Pin 8 (GPIO14, TX) | RX (optional, not used by the script) |
| GND (e.g. pin 6) | GND |

Both run at 3.3 V logic. Enable the UART: `sudo raspi-config` → Interface Options → Serial Port → login shell **No**, hardware **Yes**, then reboot.

A second ESP32 can be plugged in by USB (`/dev/ttyUSB0`).

### Only one program may use the port

`remote_to_backend.py` must be the **only** program reading the receiver port. If something else also opens it (for example a `socat` TCP forwarder), presses are split between the two programs and some are lost.

### Run by hand

```bash
python3 remote_to_backend.py --remote-port /dev/serial0
python3 remote_to_backend.py --remote-port /dev/ttyUSB0 --map 1=4,2=5
python3 remote_to_backend.py --remote-port /dev/serial0 /dev/ttyUSB0 --button2 emergency
```

(Stop the service first: `sudo systemctl stop ncs-remote`.)

---

## 5. nodeUiManager (server)

File: `nodeUiManager/index.js`. Node.js 22, listens on **port 8001**. Main libraries: `express`, `socket.io`, `redis`, `multer`, `pino`, `dayjs`, `fast-glob`, `dotenv`.

### What it does

- Serves the pages in `static/`.
- Keeps the **bed list** and **options** in memory, saved to Redis.
- Accepts call/reset requests, enforces the call rules, sends live updates.
- Tracks **TAT** (average response time) and **call count**.
- Writes every call/reset to a daily log file (for the report).
- Daily midnight cleanup: rolling 90-day logs and counter reset.
- Switches audio output (TV / speaker / both).
- Sets the system clock and reboots the Pi from the browser.
- Basic-Auth login on protected pages.

### Startup order

1. Rolling log cleanup (no Redis needed).
2. Start the once-a-minute daily cleanup check.
3. Connect to Redis, load beds and options (defaults: 32 beds, devices 01–32 → beds 3101–3132).
4. Set every bed idle (no call survives a restart) and save.
5. Re-apply the saved audio output.

If Redis is down the server still runs on defaults and logs the error.

### Crash protection

Unhandled errors are logged as `[fatal] … system kept running` and the server keeps going. Anything with `[fatal]` in the log is a bug worth fixing.

### Logins

`nodeUiManager/.env`:

```
ADMIN_PASS=your_admin_password
USER_PASS=your_user_password
```

Usernames are `admin` and `user`. The browser shows a standard login box.

**Public (no login):** `/`, `/index.html`, `/tablet*`, `/nursehead*`, `/css/*`, `/js/*`, `/img/*`, `/voice/*`, `/socket.io/*`, `GET /options`, `/beds*`, `/call*`, `/reset*`, `/extra*`, `/emergency*`, `/reboot`, any `*.png` / `*.jpg`.

Everything else needs `admin` or `user`. `PUT /cleanup/run` is admin-only.

---

## 6. Web pages

All at `http://<pi-ip>:8001/...`

| Page | Address | Login | Typical use |
|---|---|---|---|
| Main display | `/` | No | TV at the nurse station |
| **Tablet** | `/tablet` | No | Tablet at the nurse station – reset calls by touch |
| **Dashboard** | `/dash.html` | Yes | All beds with status, reset, mute |
| Head Nurse | `/nursehead` | No | Head nurse PC |
| Head Nurse (file) | `/head.html` | Yes | — |
| Mini board | `/mini.html` | Yes | Small screens |
| Report | `/report.html` | Yes | Admin / quality |
| Settings | `/settings` | Yes (admin) | Installer / admin |
| User settings | `/usersettings` | Yes | Ward in-charge |
| Reboot | `/reboot` | No | Reboots the Pi (60 s countdown page) |
| Audio diagnostics | `/audio-output/debug` | Yes | Sound problems |

### 6.1 Main display (`index.html`)

- Header (title, top logo) and footer (bottom logo, date/clock, TAT, call count).
- One card per call: colour and icon by type, bed number, Room/Ward, running timer.
- **Dynamic** mode shows only beds with calls; **static** mode draws all beds and lights the calling one.
- Overflow queue when more calls than fit.
- **Delay time**: card flashes once open longer than the set minutes.
- **Repeat the call** every 30 s (or bell only).
- Survives refresh (cards restored without replaying voice) and re-skins live when settings are saved.
- RF remotes send no battery or signal level, so those icons don't appear on cards.

### 6.2 Tablet display (`tablet.html`)

Same board as the main display, made for a touch tablet:

- Each active call has a **red round RESET button**. Tapping it sends `PUT /reset/<device>` immediately. On failure the button shakes and turns grey.
- **Sound engine for tablets**: all voice clips are downloaded and decoded in advance (Web Audio), so the first announcement isn't silent or late.
- Tablet browsers block sound until the screen is touched. Instead of dropping announcements, the page shows **"Tap anywhere to turn on sound"** and plays everything waiting after one tap. In a kiosk browser with autoplay allowed, no tap is needed.
- Add `?debug=1` to the address (`/tablet?debug=1`) to show an on-screen audio log.

### 6.3 Dashboard (`dash.html`)

Grid of **all beds** (active first):

- Each card: bed, room, section, status badge (Idle / Nurse Call / Toilet / Extra / EMERGENCY), **Reset** and **Details** buttons.
- Top bar: TAT and call count, **Mute** (silences the announcement queue on all displays; emergencies continue), **Refresh**, **Reset All** (resets every active bed).
- **Search** by bed number.
- Updates live via Socket.IO.

### 6.4 Head Nurse dashboard (`head.html`)

Shows only calls not answered in time:

- Listed after **Escalation time** (default 2 min); flagged **NOT RESET** after **Not-reset warning** (default 5 min).
- Emergencies listed immediately if *Show emergency immediately* is on.
- Timers count from the real call start and survive a page refresh. Re-checks the server every 60 s.

### 6.5 Mini board (`mini.html`)

Compact grid of active calls with its own announcements.

### 6.6 Report (`report.html`)

- From/To date range within the last 90 days; quick buttons Today, Yesterday, Last 7 Days, Last 30 Days, This Month.
- Totals and a tile per call type.
- Filters: Room/Ward (All, All Rooms, Nil, one room), Bed, Call type.
- Table: S.No, Date, Bed, Room/Ward, Called From, Call Type, Called, Reset, Waiting Time; paginated.
- **Download as CSV**. **Restarts** list.
- Ranges over 60 MB of logs are refused with a message (choose a shorter period).

### 6.7 Settings (`settings.html`)

Tabs: **Options**, **Beds**, **Images**, **Audio**. See section 7.

### 6.8 User settings (`usersettings.html`)

Delay time, date & time, reset counters (TAT / total calls), view call report.

---

## 7. Settings reference

### 7.1 Options tab

| Setting | Key | Effect |
|---|---|---|
| Title | `title` | Header text; spaces kept, Enter = new line |
| Top bar gradient / single colour, text colour | `topBarBackground`, `topBarTextColor` … | Header look |
| Bottom bar background / text colour | `bottomBarBackground`, `bottomBarTextColor` | Footer look |
| Header / Footer text size | `headerTextSize`, `footerTextSize` | 1–12 (% of screen width), default 4 |
| Top / Bottom logo | `topLogo`, `bottomLogo` | Files in `static/img/` |
| Nurse Call / Emergency colour | `nurseCallColor`, `emergencyColor` | Card colours |
| Toilet / House Keeping / Pantry colour | `extraColor1..3` | Card colours |
| Dark card shade | `darkCards` | Darker card style |
| Enable delay time / Delay Time | `delayTimeEnable`, `delayTime` | Flash cards after N minutes |
| Escalation time | `escalationTime` | Minutes before a call shows on Head Nurse board |
| Not-reset warning | `notResetTime` | Minutes before NOT RESET flag |
| Show emergency immediately | `escalationEmergencyNow` | Emergencies skip escalation wait |
| Dynamic | `dynamic` | Only active calls vs all beds |
| Announce Room/Ward Name | `sectionAnnounce` | Say room before the call |
| Bed / Room-Ward / Emergency audio | `unitAudio`, `sectionAudio`, `emergencyAudio` | Prefix voice files |
| **Bed call: play Bed Audio only** | `unitAudioOnly` | A nurse call plays **only** the Bed Audio file (e.g. a bell) – no room, no "Bed", no number. Pick a bell in *Bed Audio*. |
| Bed / Room-Ward text | `unitText`, `sectionText` | Labels |
| Toilet / House Keeping / Pantry text, audio, icon, hide | `extraText1..3`, `extraAudio1..3`, `extraIcon1..3`, `hideExtra1..3` | Per extra call type |
| Nurse Call / Emergency icon | `nurseCallIcon`, `emergencyIcon` | Card icons |
| Card Size | `cardSize` | Card size |
| Repeat the call / Repeat Bell only | `callRepeat`, `callRepeatBell` | Re-announce every 30 s |
| Emergency Bypass | `emergencyBypass` | Every call announced like an emergency (repeating) |
| Enable TAT and Call count | `enableTat` | Footer TAT and count |
| Enable Date and time display | `enableDt` | Footer clock |
| TAT Bar Background | `tatBackground` | TAT box colour |
| Reset All Report Data | — | Deletes **all** call logs (one confirmation, cannot be undone) |

Saving options also sets the Pi clock from the browser's time (`sudo date -s`, `sudo hwclock -w`).

### 7.2 Beds tab

One entry per remote:

| Field | Key | Description |
|---|---|---|
| Device | `device` | 2-digit number = remote unit number (or the `--map` target) |
| Bed | `room` | Bed number shown and spoken |
| Room/Ward | `section` | Room/ward name |
| Toilet / House Keeping / Pantry | `toilet`, `hKeeping`, `pantry` | Name shown for those call types from this unit |
| Per-bed icons | `nurseIcon`, `toiletIcon`, `hKeepingIcon`, `pantryIcon` | Override global icons |

Adding, editing or deleting a bed clears all active calls and updates every screen.

**Every remote needs a bed with the matching Device number**, otherwise the bridge logs `NOT in the bed list`.

### 7.3 Images and Audio tabs

- Upload by drag and drop; rename; delete. Files go to `static/img/` and `static/voice/`. Use WAV for voices.
- Audio tab: output **TV** or **Normal Speaker**, Test sound, re-detect devices, reboot.

---

## 8. Voice announcements

Announcements are played by the browser on each display (main, tablet, mini). The kiosk starts Chromium with autoplay allowed.

### Normal call

```
[Room/Ward voice + room characters]   if "Announce Room/Ward Name" on
Type voice                            Bed / Toilet / House keeping / Pantry
Number                                each character from voice/eng/<char>.wav
```

Example: bed 3104, nurse call → `bed.wav`, `3`, `1`, `0`, `4`.

- **Bed Audio only** on: a nurse call plays only the Bed Audio file.
- **Muted bed** (`muteBed`): type voice skipped, number still spoken.

### Emergency

`emergency.wav` + number in a separate priority queue that **repeats round-robin** until reset. An emergency arriving interrupts the normal announcement.

### Queue rules

- Emergencies first.
- Reset removes all queued voice for that bed.
- Mute (Dashboard or `PUT /mute`) clears the normal queue.

### Voice files

- `voice/eng/0–9.wav`, `A–Z.wav`: numbers and letters.
- Bells: `bell1.wav`, `bell2.wav`, `bell4.wav`–`bell9.wav`, `mixkit-home-standard-ding-dong-109.wav` – useful with *Bed Audio only*.
- `bed.wav`, `room.wav`, `emergency.wav`, `toilet.wav`, `Pantry.wav`, `House keeping.wav`, billing/lab/sample-collection prompts, etc.
- `hin/`, `kan/`, `tam/`, `tel/` exist but no page uses them yet.

---

## 9. Audio output (TV / speaker)

Settings → Audio offers **TV** (HDMI) and **Normal Speaker** (3.5 mm jack). The choice is saved in Redis and re-applied at boot.

The server copes with the different ways a Pi exposes sound (separate sinks, one sink with two ports, or plain ALSA), unmutes and sets volume, moves Chromium's already-open streams, and stops PulseAudio from sending Chromium back to HDMI.

- The **Both together** button and the diagnostics link were removed from this page on request. The server still supports both: `PUT /audio-output {"output":"both"}` works, and `/audio-output/debug` can be opened directly.
- Recommended permanent fix in `/etc/pulse/default.pa`:
  ```
  load-module module-stream-restore restore_device=false
  ```
- The code assumes PulseAudio runs as `digitech` with uid `1000` (`PA_USER`, `PA_UID` in `index.js`).
- **Test Sound** uses `paplay`, not Chromium – confirm with a real remote press.

---

## 10. Call report, logs and data retention

- Logs: `nodeUiManager/logs/YYYY-MM-DD.log`, new file each day, JSON lines.
- Events: `call`, `extra1`–`extra4`, `emergency`, `reset`, `restart`, `audioOutput`, `dailyCleanup`, hourly `connections`, errors.
- **Rolling 90 days** (`LOG_PERIOD_DAYS`): older files deleted at midnight and at startup.
- **Reset All Report Data** deletes everything at once.
- `DELETE /logs?days=N` keeps the last N days.
- Monthly cron `cleanup-logs.sh` deletes logs older than **60 days** (see Known issues).

### Midnight cleanup (`DAILY_CLEANUP` in `index.js`)

| Flag | Default | Effect |
|---|---|---|
| `enabled` | `true` | On/off |
| `resetCounters` | `true` | Reset TAT and call count nightly |
| `reboot` | `false` | Reboot at midnight (skipped if a call is active) |

Run by hand: `curl -u admin:PASSWORD -X PUT http://localhost:8001/cleanup/run`

### TAT

On reset: `Tc = now − callStart`; `TAT = (previous TAT + Tc) / 2`. Call count also resets when the month changes.

---

## 11. HTTP API reference

Base `http://<pi-ip>:8001`.

### Calls (public)

| Method | Path | Success | Failure |
|---|---|---|---|
| PUT | `/call/:device` | 200 | 400 busy |
| PUT | `/extra1/:device` … `/extra4/:device` | 200 | 400 busy |
| PUT | `/emergency/:device` | 200 | 400 no active call |
| PUT | `/reset/:device` | 200 | 400 nothing active, 404 unknown |
| PUT | `/mute` | 200 | — |

### Beds

| Method | Path | Notes |
|---|---|---|
| GET | `/beds` | All beds; active ones include `callStart` |
| GET | `/beds/:device` | One bed or 404 (the RF bridge uses this) |
| POST | `/beds` | Add (`device`, `room` required) |
| PUT | `/beds/:device` | Update |
| DELETE | `/beds/:device` | Remove |

### Options, user settings, report

| Method | Path | Notes |
|---|---|---|
| GET | `/options` | Public |
| PUT | `/options` | Login; optional `clientTimestamp` sets clock |
| PUT | `/usersettings` | `delayTime`, `dateTime`, `resetTAT`, `resetTotalCalls`, `readReport` |
| GET | `/report/window` | Allowed date range |
| GET | `/logs?startDate=&endDate=` | Log entries; 413 if too large |
| DELETE | `/logs/all` | Wipe all logs |
| DELETE | `/logs?days=N` | Keep last N days |
| PUT | `/cleanup/run` | Admin only |

### Files, audio, system

| Method | Path | Notes |
|---|---|---|
| GET | `/getImages`, `/getVoices` | Lists |
| POST | `/addImage` (`image`), `/addVoice` (`voice`) | Upload |
| PUT | `/renameImage/:old`, `/renameVoice/:old` | `{"newName":"…"}` |
| DELETE | `/deleteImage/:f`, `/deleteVoice/:f` | Delete |
| GET/PUT | `/audio-output` | `{"output":"tv"\|"speaker"\|"both"}` |
| PUT | `/audio-output/detect`, `/audio-output/test` | Re-detect / test |
| GET | `/audio-output/debug` | Diagnostics |
| GET | `/reboot` | Reboot |

### Examples

```bash
curl -X PUT http://localhost:8001/call/04
curl -X PUT http://localhost:8001/extra1/04
curl -X PUT http://localhost:8001/reset/04
curl http://localhost:8001/beds/04
```

---

## 12. Socket.IO events

| Event | Payload | When |
|---|---|---|
| `deviceUpdate` | `{device, status, bed, section, callStart?, TAT, callCount}` | Call, emergency, reset |
| `bedsUpdate` | bed list | Beds changed |
| `optionsUpdate` | options | Options saved |
| `mute` | `{}` | Mute pressed |
| `audioOutputChanged` | `{output, sink}` | Output switched |
| `countersReset` | `{TAT, callCount}` | Nightly cleanup |
| `message` | any | Re-broadcast |

---

## 13. Data storage (Redis)

| Key | Content |
|---|---|
| `data` | Bed list (JSON) |
| `options` | Options (JSON) |
| `TAT`, `callCount`, `callCountResetMonth` | Counters |
| `callStart:<device>` | Call start (unix seconds) |
| `audioOutput` | `tv` / `speaker` / `both` |

Backup / restore:

```bash
redis-cli GET data    > beds-backup.json
redis-cli GET options > options-backup.json
redis-cli SET data    "$(cat beds-backup.json)"
redis-cli SET options "$(cat options-backup.json)"
sudo systemctl restart nodeuimanager
```

---

## 14. Kiosk display and Wi-Fi watchdog

- **kiosk.sh**: black background, screen saver off, splash with `feh`, then Chromium in kiosk/incognito mode with autoplay allowed, opening `/home/digitech/index.html`.
- **kiosk/index.html**: shows `splash.png` for 3 s, then opens `http://localhost:8001`.
- Autostart (Bullseye): add `@bash /home/digitech/kiosk.sh` to `~/.config/lxsession/LXDE-pi/autostart`.
- **check.sh**: every minute pings `192.168.0.1`; if no reply, restarts `wlan0`. Edit `GATEWAY` / `INTERFACE` per site. Needs `net-tools` (`ifconfig`).

For the Tablet page on an Android tablet, use a kiosk browser app that allows autoplay, or tap the screen once after opening.

---

## 15. system/ folder: services and cron

### nodeuimanager.service

Runs `/home/digitech/.nvm/versions/node/v22.12.0/bin/node /home/digitech/nodeUiManager/index.js` as `digitech`, needs Redis, restarts automatically. Update the Node path if you install another version.

### ncs-remote.service

```ini
[Service]
User=digitech
WorkingDirectory=/home/digitech/nodeUiManager/remote
ExecStart=/usr/bin/python3 /home/digitech/nodeUiManager/remote/remote_to_backend.py --remote-port /dev/serial0
Restart=always
RestartSec=3
```

Add bridge options (`--map`, `--button2`, a second port) to `ExecStart`. User `digitech` must be in the `dialout` group.

### crontab.txt

```
* * * * *   /home/digitech/check.sh >> /dev/null
30 0 1 * *  /home/digitech/nodeUiManager/cleanup-logs.sh >> /home/digitech/nodeUiManager/logs/cleanup.log 2>&1
```

---

## 16. Installing on a new Raspberry Pi

Target: Raspberry Pi OS **Bullseye** (desktop), user **`digitech`** (uid 1000).

```bash
# 1. Packages
sudo apt update
sudo apt install -y redis-server python3-serial python3-requests chromium-browser feh git net-tools
sudo systemctl enable --now redis-server
sudo usermod -aG dialout digitech

# 2. Node.js 22
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
source ~/.bashrc
nvm install 22.12.0

# 3. Code
cd /home/digitech
git clone https://github.com/Infra-DigiTech-Private-Limited/nurse_call_system.git
SW=/home/digitech/nurse_call_system/ncs-remote-rf

cp -r $SW/nodeUiManager /home/digitech/
cp $SW/kiosk/* /home/digitech/
chmod +x /home/digitech/kiosk.sh /home/digitech/check.sh /home/digitech/nodeUiManager/cleanup-logs.sh
cd /home/digitech/nodeUiManager && npm install

# 4. Passwords
cp .env.example .env
nano .env                      # ADMIN_PASS, USER_PASS

# 5. Serial port for the ESP32 on the header
sudo raspi-config              # Interface Options > Serial Port: shell No, hardware Yes

# 6. Services
sudo cp $SW/system/*.service /etc/systemd/system/
sudo nano /etc/systemd/system/ncs-remote.service   # ports, --map, --button2
sudo systemctl daemon-reload
sudo systemctl enable --now nodeuimanager ncs-remote

# 7. Cron
crontab $SW/system/crontab.txt

# 8. Kiosk autostart
mkdir -p ~/.config/lxsession/LXDE-pi
cp /etc/xdg/lxsession/LXDE-pi/autostart ~/.config/lxsession/LXDE-pi/ 2>/dev/null
echo "@bash /home/digitech/kiosk.sh" >> ~/.config/lxsession/LXDE-pi/autostart

sudo reboot
```

### Passwordless sudo (only if removed from the image)

```
# sudo visudo -f /etc/sudoers.d/ncs
digitech ALL=(root) NOPASSWD: /usr/sbin/reboot, /usr/bin/date, /usr/sbin/hwclock, /usr/sbin/ifconfig
```

### First configuration

1. `http://<pi-ip>:8001/settings` → login `admin`.
2. **Beds**: one entry per remote, Device = remote unit number. Remove unused sample beds.
3. **Options**: title, logos, colours, texts, escalation times, *Bed Audio only* if wanted.
4. **Audio**: TV or Normal Speaker; confirm with a real remote press.
5. Open `/tablet` on the nurse station tablet and tap once to enable sound.

### Updating

```bash
cd /home/digitech/nurse_call_system && git pull
SW=/home/digitech/nurse_call_system/ncs-remote-rf
cp $SW/nodeUiManager/index.js /home/digitech/nodeUiManager/
cp $SW/nodeUiManager/static/*.html /home/digitech/nodeUiManager/static/
cp $SW/nodeUiManager/remote/remote_to_backend.py /home/digitech/nodeUiManager/remote/
cd /home/digitech/nodeUiManager && npm install
sudo systemctl restart nodeuimanager ncs-remote
```

Don't overwrite `.env`, `logs/` or uploaded images/voices.

---

## 17. Testing and verification

```bash
systemctl status redis-server nodeuimanager ncs-remote
sudo journalctl -u ncs-remote -f          # every press and the bed's new state
sudo journalctl -u nodeuimanager -f
tail -f /home/digitech/nodeUiManager/logs/$(date +%F).log

# Without a remote (bed 04 must exist):
curl -X PUT http://localhost:8001/call/04
curl -X PUT http://localhost:8001/reset/04

# Raw receiver output (stop the service first)
sudo systemctl stop ncs-remote
python3 -m serial.tools.miniterm /dev/serial0 115200
sudo systemctl start ncs-remote
```

Site checklist:

- [ ] Every remote's button 1 shows the right bed
- [ ] Button 2 gives toilet (or emergency, if configured)
- [ ] Button 3 clears the call
- [ ] Tablet RESET button clears the call
- [ ] Voice plays on the chosen output and on the tablet
- [ ] Head Nurse board lists a call after the escalation time
- [ ] Two remotes pressed together both register (if two receivers are fitted)
- [ ] Report shows today's calls
- [ ] Everything comes back after a power cut

---

## 18. Troubleshooting

| Symptom | Check |
|---|---|
| Nothing in `journalctl -u ncs-remote` when pressing | Wiring, UART enabled, correct `--remote-port`, `dialout` group; check raw output with miniterm. Remote battery. |
| `remote receiver lost` repeating | Port wrong/missing; ESP32 not powered. |
| `NOT in the bed list` | Add a bed with that Device number, or fix `--map`. |
| `remote unit N is not in --map; ignored` | Add the unit to `--map`. |
| `TOILET call ignored (bed status is 1)` | Toilet is only accepted on an idle bed – normal. |
| `button press LOST` | Server was down >~15 s; check `nodeuimanager` and Redis. |
| Some presses missing | Another program reading the same port (e.g. `socat`) – stop it. Two remotes at once – add a second receiver. |
| One press makes two calls | Should not happen within 0.8 s; check for two bridges running. |
| No sound on tablet | Tap the screen once; check tablet volume; try `/tablet?debug=1`. |
| Sound on TV instead of speaker | Audio tab; apply `restore_device=false`; `/audio-output/debug`. |
| Display blank after boot | `nodeuimanager` running? `kiosk.sh` in autostart? |
| Dashboard asks for login | Expected; use `admin` or `user`. |
| Wrong times in report | Set clock from Settings/User settings, or enable NTP. |
| Head Nurse page unstyled | Needs internet for Bootstrap (see Known issues). |

---

## 19. Security notes

- No HTTPS; Basic Auth passwords travel in plain text. Keep the Pi on an isolated network.
- `/beds*` is public, so anyone on the network can add/edit/delete beds (needed only for `GET` by the bridge).
- `/reboot` is public.
- `/tablet` is public and can reset any call. The call/reset routes themselves are public too.
- `DELETE /logs/all` is allowed for both `admin` and `user`.
- RF remotes have no pairing/encryption: any 433 MHz transmitter sending the same code format is accepted.
- Change the default passwords in `.env`; never commit `.env`. Call logs stay on the Pi.

---

## 20. Differences from the LoRa version

| Area | LoRa (`ncs-lora`) | RF remote (`ncs-remote-rf`) |
|---|---|---|
| Radio | LoRa units + boosters → Arduino gateway | 433 MHz 3-button remotes → ESP32 receiver(s) |
| Serial | 9600 baud, `CODE,bed,rssi,battery` | 115200 baud, `NCS,unit,ACTION` |
| Bridge | `ncs-bridge/ncs_bridge.py`, queue + 5 retries, config in `/etc/ncs-bridge.conf` | `nodeUiManager/remote/remote_to_backend.py`, 3 retries, options on `ExecStart`, multi-receiver, `--map`, `--button2` |
| Service | `ncs-bridge.service` | `ncs-remote.service` |
| Call types from devices | Nurse, Emergency, Extra 1–3, Reset | Nurse, Toilet *or* Emergency, Reset |
| Battery / signal on cards | Yes | No |
| Extra pages | — | `/tablet` (touch reset), `/dash.html` (all beds) |
| Settings | Per-bed display name, voice, "number to say", mute | "Bed call: play Bed Audio only"; no per-bed voice/name fields |
| Audio tab | TV / Speaker / Both + diagnostics link | TV / Speaker only (server still supports Both) |
| Firmware in repo | Yes (`firmware/`) | No |

---

## 21. Known issues and things to check

1. **Log retention conflict**: server keeps 90 days, but `cleanup-logs.sh` (monthly cron) deletes logs older than 60 days. Change `-mtime +60` to `+90`, or remove the cron line.
2. **Mute bed has no checkbox**: the bed form still saves `muteBed`, but the checkbox was removed from `settings.html`, so editing a bed clears any mute set earlier and it can't be turned on from the page.
3. **Emergency from idle counts twice**: with `--button2 emergency`, an emergency on an idle bed raises a call first, so the call count increases by 2.
4. **Presses can be lost** if the server is unreachable for more than about 15 s (3 tries); unlike the LoRa bridge there is no queue.
5. **README install paths**: `README.md` assumes the repo is cloned as `ncs-remote-rf`. In this repository the folder is `nurse_call_system/ncs-remote-rf` – use the steps in section 16.
6. **Head Nurse page** loads Bootstrap from the internet; offline it looks unstyled. Point it to the local `css/bootstrap.css`.
7. **kiosk.sh** opens `file://home/digitech/index.html` (two slashes); the standard form is `file:///home/digitech/index.html`.
8. Page titles in `index.html`, `mini.html`, `usersettings.html` say "Sakra Hospital"; change per site.
9. Regional language digit folders are not used by any page.
10. `nodeuimanager.service` mentions RabbitMQ and `package.json` has unused packages – harmless.
11. `check.sh` has a fixed router IP `192.168.0.1`.
12. ESP32 receiver firmware is not in this folder – keep it under version control somewhere.
