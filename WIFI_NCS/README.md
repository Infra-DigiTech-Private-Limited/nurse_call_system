# WIFI_NCS – Wi-Fi Nurse Call System (Raspberry Pi)

Nurse call system for hospitals using **Wi-Fi calling units** (ESP boards) that talk to a Raspberry Pi over **MQTT**.
The Pi shows every call on a TV display and on the nurse boards, announces it by voice, sends the reset / LED state
back to the calling units and keeps a 90-day call report.

Everything the Pi needs lives in this one folder. On the Pi it is installed at **`/home/digitech/WIFI_NCS`**
(user `digitech`) – the service files, crontab and kiosk script use that path.

```
Wi-Fi calling unit ──Wi-Fi/MQTT──> mosquitto (1883) ──> wifi-bridge/main.py ──HTTP PUT──> server/index.js (8001)
   (ESP, topic call/devNN,                               (cumanager.service)                (nodeuimanager.service)
    reset/devNN)                                                                               │
                                                                                               ├─ TV display (Chromium kiosk)
Browser calling unit  /bed/01, /room/01  ──────────────── HTTP PUT ────────────────────────────┤─ report, settings, nurse boards
                                                                                               ├─ voice announcements (PulseAudio)
LoRa units via NCSwire gateway bridge  ── mesh/* + HTTP PUT (with rssi) ───────────────────────┤─ Redis (beds, options, counters)
                                                                                               └─ MQTT back to units: devNN, led/devNN,
                                                                                                  call/devNN, reset/devNN
```

## Documentation

| Document | What is in it |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | Setting up a new Raspberry Pi from scratch (packages, Redis, Mosquitto, Node, services, kiosk, cron) |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How a call travels, MQTT topics and payloads, bed status codes, data storage, logs |
| [docs/API.md](docs/API.md) | All HTTP routes of the server, which need a login, and the Socket.IO events |
| [docs/OPERATIONS.md](docs/OPERATIONS.md) | Daily use, the `ncs` command, maintenance tools, troubleshooting, known issues |

## Folder layout

| Folder / file | What it is | You change it when… |
|---|---|---|
| `ncs` | One command to check / restart / watch the system (link it to `/usr/local/bin/ncs`) | – |
| `server/index.js` | The NCS server (Express + Socket.IO + Redis + MQTT + XMPP) on port **8001** | updating the software |
| `server/package.json` | Node dependencies (`npm install` creates `node_modules/`, not committed) | adding a library |
| `server/static/` | Pages: display, report, settings, user settings, head nurse, mini, tablet, dash, caller, reminders | changing a page |
| `server/views/` | Browser calling unit pages: `bed.ejs` (`/bed/01`), `room.ejs` (`/room/01`), `caller.ejs` (`/advanced/01`) | – |
| `server/static/img/`, `server/static/voice/` | Logos, call icons and announcement voices (`eng/ hin/ tam/ tel/ kan/` = spoken digits) | adding a logo or voice |
| `server/.env` | Login passwords for Settings / User settings (**not committed** – copy `.env.example`) | changing a password |
| `server/logs/` | Daily call logs `YYYY-MM-DD.log` used by the Report page (**not committed**) | never |
| `server/cleanup-logs.sh` | Monthly cron job: deletes `*.log` older than 60 days | – |
| `wifi-bridge/main.py` | Listens to the Wi-Fi calling units on MQTT and forwards each call / reset to the server | adding a call type |
| `display/` | TV boot page `start.html`, `splash.png`, `kiosk.sh` | changing the boot logo |
| `system/` | Reference copies of the systemd units, Mosquitto config, LXDE autostart, crontab, Wi-Fi watchdog | reinstalling a Pi |
| `tools/` | `diskcheck.sh`, `factoryreset.sh`, `systemcheck/` (FastAPI self-test page) | maintenance |

## Quick start (Pi already installed)

```bash
ncs              # is everything running? + page addresses
ncs restart      # restart MQTT, the server and the Wi-Fi bridge
ncs logs         # live calls from the Wi-Fi units (Ctrl+C to stop)
ncs logs server  # live server log
```

## Pages (port 8001)

| Page | Address | Login |
|---|---|---|
| Display (TV) | `http://<pi-ip>:8001/` | no |
| Report | `http://<pi-ip>:8001/report.html` | yes |
| Settings / User settings | `/settings`, `/usersettings` | yes |
| Head nurse dashboard | `/nursehead` | no |
| Mini / Dash | `/mini.html`, `/dash.html` | yes |
| Tablet (board with RESET buttons) | `/tablet` | no |
| Reminders admin | `/reminders-page` | yes |
| Browser calling unit | `/bed/01`, `/room/01`, `/advanced/01` | no |

Logins are HTTP Basic: user **`admin`** (password `ADMIN_PASS`) or **`user`** (password `USER_PASS`) from `server/.env`.

## Important

- Every Wi-Fi calling unit must point at **this Pi's IP** as its MQTT broker, port **1883**.
  Give the Pi a **fixed IP** on the router – if the IP changes the units stop sending calls.
- `system/wifi-check.sh` pings the gateway `192.168.0.1` every minute; change `GATEWAY` if the site router differs.
- Device numbers are two digits, `01`–`32` (`dev01` … `dev32`). `dev00` = reset all beds.

## Services started at boot

| What | Unit / file |
|---|---|
| MQTT broker | `mosquitto.service` (config: `system/mosquitto-main.conf` → `/etc/mosquitto/conf.d/`) |
| Redis | `redis-server.service` (the server will not start without it) |
| NCS server | `nodeuimanager.service` → `server/index.js` |
| Wi-Fi bridge | `cumanager.service` → `wifi-bridge/main.py` |
| TV display | `/etc/xdg/lxsession/LXDE-pi/autostart` → Chromium kiosk on `display/start.html` |
| Wi-Fi check + log cleanup | user crontab (`system/crontab.txt`) |

---
Infra DigiTech Private Limited
