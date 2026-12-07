# LoRa Nurse Call System (NCS) – Raspberry Pi Software Documentation

This document covers everything in `ncs-lora/raspberry-pi-software/`: what each part does, how they talk to each other, how to install a new Pi, every page and setting, the HTTP API, data storage, logs, audio, and troubleshooting.

The Arduino firmware (`ncs-lora/firmware/`) is documented separately.

---

## Table of contents

1. [System overview](#1-system-overview)
2. [Folder layout](#2-folder-layout)
3. [How a call flows through the system](#3-how-a-call-flows-through-the-system)
4. [ncs-bridge (LoRa gateway reader)](#4-ncs-bridge-lora-gateway-reader)
5. [nodeUiManager (server)](#5-nodeuimanager-server)
6. [Web pages](#6-web-pages)
7. [Settings reference](#7-settings-reference)
8. [Voice announcements](#8-voice-announcements)
9. [Audio output (TV / speaker / both)](#9-audio-output-tv--speaker--both)
10. [Call report, logs and data retention](#10-call-report-logs-and-data-retention)
11. [HTTP API reference](#11-http-api-reference)
12. [Socket.IO events](#12-socketio-events)
13. [Data storage (Redis)](#13-data-storage-redis)
14. [Kiosk display and Wi-Fi watchdog](#14-kiosk-display-and-wi-fi-watchdog)
15. [system/ folder: services, config, cron](#15-system-folder-services-config-cron)
16. [Installing on a new Raspberry Pi](#16-installing-on-a-new-raspberry-pi)
17. [Testing and verification](#17-testing-and-verification)
18. [Troubleshooting](#18-troubleshooting)
19. [Security notes](#19-security-notes)
20. [Known issues and things to check](#20-known-issues-and-things-to-check)

---

## 1. System overview

The nurse call system lets patients press a battery-powered LoRa calling unit at the bed, toilet or other point. The call is carried by radio (optionally through boosters) to a LoRa gateway (Arduino) plugged into the Raspberry Pi. The Pi then:

- shows the call as a card on the wall display (TV) and nurse boards,
- announces it by voice (e.g. "Bed – 1 – 8"),
- times how long the patient waits,
- escalates calls not answered in time to the Head Nurse dashboard,
- keeps a 90-day call report.

```
 Calling unit ──LoRa──> (Booster) ──LoRa──> Gateway (Arduino)
                                              │ serial 9600 baud
                                              ▼
 ┌──────────────────── Raspberry Pi ─────────────────────────┐
 │                                                           │
 │  ncs-bridge (Python)  ──HTTP PUT──>  nodeUiManager (Node) │
 │                                        port 8001          │
 │                                        │   │   │          │
 │                                   Redis│   │logs/  Socket.IO
 │                                        ▼   ▼      │       │
 │                                                    ▼       │
 │  Chromium kiosk (TV)  ◄──────── web pages + live events   │
 └───────────────────────────────────────────────────────────┘
                     ▲
     Nurse station PCs / tablets on the same network
     (Head nurse board, mini board, report, settings)
```

| Component | Language | Runs as | Purpose |
|---|---|---|---|
| `ncs-bridge` | Python 3 | systemd `ncs-bridge.service` | Reads gateway lines from serial, sends them to the server |
| `nodeUiManager` | Node.js 22 (Express + Socket.IO) | systemd `nodeuimanager.service` | Server, web pages, voice, report, settings |
| Redis | — | `redis-server` | Stores beds, options, counters, audio choice |
| `kiosk` | Bash + HTML | Desktop autostart | Opens the display full screen at boot |
| `check.sh` | Bash | cron, every minute | Restarts Wi-Fi if the network drops |

---

## 2. Folder layout

```
raspberry-pi-software/
├── ncs-bridge/
│   └── ncs_bridge.py            LoRa gateway → server bridge
├── nodeUiManager/
│   ├── index.js                 Server (all routes, logic, audio, cleanup)
│   ├── package.json / package-lock.json
│   ├── .env.example             Template for login passwords
│   ├── cleanup-logs.sh          Monthly cron log cleanup
│   ├── BLANK.png
│   └── static/                  Everything served to browsers
│       ├── index.html           Main wall display
│       ├── head.html            Head Nurse dashboard
│       ├── mini.html            Mini nurse board
│       ├── report.html          Report dashboard
│       ├── settings.html        Admin settings
│       ├── usersettings.html    Limited user settings
│       ├── css/ js/             Bootstrap, jQuery, jQuery-UI, Moment, Socket.IO client
│       ├── img/                 Logos, call-type icons, battery/signal icons
│       └── voice/               Announcement WAV files
│           ├── eng/             Spoken 0–9 and A–Z (used for numbers)
│           ├── hin/ kan/ tam/ tel/   Digits in Hindi, Kannada, Tamil, Telugu
│           ├── 8bit/
│           └── *.wav            bed, room, emergency, toilet, pantry, bells, etc.
├── kiosk/
│   ├── kiosk.sh                 Boot script: black screen, splash, Chromium kiosk
│   ├── index.html               Splash page (3 s logo, then opens the display)
│   ├── splash.png
│   └── check.sh                 Wi-Fi watchdog
└── system/
    ├── nodeuimanager.service    systemd unit for the server
    ├── ncs-bridge.service       systemd unit for the bridge
    ├── ncs-bridge.conf          Bridge settings (→ /etc/ncs-bridge.conf)
    └── crontab.txt              Cron jobs for user digitech
```

Not in the repository on purpose (see `.gitignore` in `ncs-lora/`):

- `nodeUiManager/.env` – real passwords.
- `nodeUiManager/node_modules/` – rebuilt by `npm install`.
- `nodeUiManager/logs/` – call history (patient data). Stays on the Pi only.

---

## 3. How a call flows through the system

1. Patient presses the button on a calling unit. The unit sends a LoRa packet.
2. The gateway prints one line on serial, e.g. `NURSE,18,65,87` (code, bed/device number, −RSSI, battery %).
3. `ncs-bridge` parses the line, ignores duplicates within 3 s, and sends `PUT http://localhost:8001/call/18` with body `{"rssi": -65, "battery": 87}`.
4. `nodeUiManager` checks bed `18` exists and is idle, sets its status to `1`, writes a log line, increments the call count, stores the call start time in Redis, and emits a `deviceUpdate` Socket.IO event.
5. Every open page receives the event:
   - **Display** adds a card (colour + icon + timer + battery/signal) and plays the announcement.
   - **Head Nurse** board lists it once it has been open longer than the *escalation time*.
   - **Mini** board shows the card and plays its own announcement.
6. The nurse attends and presses reset on the unit → gateway prints `RESET,18` → bridge sends `PUT /reset/18`.
7. Server sets the bed back to `0`, computes the response time and updates the average (TAT), logs the reset, and emits `deviceUpdate` with `status: 0`. Cards disappear and queued announcements for that bed are dropped.

### Call codes and status values

| Gateway code | Server route | Bed status | Meaning (default label) |
|---|---|---|---|
| `NURSE` | `PUT /call/<bed>` | `1` | Nurse call |
| `EXTRA1` | `PUT /extra1/<bed>` | `2` | Toilet |
| `EXTRA2` | `PUT /extra2/<bed>` | `3` | House keeping |
| `EXTRA3` | `PUT /extra3/<bed>` | `4` | Pantry |
| `EMER` | `PUT /emergency/<bed>` | `5` | Emergency |
| — | `PUT /extra4/<bed>` | `6` | Extra 4 (number only, no gateway code) |
| `RESET` | `PUT /reset/<bed>` | `0` | Call cleared |

Rules enforced by the server:

- A new call (`call`, `extra1–4`) is accepted **only when the bed is idle** (status 0). Otherwise HTTP 400.
- `emergency` is accepted **only when the bed already has an active call** that is not already an emergency (it escalates the call). An emergency from an idle bed returns 400.
- `reset` on a bed with no active call returns 400; on an unknown bed returns 404.

---

## 4. ncs-bridge (LoRa gateway reader)

File: `ncs-bridge/ncs_bridge.py`. Needs only `python3-serial`.

### Accepted line formats

```
NURSE,18,65,87        CODE,bed,rssi,battery   (battery only from battery units)
EMER,3,72             CODE,bed,rssi
RESET,18              CODE,bed
B1-R18,NURSE,65,87    gateway built with PI_OUTPUT_FORMAT 1 (room taken from R18)
```

- Codes: `NURSE`, `RESET`, `EMER`, `EXTRA1`, `EXTRA2`, `EXTRA3`.
- Bed must be 1–238; it is sent as 2 digits (`18`, `05`).
- RSSI is always sent as a negative number; `0` if missing. The server uses the presence of `rssi` to know the event came from LoRa.
- Battery is clamped to 0–100.
- Any other line (debug output from the gateway) is ignored.

### Behaviour

- **Duplicate filter**: the same code + bed within `NCS_COOLDOWN` seconds (default 3) is ignored. LoRa units often transmit a packet several times.
- **Queue + worker thread**: serial reading never waits for the server. Events go into a queue (max 200) and a worker sends them.
- **Retries**: if the server is down/restarting, up to 5 attempts with growing delay (2, 4, 6, 8, 10 s). HTTP 400/404 are not retried (they won't change).
- **Port auto-detect** (`NCS_LORA_PORT=auto`): tries `/dev/ttyACM*` (Uno on USB), `/dev/ttyUSB*` (Nano/CH340), then `/dev/serial0`, `/dev/ttyAMA0`, `/dev/ttyS0`.
- **Reconnect**: if the port disappears (USB unplugged), it retries every 3–5 s forever.
- DTR is held low when opening so a USB Arduino Uno is not reset.

### Settings (environment variables, normally from `/etc/ncs-bridge.conf`)

| Variable | Default | Description |
|---|---|---|
| `NCS_LORA_PORT` | `auto` | `auto`, `/dev/serial0`, `/dev/ttyACM0`, `/dev/ttyUSB0` |
| `NCS_LORA_BAUD` | `9600` | Must match the gateway firmware |
| `NCS_BACKEND` | `http://localhost:8001` | Server address |
| `NCS_STATION` | empty | Label in log lines only, e.g. `Station 1` |
| `NCS_COOLDOWN` | `3` | Duplicate window in seconds |

### Wiring the gateway to the Pi header (when not using USB)

| Pi pin | Gateway |
|---|---|
| Pin 10 (RX) | TX |
| Pin 8 (TX) | RX |
| GND | GND |

Enable the UART with `sudo raspi-config` → Interface Options → Serial Port → login shell **No**, hardware **Yes**. Then use `NCS_LORA_PORT=/dev/serial0`.

### Run by hand

```bash
python3 ncs_bridge.py -v                                  # verbose, real serial
echo "NURSE,18,65,87" | python3 ncs_bridge.py --stdin     # test without hardware
```

---

## 5. nodeUiManager (server)

File: `nodeUiManager/index.js`. Node.js 22 (ES modules), listens on **port 8001** on all interfaces.

Main libraries: `express` (HTTP), `socket.io` (live updates), `redis` (storage), `multer` (uploads), `pino` + `pino-multi-stream` (logs), `dayjs`, `fast-glob`, `dotenv`.

### What it does

- Serves the web pages from `static/`.
- Keeps the **bed list** (`settings`) and **display options** (`options`) in memory, saved in Redis.
- Accepts call/reset routes, enforces the call rules, emits live events.
- Tracks **TAT** (average response time) and **call count**.
- Writes every call and reset to a daily log file used by the report.
- Runs a **daily midnight cleanup** (rolling 90-day logs, counter reset).
- Switches **audio output** between TV (HDMI), 3.5 mm speaker, or both.
- Lets the admin set the **system date/time** and **reboot** the Pi from the browser.
- Basic-Auth login for protected pages.

### Startup order

1. Rolling log cleanup (does not need Redis).
2. Start the once-a-minute daily cleanup watcher.
3. Connect to Redis, load beds and options (defaults if none saved).
4. Reset all beds to idle (no call survives a restart) and save.
5. Re-apply the saved audio output.

If Redis is down at startup the server still runs with the built-in defaults (32 beds, 01–32 → rooms 3101–3132) and logs an error.

### Crash protection

`unhandledRejection` and `uncaughtException` are caught and logged as `[fatal] ... system kept running` instead of exiting. Search the logs for `[fatal]`; anything there is a real bug.

### Logins

Passwords come from `nodeUiManager/.env`:

```
ADMIN_PASS=your_admin_password
USER_PASS=your_user_password
```

Usernames are fixed: `admin` and `user`. The browser shows a standard login box (HTTP Basic Auth).

Public (no login): `/`, `/index.html`, `/css/*`, `/js/*`, `/img/*`, `/voice/*`, `/socket.io/*`, `/options` (GET), `/beds*`, `/call*`, `/reset*`, `/extra*`, `/emergency*`, `/nursehead*`, `/reboot`, any `*.png` / `*.jpg`.

Everything else needs `admin` or `user`. Admin-only: `PUT /cleanup/run`.

---

## 6. Web pages

All pages are at `http://<pi-ip>:8001/...`.

| Page | Address | Login | Used on |
|---|---|---|---|
| Main display | `/` | No | TV at the nurse station (kiosk) |
| Head Nurse dashboard | `/nursehead` | No | Head nurse PC/tablet |
| Head Nurse (direct file) | `/head.html` | Yes | — |
| Mini nurse board | `/mini.html` | Yes | Small screens / extra stations |
| Report dashboard | `/report.html` | Yes | Admin / quality team |
| Settings | `/settings` | Yes (admin) | Installer / admin |
| User settings | `/usersettings` | Yes (admin or user) | Ward in-charge |
| Reboot | `/reboot` | No | Reboots the Pi, shows a 60 s countdown |
| Audio debug | `/audio-output/debug` | Yes | Diagnosing sound problems |

### 6.1 Main display (`index.html`)

- Header with title and top logo; footer with bottom logo, date/clock, TAT and call count (if enabled).
- Each call is a card: colour by call type, icon, bed number (or display name), Room/Ward, running timer, battery % and signal from the unit.
- **Dynamic mode** (`dynamic` on): only beds with a call appear. **Static mode**: all beds are drawn, and a call lights its card.
- If there are more calls than fit, extra calls wait in an overflow queue.
- **Delay time**: once a call has been open longer than *Delay Time* minutes, the card starts "shining" (flashing) – if *Enable delay time* is on.
- **Repeat the call**: every 30 s the announcement is repeated (or just a bell if *Repeat Bell only*).
- Survives a refresh: cards are saved in the browser and restored without replaying the announcement; last options are cached so the screen is never blank.
- Live re-skin: when settings are saved, the display updates without a reload.

### 6.2 Head Nurse dashboard (`head.html`)

Shows only calls that **nobody has answered in time**:

- A bed appears once its call has been open longer than **Escalation time** (default 2 min). Calls reset sooner never appear.
- A listed call is flagged **NOT RESET** (orange) after **Not-reset warning** time (default 5 min).
- **Emergencies** appear immediately if *Show emergency immediately* is on.
- Waiting time is measured from the real call start (from the server), so refreshing the page doesn't restart timers. An escalated call keeps its original start time.
- Connection indicator; re-reads the true state from the server every 60 s in case an event was missed.
- Loads Bootstrap from a CDN – see [Known issues](#20-known-issues-and-things-to-check).

### 6.3 Mini nurse board (`mini.html`)

Compact grid of active calls for a smaller screen, with its own voice announcements (same audio files as the main display). Follows option changes live.

### 6.4 Report dashboard (`report.html`)

- **Date range** From/To, limited to the last 90 days. Quick buttons: Today, Yesterday, Last 7 Days, Last 30 Days, This Month.
- **Totals** for the period and a **breakdown tile per call type** (Nurse, Toilet, Housekeeping, Pantry, Emergency).
- **Filters**: Room/Ward (All, All Rooms, Nil = no room assigned, or one room), Bed no., Call type.
- **Table**: S.No, Date, Bed, Room/Ward, Called From, Call Type, Called time, Reset time, Waiting Time. Paginated.
- **Download as CSV**.
- **Restarts** list: when the server was restarted (newest first).
- A call raised before midnight and reset after midnight is still paired correctly.
- If the chosen range has more than 60 MB of logs, the server refuses (HTTP 413) and the page asks for a shorter period.

### 6.5 Settings (`settings.html`)

Four tabs – see [Settings reference](#7-settings-reference).

- **Options** – look, colours, texts, audio files, icons, timing, escalation, Reset All Report Data, date/time.
- **Beds** – add/edit/delete calling units.
- **Images** – upload (drag and drop), rename, delete logos/icons.
- **Audio** – upload, rename, delete voice files; choose TV/speaker/both output; test sound; re-detect devices; reboot.

### 6.6 User settings (`usersettings.html`)

For non-admin staff (`user` login):

- **Delay Time** – change the delay before cards flash.
- **Date & Time** – set the Pi clock.
- **Reset Counters** – reset TAT and/or total calls.
- **Call Report** – view the report for a date range.

---

## 7. Settings reference

### 7.1 Options tab

| Setting | Key | Default | Effect |
|---|---|---|---|
| Title | `title` | "Nurse Calling System, …" | Header text on the display |
| Top bar gradient start/middle/end, or single colour | `topBarBackground` … | `#f0f0f0` | Header background |
| Top Bar Text Color | `topBarTextColor` | `#000000` | Title colour |
| Bottom Bar Background / Text Color | `bottomBarBackground`, `bottomBarTextColor` | `#f0f0f0` / `#000000` | Footer |
| Header / Footer text size | `titleFontSize`, `footerFontSize` | — | Text sizes |
| Top Logo / Bottom Logo | `topLogo`, `bottomLogo` | `aster.png`, `digi-logo.png` | Files from `static/img/` |
| Nurse Call / Emergency colour | `nurseCallColor`, `emergencyColor` | `#ff5a5a`, `#007bff` | Card colours |
| Toilet / House Keeping / Pantry colour | `extraColor1..3` | — | Card colours |
| Dark card shade | `darkCards` | off | Darker card style |
| Enable delay time / Delay Time | `delayTimeEnable`, `delayTime` | off / 1 min | Card flashes after this time |
| Escalation time (minutes) | `escalationTime` | 2 | When a call shows on Head Nurse board (0 = immediately) |
| Not-reset warning (minutes) | `notResetTime` | 5 | When Head Nurse board flags NOT RESET |
| Show emergency immediately | `escalationEmergencyNow` | on | Emergencies skip the escalation wait |
| Dynamic | `dynamic` | on | Only active calls shown vs. all beds |
| Announce Room/Ward Name | `sectionAnnounce` | off | Say "Room 3 1 0 1" before the call |
| Bed / Room-Ward / Emergency Audio | `unitAudio`, `sectionAudio`, `emergencyAudio` | `bed.wav`, `room.wav`, `emergency.wav` | Prefix voice files |
| Bed / Room-Ward Text | `unitText`, `sectionText` | "Bed", "Room" | Labels on cards |
| Toilet / House Keeping / Pantry Text, Audio, Icon | `extraText1..3`, `extraAudio1..3`, `extraIcon1..3` | — | Labels, voice and icon per extra call type |
| Hide Toilet / House Keeping / Pantry | `hideExtra1..3` | off | That call type is not shown or announced (still logged) |
| Nurse Call Icon / Emergency Icon | `nurseCallIcon`, `emergencyIcon` | `NU1.png`, `EM.png` | Card icons |
| Card Size | `cardSize` | — | Card size on the display |
| Repeat the call | `callRepeat` | off | Re-announce every 30 s |
| Repeat Bell only | `callRepeatBell` | off | Repeat with a bell instead of full announcement |
| Emergency Bypass | `emergencyBypass` | off | Every call is announced like an emergency (repeating queue) |
| Enable TAT and Call count | `enableTat` | — | Shows average response time and call count in the footer |
| Enable Date and time display | `enableDt` | — | Clock in the footer |
| TAT Bar Background | `tatBackground` | — | Colour of TAT box |
| Reset All Report Data | — | — | Deletes **all** call logs (cannot be undone) |

Saving options also sends the browser's current time to the Pi, which sets the system clock and hardware clock (`sudo date -s`, `sudo hwclock -w`).

### 7.2 Beds tab (one entry per calling unit)

| Field | Key | Description |
|---|---|---|
| Device | `device` | Unit number sent by the gateway, 2 digits (`01`–`238`). Must match the calling unit. |
| Bed | `room` | Bed number shown and spoken (e.g. `3101`) |
| Room/Ward | `section` | Room or ward name (used for grouping, report filter, optional announcement) |
| Toilet / House Keeping / Pantry | `toilet`, `hKeeping`, `pantry` | Alternative name shown when that call type comes from this unit (e.g. a toilet unit named `T-12`) |
| Per-bed icons | `nurseIcon`, `toiletIcon`, `hKeepingIcon`, `pantryIcon` | Override the global icons for this unit |
| Mute Bed Audio and Hide text | `muteBed` | Skips the prefix word; still says the number |
| Display name on the card | `displayName` | Text on the card instead of the bed number |
| Announcement voice for a nurse call | `voice` | A WAV file played instead of "Bed" |
| Say the number after the voice | `sayNumber` | On/off |
| Number to say | `sayNumberText` | Characters spoken instead of the bed number |

Adding, editing or deleting a bed **resets all active calls** and updates every screen immediately.

### 7.3 Images and Audio tabs

- Uploads go to `static/img/` and `static/voice/` with the original filename (same name overwrites).
- Use **WAV** for voices. Keep filenames simple (no `/`).

---

## 8. Voice announcements

Announcements are played **by the browser** (Chromium) on the display PC, not by the server. The kiosk starts Chromium with `--autoplay-policy=no-user-gesture-required` so sound plays without a click.

### Sequence for a normal call

```
[Room/Ward voice + room digits]   (only if "Announce Room/Ward Name" on)
Type voice                        ("Bed" / "Toilet" / "House keeping" / "Pantry")
Digits                            (each character from voice/eng/<char>.wav)
```

Example: bed 3108, nurse call → `bed.wav`, `3.wav`, `1.wav`, `0.wav`, `8.wav`.

- **Per-unit voice**: if the bed has its own *Announcement voice*, a nurse call plays that file, followed by the number (unless *Say the number* is off).
- **Muted bed**: type voice skipped, number still spoken.
- **Extra 4**: number only.

### Emergency

`emergency.wav` + number, in a **separate emergency queue** that has priority and **repeats round-robin** until reset. With several emergencies, each is announced in turn.

### Queue rules

- Emergencies always play before normal calls.
- On reset, all queued announcements for that bed are removed.
- `PUT /mute` clears the normal queue on all displays (emergencies continue).

### Voice files

- Digits/letters: `static/voice/eng/0–9.wav`, `A–Z.wav` (letters allow bed names like `A12`).
- `hin/`, `kan/`, `tam/`, `tel/` contain digits in other languages but **are not used by the pages yet**. To use one, the pages would need changing (or copy those files over `eng/`).
- Others: `bed.wav`, `room.wav`, `emergency.wav`, `toilet.wav`, `Pantry.wav`, `House keeping.wav`, `bell1.wav`, `bell2.wav`, `shower.wav`, `washbasin.wav`, billing/lab/sample-collection prompts, etc.

---

## 9. Audio output (TV / speaker / both)

Settings → Audio tab lets you send sound to:

| Choice | Meaning |
|---|---|
| **TV** | HDMI |
| **Speaker** | 3.5 mm jack |
| **Both** | A PulseAudio combine sink that plays on both at once |

The choice is saved in Redis (`audioOutput`) and re-applied at every boot.

The server handles the different ways a Pi exposes sound:

- **sinks** mode – separate HDMI and analog sinks.
- **ports** mode – one sink with two ports (headphones / HDMI); switched with `pactl set-sink-port`.
- **alsa** mode – no PulseAudio; uses `amixer cset numid=3` (1 = jack, 2 = HDMI).
- For **Both** on a ports-mode Pi, the card is split into two ALSA sinks and combined; rolled back automatically if it fails.

It also unmutes and sets volume, moves already-playing Chromium streams, and disables PulseAudio's per-app device memory (otherwise Chromium keeps going back to HDMI).

**Permanent fix recommended** – in `/etc/pulse/default.pa` change:

```
load-module module-stream-restore
```
to
```
load-module module-stream-restore restore_device=false
```

Assumptions in code: PulseAudio runs as user `digitech`, uid `1000` (`PA_USER`, `PA_UID` in `index.js`). Change them if the Pi uses another user.

**Test Sound** uses `paplay`, a different program from Chromium, so it can work while real announcements don't. Always confirm with a real button press.

Diagnostics: open `http://<pi-ip>:8001/audio-output/debug` (login) to see sinks, ports, modules, ALSA devices and the detected mode.

---

## 10. Call report, logs and data retention

### Log files

- Folder: `nodeUiManager/logs/`, one file per day: `YYYY-MM-DD.log`. A new file starts automatically at midnight.
- Each line is JSON (pino). Call events look like:

```json
{"level":30,"time":"2026-12-07T08:15:02.120Z","msg":"{\"type\":\"call\",\"device\":\"18\",\"bed\":\"3118\"}"}
```

- Event types: `call`, `extra1`, `extra2`, `extra3`, `extra4`, `emergency`, `reset`, `restart`, `audioOutput`, `dailyCleanup`, hourly `connections` count, plus errors.
- Browser reconnects are counted and written once an hour (not per reconnect) to keep logs small.

### Retention

- **Rolling 90 days** (`LOG_PERIOD_DAYS` in `index.js`). Every midnight, and at startup, files older than 90 days are deleted.
- **Reset All Report Data** (Settings → Options) deletes every log file immediately.
- `DELETE /logs?days=N` keeps only the last N days.
- The monthly cron script `cleanup-logs.sh` also deletes `*.log` older than **60 days** – see [Known issues](#20-known-issues-and-things-to-check).

### Daily midnight cleanup (`DAILY_CLEANUP` in `index.js`)

| Flag | Default | Effect |
|---|---|---|
| `enabled` | `true` | Turn the whole cleanup on/off |
| `resetCounters` | `true` | Reset TAT and call count every night; clear stale call-start keys |
| `reboot` | `false` | Also reboot at midnight (skipped if any call is active) |

The date is checked once a minute (not a timer), so it still works after the clock is changed from Settings.

Run it by hand (admin):

```bash
curl -u admin:PASSWORD -X PUT http://localhost:8001/cleanup/run
```

### TAT (average response time) and call count

- On every call, `callCount` +1 and `callStart:<device>` stored.
- On reset: `Tc = now − callStart`, then `TAT = (previous TAT + Tc) / 2` (a running average weighted toward recent calls).
- Call count also resets automatically when the month changes.

---

## 11. HTTP API reference

Base: `http://<pi-ip>:8001`. JSON bodies use `Content-Type: application/json`.

### Calls (public – used by ncs-bridge)

| Method | Path | Body | Success | Failure |
|---|---|---|---|---|
| PUT | `/call/:device` | `{"rssi":-65,"battery":87}` (optional) | 200 | 400 bed busy / unknown |
| PUT | `/extra1/:device` | — | 200 | 400 |
| PUT | `/extra2/:device` | — | 200 | 400 |
| PUT | `/extra3/:device` | — | 200 | 400 |
| PUT | `/extra4/:device` | — | 200 | 400 |
| PUT | `/emergency/:device` | — | 200 | 400 no active call / already emergency |
| PUT | `/reset/:device` | — | 200 | 400 nothing to reset, 404 unknown bed |
| PUT | `/mute` | — | 200 | — |

### Beds

| Method | Path | Notes |
|---|---|---|
| GET | `/beds` | All beds; active ones include `callStart` (unix seconds) |
| GET | `/beds/:device` | One bed or 404 |
| POST | `/beds` | Add; `device` and `room` required |
| PUT | `/beds/:device` | Update fields |
| DELETE | `/beds/:device` | Remove |

### Options and user settings

| Method | Path | Login | Notes |
|---|---|---|---|
| GET | `/options` | No | Current options |
| PUT | `/options` | Yes | Replace all options; optional `clientTimestamp` sets the Pi clock |
| GET | `/usersettings` | admin/user | Page |
| PUT | `/usersettings` | admin/user | Keys: `delayTime`, `dateTime`, `resetTAT`, `resetTotalCalls`, `readReport: {startDate, endDate}` |

### Report and logs

| Method | Path | Notes |
|---|---|---|
| GET | `/report/window` | `{start, end, periodDays}` – allowed date range |
| GET | `/logs?startDate=…&endDate=…` | Log entries; 413 if over 60 MB |
| DELETE | `/logs/all` | Delete all logs |
| DELETE | `/logs?days=N` | Keep last N days |
| PUT | `/cleanup/run` | Run nightly cleanup now (admin only) |

### Files

| Method | Path | Notes |
|---|---|---|
| GET | `/getImages`, `/getVoices` | File lists |
| POST | `/addImage` (field `image`), `/addVoice` (field `voice`) | multipart upload |
| PUT | `/renameImage/:old`, `/renameVoice/:old` | Body `{"newName":"x.png"}` |
| DELETE | `/deleteImage/:file`, `/deleteVoice/:file` | Delete |

### Audio and system

| Method | Path | Notes |
|---|---|---|
| GET | `/audio-output` | Current output, mode, what's available |
| PUT | `/audio-output` | `{"output":"tv"\|"speaker"\|"both"}` |
| PUT | `/audio-output/detect` | Re-detect sound devices |
| PUT | `/audio-output/test` | `{"output":…}` plays a test sound |
| GET | `/audio-output/debug` | Plain-text diagnostics |
| GET | `/reboot` | Reboots after 1 s |

### Examples

```bash
curl -X PUT http://localhost:8001/call/05 -H 'Content-Type: application/json' -d '{"rssi":-60,"battery":90}'
curl -X PUT http://localhost:8001/emergency/05
curl -X PUT http://localhost:8001/reset/05
curl http://localhost:8001/beds
curl -u admin:PASSWORD "http://localhost:8001/logs?startDate=2026-12-01&endDate=2026-12-07"
```

---

## 12. Socket.IO events

Emitted by the server to all browsers:

| Event | Payload | When |
|---|---|---|
| `deviceUpdate` | `{device, status, bed, section, callStart?, battery?, rssi?, toilet?, TAT, callCount}` | Any call, emergency or reset |
| `bedsUpdate` | full bed list | Bed added/edited/deleted |
| `optionsUpdate` | full options | Options or delay time saved |
| `mute` | `{}` | `PUT /mute` |
| `audioOutputChanged` | `{output, sink}` | Audio output switched |
| `countersReset` | `{TAT, callCount}` | Nightly cleanup |
| `message` | any | Re-broadcast of a client `message` |

---

## 13. Data storage (Redis)

Redis on `localhost:6379`, no password.

| Key | Content |
|---|---|
| `data` | JSON array of beds |
| `options` | JSON object of options |
| `TAT` | Average response time in seconds |
| `callCount` | Calls this period |
| `callCountResetMonth` | `YYYY-MM` of last monthly reset |
| `callStart:<device>` | Unix seconds when the current call started |
| `audioOutput` | `tv` / `speaker` / `both` |

After each save the server calls `SAVE` so data is on disk.

Backup / restore:

```bash
redis-cli GET data    > beds-backup.json
redis-cli GET options > options-backup.json
# restore
redis-cli SET data    "$(cat beds-backup.json)"
redis-cli SET options "$(cat options-backup.json)"
sudo systemctl restart nodeuimanager
```

---

## 14. Kiosk display and Wi-Fi watchdog

### kiosk.sh

Runs at desktop login:

1. Black background, disables screen saver and power saving (`xset s off`, `-dpms`, `s noblank`).
2. Shows `/usr/share/plymouth/themes/pix/splash.png` with `feh`.
3. Starts Chromium full screen, incognito, autoplay allowed, opening `/home/digitech/index.html` (the splash page).

### kiosk/index.html (splash)

Shows `splash.png` for 3 seconds, then opens `http://localhost:8001`.

### Autostart

Add to `~/.config/lxsession/LXDE-pi/autostart` (Bullseye):

```
@bash /home/digitech/kiosk.sh
```

### check.sh (Wi-Fi watchdog)

Every minute (cron): pings the router `192.168.0.1` twice. If it fails, it brings `wlan0` down and up. Edit `GATEWAY` and `INTERFACE` to match the site. Needs `ifconfig` (`net-tools`) and passwordless sudo for it.

---

## 15. system/ folder: services, config, cron

### nodeuimanager.service

- Runs `/home/digitech/.nvm/versions/node/v22.12.0/bin/node /home/digitech/nodeUiManager/index.js` as `digitech`.
- Requires `redis.service`; restarts automatically.
- Logs to syslog with identifier `nodeuimanager` → `journalctl -u nodeuimanager`.
- If you install a different Node version, update both paths in this file.

### ncs-bridge.service

- Runs `/usr/bin/python3 /home/digitech/ncs-bridge/ncs_bridge.py` as `digitech`.
- Reads settings from `/etc/ncs-bridge.conf`; restarts after 3 s on failure.
- User `digitech` must be in the `dialout` group to read serial ports.

### ncs-bridge.conf

Copy to `/etc/ncs-bridge.conf`. See [section 4](#4-ncs-bridge-lora-gateway-reader) for each value. After editing: `sudo systemctl restart ncs-bridge`.

### crontab.txt

```
* * * * *   /home/digitech/check.sh >> /dev/null
30 0 1 * *  /home/digitech/nodeUiManager/cleanup-logs.sh >> /home/digitech/nodeUiManager/logs/cleanup.log 2>&1
```

Install with `crontab crontab.txt` as `digitech`.

---

## 16. Installing on a new Raspberry Pi

Tested target: Raspberry Pi OS **Bullseye** (desktop), user **`digitech`** (uid 1000).

```bash
# 1. System packages
sudo apt update
sudo apt install -y redis-server python3-serial chromium-browser feh git net-tools
sudo systemctl enable --now redis-server
sudo usermod -aG dialout digitech

# 2. Node.js 22 via nvm
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
source ~/.bashrc
nvm install 22.12.0

# 3. Get the code
cd /home/digitech
git clone https://github.com/Infra-DigiTech-Private-Limited/nurse_call_system.git
SW=/home/digitech/nurse_call_system/ncs-lora/raspberry-pi-software

cp -r $SW/nodeUiManager $SW/ncs-bridge /home/digitech/
cp $SW/kiosk/* /home/digitech/
chmod +x /home/digitech/kiosk.sh /home/digitech/check.sh /home/digitech/nodeUiManager/cleanup-logs.sh
cd /home/digitech/nodeUiManager && npm install

# 4. Passwords
cp .env.example .env
nano .env                       # set ADMIN_PASS and USER_PASS

# 5. Services
sudo cp $SW/system/*.service /etc/systemd/system/
sudo cp $SW/system/ncs-bridge.conf /etc/ncs-bridge.conf
sudo nano /etc/ncs-bridge.conf  # NCS_LORA_PORT, NCS_STATION
sudo systemctl daemon-reload
sudo systemctl enable --now nodeuimanager ncs-bridge

# 6. Cron
crontab $SW/system/crontab.txt

# 7. Kiosk autostart
mkdir -p ~/.config/lxsession/LXDE-pi
cp /etc/xdg/lxsession/LXDE-pi/autostart ~/.config/lxsession/LXDE-pi/ 2>/dev/null
echo "@bash /home/digitech/kiosk.sh" >> ~/.config/lxsession/LXDE-pi/autostart
```

### Passwordless sudo for the commands the software uses

```bash
sudo visudo -f /etc/sudoers.d/ncs
```
```
digitech ALL=(root) NOPASSWD: /usr/sbin/reboot, /usr/bin/date, /usr/sbin/hwclock, /usr/sbin/ifconfig
```
(Raspberry Pi OS gives `digitech`/`pi` full passwordless sudo by default; this is only needed if that was removed.)

### First configuration

1. Open `http://<pi-ip>:8001/settings`, log in as `admin`.
2. **Beds** tab: delete the 32 sample beds you don't need, add one entry per calling unit (`Device` = unit number).
3. **Options** tab: title, logos, colours, texts, escalation times. Save.
4. **Audio** tab: choose TV / Speaker / Both and press a real calling unit to confirm.
5. Reboot and check the display comes up on its own.

### Updating an installed Pi

```bash
cd /home/digitech/nurse_call_system && git pull
SW=/home/digitech/nurse_call_system/ncs-lora/raspberry-pi-software
cp $SW/nodeUiManager/index.js /home/digitech/nodeUiManager/
cp -r $SW/nodeUiManager/static/*.html /home/digitech/nodeUiManager/static/
cp $SW/ncs-bridge/ncs_bridge.py /home/digitech/ncs-bridge/
cd /home/digitech/nodeUiManager && npm install
sudo systemctl restart nodeuimanager ncs-bridge
```
Do not overwrite `.env`, `logs/`, or uploaded images/voices you want to keep.

---

## 17. Testing and verification

```bash
# Services running?
systemctl status redis-server nodeuimanager ncs-bridge

# Fake a call without hardware (bed 01 must exist in Settings > Beds)
echo "NURSE,1,65,87" | python3 /home/digitech/ncs-bridge/ncs_bridge.py --stdin
echo "EMER,1,65"     | python3 /home/digitech/ncs-bridge/ncs_bridge.py --stdin
echo "RESET,1"       | python3 /home/digitech/ncs-bridge/ncs_bridge.py --stdin

# Watch live gateway lines
sudo journalctl -u ncs-bridge -f

# Server log
sudo journalctl -u nodeuimanager -f
tail -f /home/digitech/nodeUiManager/logs/$(date +%F).log

# Serial port present?
ls -l /dev/ttyACM* /dev/ttyUSB* /dev/serial0
```

Checklist for a new site:

- [ ] Each calling unit shows the right bed on the display
- [ ] Voice comes out of the chosen output
- [ ] Emergency escalates and repeats
- [ ] Reset clears the card and stops the voice
- [ ] Head Nurse board lists a call after the escalation time
- [ ] Report shows today's calls
- [ ] Display returns after a power cut without any keyboard/mouse

---

## 18. Troubleshooting

| Symptom | Check |
|---|---|
| No calls at all | `journalctl -u ncs-bridge -f` – do lines appear when a button is pressed? If "port not found", check `NCS_LORA_PORT`, cable, `dialout` group. |
| Bridge shows `HTTP 404` | Device number not configured in Settings → Beds. |
| Bridge shows `HTTP 400` | Bed already has a call (or nothing to reset). Normal for repeated presses. |
| Bridge shows `attempt x/5 failed` | Server down: `systemctl status nodeuimanager`, `redis-server`. |
| Display shows call, no sound | Audio tab: choose output, check `/audio-output/debug`; apply the `restore_device=false` fix; check TV volume. |
| Sound only on TV | See [section 9](#9-audio-output-tv--speaker--both). |
| Display blank after boot | Is `nodeuimanager` running? Is `kiosk.sh` in autostart? Try `http://localhost:8001` manually. |
| Settings page asks for login repeatedly | Check `.env` exists in `/home/digitech/nodeUiManager/` and restart the service. |
| Wrong time in report | Set time from Settings / User settings, or enable NTP (`timedatectl`). The Pi has no clock battery unless an RTC is fitted. |
| Report says range too large | Choose a shorter period (limit 60 MB of logs per request). |
| Head Nurse page looks unstyled | It loads Bootstrap from the internet; see Known issues. |
| Wi-Fi keeps dropping | Check `GATEWAY` in `check.sh` matches the router IP. |
| SD card full | `du -sh /home/digitech/nodeUiManager/logs`; logs should not exceed ~90 days. |

---

## 19. Security notes

The system is meant for a closed hospital network. Be aware:

- **No HTTPS** – passwords are sent with Basic Auth in plain text. Keep the Pi on an isolated VLAN/Wi-Fi.
- **`/beds*` is public** – this lets the bridge work without a login, but it also means anyone on the network can add, edit or delete beds (POST/PUT/DELETE). Consider limiting the public pattern to `GET /beds` only.
- **`/reboot` is public** – anyone on the network can reboot the Pi.
- `DELETE /logs/all` (wipe all report data) is allowed for both `admin` and `user`. The code comment shows how to make it admin-only.
- Redis has no password; it listens on localhost only by default – keep it that way.
- Change the default passwords in `.env` on every Pi. Never commit `.env`.
- Call logs contain patient bed/time data; they stay on the Pi only.

---

## 20. Known issues and things to check

1. **Two log-retention rules disagree.** The server keeps 90 days, but the monthly cron `cleanup-logs.sh` deletes logs older than **60 days**. In practice the report only reaches back 60–90 days. To keep 90 days, change `-mtime +60` to `-mtime +90` in `cleanup-logs.sh`, or remove that cron line (the server already cleans up).
2. **Top-level README paths are out of date.** `ncs-lora/README.md` still refers to `ncs-lora/nodeUiManager`, `ncs-lora/kiosk`, `ncs-lora/system`; these are now under `ncs-lora/raspberry-pi-software/`. The install steps in this document use the new paths.
3. **Head Nurse page needs internet** for Bootstrap (`cdn.jsdelivr.net`). On an offline Pi it will look unstyled. Fix: point it to the local `css/bootstrap.css`.
4. **kiosk.sh URL** is `file://home/digitech/index.html` (two slashes). The standard form is `file:///home/digitech/index.html` (three). If the splash page doesn't open, fix this.
5. **Regional language digits** (`voice/hin`, `kan`, `tam`, `tel`) are present but not used by any page.
6. **Page titles** in `index.html`, `mini.html` and `usersettings.html` are hard-coded to "Sakra Hospital"; change them per site (the visible header title comes from Settings).
7. `nodeuimanager.service` description mentions RabbitMQ, and `package.json` lists unused packages (`amqplib`, `mqtt`, `@xmpp/client`, `lowdb`, …). They are harmless but not needed.
8. `check.sh` uses a fixed router IP (`192.168.0.1`) and `ifconfig`; adjust per site.
9. Audio code assumes user `digitech` with uid `1000`.
