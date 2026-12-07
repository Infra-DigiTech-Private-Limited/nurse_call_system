# Remote RF Nurse Call System (NCS) – Raspberry Pi

Nurse call system for hospitals using **433 MHz RF remotes**. An ESP32 RF receiver is connected to the Raspberry Pi. The Pi shows calls on a wall display, a tablet and the nurse boards, announces them by voice, and keeps a call report.

```
RF remote (3 buttons) ──433 MHz──> ESP32 receiver ──serial 115200──> Raspberry Pi
                                                                     ├─ remote_to_backend.py (ncs-remote service)
                                                                     └─ nodeUiManager (server + pages, port 8001)
```

## What is in this repository

| Folder | Contents |
|---|---|
| `nodeUiManager/` | Node.js server (`index.js`) and the web pages |
| `nodeUiManager/remote/` | `remote_to_backend.py`: reads the ESP32 receiver(s) and sends each button press to the server |
| `nodeUiManager/static/img/` | Logos and call icons |
| `nodeUiManager/static/voice/` | Announcement voice files (`eng/` = spoken digits and letters) |
| `system/` | systemd services and cron jobs |
| `kiosk/` | Boot script that opens the display full screen, splash page, Wi-Fi check |

## Pages (port 8001)

| Page | Address | Login |
|---|---|---|
| Display board | `http://<pi-ip>:8001/` | no |
| Tablet board (display with a RESET button on each call) | `http://<pi-ip>:8001/tablet` | no |
| Dashboard | `http://<pi-ip>:8001/dash.html` | yes |
| Head nurse board | `http://<pi-ip>:8001/nursehead` (or `/head.html`) | no / yes |
| Mini nurse board | `http://<pi-ip>:8001/mini.html` | yes |
| Report | `http://<pi-ip>:8001/report.html` | yes |
| Settings (beds, options, images, voices, audio output, reboot) | `http://<pi-ip>:8001/settings` | admin |
| User settings | `http://<pi-ip>:8001/usersettings` | admin / user |

## RF remote buttons

The ESP32 prints one line per button press: `NCS,<unit>,<CALL|EMER|RESET>`.

| Remote button | Default | With `--button2 emergency` |
|---|---|---|
| 1 (CALL) | Nurse call (`PUT /call/<bed>`) | same |
| 2 (EMER) | Toilet call (`PUT /extra1/<bed>`) | Emergency (`PUT /emergency/<bed>`) |
| 3 (RESET) | Clears the call (`PUT /reset/<bed>`) | same |

- Remote unit N goes to bed device N (`04` = unit 4). Change it with `--map 1=4,2=5`.
- Every remote's bed must exist on Settings > Beds with that device number.
- A held button repeats its code; repeats within 0.8 s are counted once.
- Two receivers at both ends of a ward: `--remote-port /dev/serial0 /dev/ttyUSB0`. A press heard by both is sent once.

Edit these options in `system/ncs-remote.service` (the `ExecStart` line).

## Install on a new Raspberry Pi (Raspberry Pi OS Bullseye, user `digitech`)

```bash
# 1. system packages
sudo apt update
sudo apt install -y redis-server python3-serial python3-requests chromium-browser feh git

# 2. Node.js 22 with nvm
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
source ~/.bashrc && nvm install 22.12.0

# 3. this repository
cd /home/digitech
git clone <this-repo-url> ncs-remote-rf
cp -r ncs-remote-rf/nodeUiManager /home/digitech/
cp ncs-remote-rf/kiosk/* /home/digitech/
cd /home/digitech/nodeUiManager && npm install

# 4. passwords for the settings login
cp .env.example .env && nano .env        # set ADMIN_PASS and USER_PASS

# 5. serial port for the ESP32 on the Pi's GPIO pins: raspi-config >
#    Interface Options > Serial Port > login shell: No, serial hardware: Yes

# 6. services
sudo cp /home/digitech/ncs-remote-rf/system/*.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now nodeuimanager ncs-remote

# 7. cron (Wi-Fi check every minute, monthly log cleanup)
crontab /home/digitech/ncs-remote-rf/system/crontab.txt
```

The display opens at boot through `kiosk.sh` (add it to the desktop autostart).
The server runs `sudo reboot`, `sudo date` and `sudo hwclock`, so user `digitech` needs passwordless sudo for them.

## Check it works

```bash
systemctl status nodeuimanager ncs-remote
sudo journalctl -u ncs-remote -f        # live log: every remote press and the bed's new state
```

Press a remote button: the log shows `remote unit 4 pressed button 1 (CALL) -> device 04`, then `bed is now CALLING (nurse)`.

## Only one program may use the receiver's serial port

`remote_to_backend.py` must be the only program reading `/dev/serial0`. If another service also opens it (for example a `socat` TCP forwarder on `/dev/ttyS0`), some button presses go to that program and are lost.

## Not in this repository (on purpose)

- `nodeUiManager/.env`: real passwords. Copy `.env.example` to `.env` on each Pi.
- `nodeUiManager/node_modules/`: rebuilt by `npm install`.
- `nodeUiManager/logs/`: call history (patient data). Kept on the Pi only, 90 days rolling.
