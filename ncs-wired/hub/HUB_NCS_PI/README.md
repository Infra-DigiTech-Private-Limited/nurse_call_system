# HUB_NCS_PI – Raspberry Pi software for the wired nurse call hub

Raspberry Pi side of the **wired nurse call system**. The 28-bed hub (AT89S52, firmware `MVV1.ASM` / `MVV12.ASM`
in the folder above) sends ASCII frames over RS-232 at 2400 baud. The Pi reads them, shows each call on the TV
display, announces it by voice and keeps a 90-day call report.

> On the Pi this folder is installed as **`/home/digitech/HUB_NCS`** (user `digitech`).
> The service files, crontab, kiosk autostart and `ncs` command all use that path.
> In this repository it lives at `ncs-wired/hub/HUB_NCS_PI/`.

```
Bed call points ──wired──> 28-bed hub (8051) ──RS-232 2400 8N1──> Pi /dev/ttyS0 (GPIO 14/15 via ILX232)
                           (56 beds: hub 1 + hub 2 ──> STM32 combiner ──> Pi)
                                                                              │
                                    socat-ttyS0.service  ttyS0 ⇄ TCP localhost:1234
                                                                              │
                                    hub-bridge/main.py (ncswire.service)  *01R07#  →  PUT /call/07
                                                                              │
                                    server/index.js (nodeuimanager.service, port 8001)
                                       ├─ TV display (Chromium kiosk)   ├─ report / settings pages
                                       ├─ voice announcements           └─ Redis (beds, options, counters)
```

## Documentation

| Document | What is in it |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | New Pi from scratch: serial port, socat, Redis, Node, services, kiosk, cron |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Hub frame format, how the bridge parses it, bed numbering for 28 / 56 beds, status codes, storage, logs |
| [docs/API.md](docs/API.md) | Server HTTP routes, logins, Socket.IO events |
| [docs/OPERATIONS.md](docs/OPERATIONS.md) | `ncs` command, testing without a hub, maintenance, troubleshooting, known issues |

Hardware (circuit, connection diagram, hub firmware): see [../README.md](../README.md).

## Folder layout

| Folder / file | What it is | You change it when… |
|---|---|---|
| `ncs` | One command to check / restart / watch the system | – |
| `hub-bridge/main.py` | Reads hub frames from TCP `localhost:1234` and sends each call / reset to the server | a new call letter is added |
| `hub-bridge/hub_bridge.log` | Every raw byte and frame from the hub, rotating 1 MB × 4 (**not committed**) | – read with `ncs logs` |
| `server/index.js` | The NCS server (Express + Socket.IO + Redis) on port **8001** | updating the software |
| `server/static/index.html` | Display board (TV) | – |
| `server/static/report.html` | Call report | – |
| `server/static/settings.html`, `usersettings.html` | Settings (beds, options, logos, voices) / user settings | – |
| `server/static/img/`, `server/static/voice/` | Logos, icons, announcement voices (`eng/ hin/ tam/ tel/ kan/` = digits) | adding a logo or voice |
| `server/.env` | Passwords for Settings / User settings (**not committed** – copy `.env.example`) | changing a password |
| `server/logs/` | Daily call logs `YYYY-MM-DD.log` (**not committed**) | never |
| `display/start.html` | TV boot page: logo, then redirects to the display | changing the boot logo |
| `system/` | Copies of the systemd units (server, bridge, socat), LXDE autostart, crontab, Wi-Fi watchdog | installing a Pi |
| `tools/` | `diskcheck.sh`, `factoryreset.sh`, `systemcheck/` | maintenance |

## The `ncs` command

| Command | Does |
|---|---|
| `ncs` | Is everything running? + page addresses |
| `ncs restart` | Restart the server and the hub bridge |
| `ncs logs` | Live frames arriving from the hub (Ctrl+C to stop) |
| `ncs logs server` | Live server log |

## Pages (port 8001)

| Page | Address | Login |
|---|---|---|
| Display | `http://<pi-ip>:8001/` | no |
| Report | `http://<pi-ip>:8001/report.html` | no |
| Settings | `http://<pi-ip>:8001/settings` | yes |
| User settings | `http://<pi-ip>:8001/usersettings` | yes |

Logins are HTTP Basic: `admin` / `ADMIN_PASS` or `user` / `USER_PASS` from `server/.env`.

**No router on site?** Connect a laptop to the Pi with a LAN cable, wait 30 s, open
`http://<pi-name>.local:8001/report.html` (`<pi-name>` = what `hostname` prints on the Pi).

## Started automatically at boot

| What | Unit / file |
|---|---|
| Serial → TCP (`/dev/ttyS0` 2400 baud → port 1234) | `socat-ttyS0.service` |
| Hub bridge | `ncswire.service` → `hub-bridge/main.py` |
| Redis | `redis-server.service` |
| Server | `nodeuimanager.service` → `server/index.js` |
| TV display | `/etc/xdg/lxsession/LXDE-pi/autostart` → `display/start.html` |
| Wi-Fi check (every minute) | user crontab → `system/wifi-check.sh` |

## When something is wrong

1. `ncs` – what is stopped?
2. `ncs logs` – make a call at a bed: does a `RAW` / `frame` line appear?
3. `ncs logs server` – server errors
4. `ncs restart`

---
Infra DigiTech Private Limited
