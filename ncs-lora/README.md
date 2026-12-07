# LoRa Nurse Call System (NCS) – Raspberry Pi

Nurse call system for hospitals using **LoRa battery calling units**. A LoRa gateway (Arduino) is connected to the Raspberry Pi. The Pi shows calls on a wall display and on the nurse boards, announces them by voice, and keeps a call report.

```
Battery calling unit ──LoRa──> (boosters) ──LoRa──> Gateway ──USB/serial──> Raspberry Pi
                                                                           ├─ ncs-bridge  (reads gateway lines)
                                                                           └─ nodeUiManager (server + pages, port 8001)
```

## What is in this repository

| Folder | Contents |
|---|---|
| `nodeUiManager/` | Node.js server (`index.js`) and the web pages |
| `nodeUiManager/static/img/` | Logos and call icons |
| `nodeUiManager/static/voice/` | Announcement voice files (`eng/` = spoken digits and letters) |
| `ncs-bridge/` | `ncs_bridge.py`: reads the LoRa gateway on serial and sends each call to the server |
| `system/` | systemd services, bridge config, cron jobs |
| `kiosk/` | Boot script that opens the display full screen, splash page, Wi-Fi check |
| `firmware/` | Arduino LoRa firmware: `booster/`, `calling_unit/` (test, battery, wall-power), `gateway/`, host tests (see `firmware/README.md`) |
| `circuit/` | Circuit diagrams (battery calling unit, booster, gateway) with ATmega328P pin numbers: [`circuit/NCS_LoRa_Circuit_Diagram.pdf`](circuit/NCS_LoRa_Circuit_Diagram.pdf) |

## Pages (port 8001)

| Page | Address | Login |
|---|---|---|
| Display board | `http://<pi-ip>:8001/` | no |
| Head nurse board | `http://<pi-ip>:8001/nursehead` (or `/head.html`) | no / yes |
| Mini nurse board | `http://<pi-ip>:8001/mini.html` | yes |
| Report | `http://<pi-ip>:8001/report.html` | yes |
| Settings (beds, options, images, voices, audio output, reboot) | `http://<pi-ip>:8001/settings` | admin |
| User settings | `http://<pi-ip>:8001/usersettings` | admin / user |

## Calls from the LoRa gateway

The gateway prints one line per call (9600 baud), for example `NURSE,18,65,87` (code, bed, -RSSI, battery %).
`ncs-bridge` turns it into an HTTP call to the server:

| Gateway code | Server route | Shown as |
|---|---|---|
| `NURSE` | `PUT /call/<bed>` | Nurse call |
| `EMER` | `PUT /emergency/<bed>` | Emergency |
| `RESET` | `PUT /reset/<bed>` | Clears the call |
| `EXTRA1` / `EXTRA2` / `EXTRA3` | `PUT /extra1..3/<bed>` | Toilet / House keeping / Pantry (names set in Settings) |

`<bed>` is the device number (2 digits, e.g. `05`) configured on the Settings > Beds tab.

## Install on a new Raspberry Pi (Raspberry Pi OS Bullseye, user `digitech`)

```bash
# 1. system packages
sudo apt update
sudo apt install -y redis-server python3-serial chromium-browser feh git

# 2. Node.js 22 with nvm
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
source ~/.bashrc && nvm install 22.12.0

# 3. this repository
cd /home/digitech
git clone <this-repo-url> ncs-lora
cp -r ncs-lora/nodeUiManager ncs-lora/ncs-bridge /home/digitech/
cp ncs-lora/kiosk/* /home/digitech/
cd /home/digitech/nodeUiManager && npm install

# 4. passwords for the settings login
cp .env.example .env && nano .env        # set ADMIN_PASS and USER_PASS

# 5. services
sudo cp /home/digitech/ncs-lora/system/*.service /etc/systemd/system/
sudo cp /home/digitech/ncs-lora/system/ncs-bridge.conf /etc/ncs-bridge.conf   # set NCS_LORA_PORT / NCS_STATION
sudo systemctl daemon-reload
sudo systemctl enable --now nodeuimanager ncs-bridge

# 6. cron (Wi-Fi check every minute, monthly log cleanup)
crontab /home/digitech/ncs-lora/system/crontab.txt
```

The display opens at boot through `kiosk.sh` (add it to the desktop autostart).
The server runs `sudo reboot`, `sudo date` and `sudo hwclock`, so user `digitech` needs passwordless sudo for them.

## Check it works

```bash
systemctl status nodeuimanager ncs-bridge
echo "NURSE,1,65,87" | python3 /home/digitech/ncs-bridge/ncs_bridge.py --stdin    # test call for bed 01
sudo journalctl -u ncs-bridge -f                                                   # live LoRa lines
```

## Not in this repository (on purpose)

- `nodeUiManager/.env`: real passwords. Copy `.env.example` to `.env` on each Pi.
- `nodeUiManager/node_modules/`: rebuilt by `npm install`.
- `nodeUiManager/logs/`: call history (patient data). Kept on the Pi only, 90 days rolling.
