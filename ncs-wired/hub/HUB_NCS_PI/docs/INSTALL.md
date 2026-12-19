# Installing HUB_NCS on a new Raspberry Pi

From a fresh Raspberry Pi OS (desktop, X11/LXDE) to a working wired nurse call system.
Linux user **`digitech`**, install folder **`/home/digitech/HUB_NCS`**. If you change either, edit the files in
`system/` to match.

## 1. Packages

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y git redis-server socat python3-requests \
     chromium-browser unclutter x11-xserver-utils curl \
     pulseaudio-utils i2c-tools python3-smbus wireless-tools
```

Optional: `sudo apt install -y mosquitto` – only needed if a LoRa mesh (NCSwire) is added later. The server
tries to connect to MQTT on localhost but works without it.

Give the Pi a fixed IP (router DHCP reservation) and a hostname (`raspi-config`).

## 2. Serial port (hub → Pi)

The hub's ILX232 (or the 56-bed STM32 combiner) connects to the Pi UART on the GPIO header:

| Pi pin | Signal | Hub / combiner side |
|---|---|---|
| 8 (GPIO14, TXD) | Pi TX | RS-232 converter RX |
| 10 (GPIO15, RXD) | Pi RX | RS-232 converter TX |
| 6 | GND | GND |

The Pi pins are **3.3 V** – they must go through an RS-232/TTL converter, never straight to RS-232 levels.

Enable the UART and free it from the login console:

```bash
sudo raspi-config     # Interface Options → Serial Port
                      #   "login shell over serial?"  → No
                      #   "serial port hardware enabled?" → Yes
sudo reboot
ls -l /dev/ttyS0      # must exist
```

On Pi 3 / 4 / Zero W, `/dev/ttyS0` is the mini-UART and needs `core_freq` to be stable; 2400 baud works fine.
If you prefer the full UART, add `dtoverlay=disable-bt` to `/boot/firmware/config.txt` and change `ttyS0` to
`ttyAMA0` in `system/socat-ttyS0.service`.

## 3. Get the code

```bash
cd /home/digitech
git clone https://github.com/Infra-DigiTech-Private-Limited/nurse_call_system.git
cp -r nurse_call_system/ncs-wired/hub/HUB_NCS_PI /home/digitech/HUB_NCS
chmod +x HUB_NCS/ncs HUB_NCS/system/wifi-check.sh HUB_NCS/tools/*.sh
sudo ln -sf /home/digitech/HUB_NCS/ncs /usr/local/bin/ncs
```

## 4. Node.js 22.12.0 (nvm)

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
source ~/.bashrc
nvm install 22.12.0
cd /home/digitech/HUB_NCS/server && npm ci
```

A different Node version → change `ExecStart` and `PATH` in `system/nodeuimanager.service`.

## 5. Passwords

```bash
cd /home/digitech/HUB_NCS/server
cp .env.example .env && nano .env && chmod 600 .env
```

## 6. Redis

```bash
sudo systemctl enable --now redis-server
redis-cli ping    # PONG
```

`nodeuimanager.service` requires `redis.service` (an alias of `redis-server.service` on Raspberry Pi OS).

## 7. Services

```bash
cd /home/digitech/HUB_NCS/system
sudo cp socat-ttyS0.service ncswire.service nodeuimanager.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now socat-ttyS0 nodeuimanager ncswire
ncs
```

Order at boot: socat opens `/dev/ttyS0` and listens on TCP 1234 → the bridge connects to it (retries every 2 s)
→ the bridge sends HTTP to the server (port 8001).

## 8. Sudo rights

The server calls `sudo date -s`, `sudo hwclock -w`, `sudo reboot`; `ncs` and `wifi-check.sh` call
`sudo systemctl` / `sudo ifconfig`. If `digitech` has no password-less sudo, add with
`sudo visudo -f /etc/sudoers.d/ncs`:

```
digitech ALL=(root) NOPASSWD: /usr/bin/date, /usr/sbin/hwclock, /usr/sbin/reboot, /usr/bin/systemctl, /usr/sbin/ifconfig, /usr/bin/journalctl
```

## 9. TV display

```bash
sudo cp /home/digitech/HUB_NCS/system/tv-autostart.txt /etc/xdg/lxsession/LXDE-pi/autostart
```

Chromium opens `display/start.html` full screen (logo), which redirects to `http://localhost:8001` when the server
answers. `unclutter` hides the mouse pointer. On Bookworm with Wayland, switch to X11 (`raspi-config` → Advanced →
Wayland → X11) or start Chromium from `~/.config/labwc/autostart`.

## 10. Cron

```bash
crontab /home/digitech/HUB_NCS/system/crontab.txt
```

Runs `system/wifi-check.sh` every minute (ping `192.168.0.1`, restart `wlan0` if no answer) – edit `GATEWAY`
for the site router. Optionally add `0 * * * * /home/digitech/HUB_NCS/tools/diskcheck.sh`.

## 11. Configure

1. Open `http://<pi-ip>:8001/settings` (login `admin`).
2. Add one bed per hub input. **Device** must be the number the bridge sends (see
   [ARCHITECTURE.md](ARCHITECTURE.md#bed-numbering)): hub 1 beds `01`–`28`, hub 2 beds `29`–`56`.
   **Room** = text on the display, **Section** = ward.
3. Set hospital name, logo, voice language, audio output.
4. Press each bed call point and check it on the display and in `ncs logs`.

## 12. Optional: system check page

```bash
pip3 install --break-system-packages fastapi uvicorn cryptography
cd /home/digitech/HUB_NCS/tools/systemcheck && uvicorn main:app --host 0.0.0.0 --port 8000
```

Put the activation key in `tools/systemcheck/activation.key` (ignored by git).
