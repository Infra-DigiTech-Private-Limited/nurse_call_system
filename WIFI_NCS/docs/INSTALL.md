# Installing WIFI_NCS on a new Raspberry Pi

These steps take a fresh Raspberry Pi OS (desktop, with LXDE/X11) to a working Wi-Fi nurse call system.
All paths assume the Linux user is **`digitech`** and the folder is **`/home/digitech/WIFI_NCS`**.
If you use another user or path, edit the files in `system/` and `display/` to match.

## 1. Base system

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y git redis-server mosquitto mosquitto-clients \
     python3-pip python3-paho-mqtt python3-requests \
     chromium-browser feh x11-xserver-utils curl \
     pulseaudio-utils i2c-tools python3-smbus wireless-tools
```

- Set a **fixed IP** for the Pi (router DHCP reservation is easiest).
- Set the hostname (`sudo raspi-config` → System → Hostname); the `ncs` command prints `http://<hostname>.local:8001`.
- Optional RTC (DS3231): enable I2C in `raspi-config` and add `dtoverlay=i2c-rtc,ds3231` to `/boot/firmware/config.txt`
  (older images: `/boot/config.txt`). The Settings page sets the system time and runs `hwclock -w`.

## 2. Get the code

```bash
cd /home/digitech
git clone https://github.com/Infra-DigiTech-Private-Limited/nurse_call_system.git
cp -r nurse_call_system/WIFI_NCS /home/digitech/WIFI_NCS
chmod +x WIFI_NCS/ncs WIFI_NCS/system/wifi-check.sh WIFI_NCS/server/cleanup-logs.sh \
         WIFI_NCS/tools/*.sh WIFI_NCS/display/kiosk.sh
sudo ln -sf /home/digitech/WIFI_NCS/ncs /usr/local/bin/ncs
```

## 3. Node.js (via nvm, version 22.12.0)

The service file points at `/home/digitech/.nvm/versions/node/v22.12.0/bin/node`.

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
source ~/.bashrc
nvm install 22.12.0
cd /home/digitech/WIFI_NCS/server
npm ci            # uses package-lock.json; creates node_modules/
```

If you install a different Node version, change both `ExecStart` and `Environment=PATH` in
`system/nodeuimanager.service`.

## 4. Passwords (`server/.env`)

```bash
cd /home/digitech/WIFI_NCS/server
cp .env.example .env
nano .env         # set ADMIN_PASS and USER_PASS
chmod 600 .env
```

`.env` is ignored by git – never commit it.

## 5. MQTT broker (Mosquitto)

The Wi-Fi units connect without a username, so the broker must listen on all interfaces:

```bash
sudo cp /home/digitech/WIFI_NCS/system/mosquitto-main.conf /etc/mosquitto/conf.d/main.conf
sudo systemctl enable --now mosquitto
mosquitto_sub -h localhost -t '#' -v      # test: press a calling unit, you should see call/devNN
```

## 6. Redis

```bash
sudo systemctl enable --now redis-server
redis-cli ping     # -> PONG
```

`nodeuimanager.service` has `Requires=redis.service`. On Raspberry Pi OS `redis.service` is an alias of
`redis-server.service`; if `systemctl status redis` says "not found", change the unit to `redis-server.service`.

## 7. Services

```bash
sudo cp /home/digitech/WIFI_NCS/system/nodeuimanager.service /etc/systemd/system/
sudo cp /home/digitech/WIFI_NCS/system/cumanager.service     /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now nodeuimanager cumanager
ncs                # all three should say "running"
```

`cumanager.service` runs `/usr/bin/python`. On images where only `python3` exists, change `ExecStart` to
`/usr/bin/python3`.

## 8. Sudo rights for the server

The server runs as `digitech` and calls `sudo date -s`, `sudo hwclock -w` and `sudo reboot` (Settings page →
time sync / reboot). The `ncs` command also uses `sudo systemctl`. The default Pi user has password-less sudo; if
your user does not, add a rule with `sudo visudo -f /etc/sudoers.d/ncs`:

```
digitech ALL=(root) NOPASSWD: /usr/bin/date, /usr/sbin/hwclock, /usr/sbin/reboot, /usr/bin/systemctl, /usr/sbin/ifconfig
```

## 9. TV display (kiosk)

```bash
sudo cp /home/digitech/WIFI_NCS/system/tv-autostart.txt /etc/xdg/lxsession/LXDE-pi/autostart
```

At boot Chromium opens `display/start.html` full screen. That page shows `splash.png` and redirects to
`http://localhost:8001` as soon as the server answers. `--autoplay-policy=no-user-gesture-required` lets the
voice announcements play without a click.

On newer Raspberry Pi OS (Bookworm, Wayland/labwc) the LXDE autostart file is not used – run `display/kiosk.sh`
from `~/.config/labwc/autostart` instead, or switch to X11 in `raspi-config` → Advanced → Wayland.

## 10. Cron jobs

```bash
crontab /home/digitech/WIFI_NCS/system/crontab.txt
crontab -l
```

| Schedule | Job |
|---|---|
| every minute | `system/wifi-check.sh` – ping the router, restart `wlan0` if it fails |
| 00:30 on the 1st of each month | `server/cleanup-logs.sh` – delete call logs older than 60 days |

Optionally add `tools/diskcheck.sh` (e.g. hourly) to clear syslog when `/` is over 85 % full:

```
0 * * * * /home/digitech/WIFI_NCS/tools/diskcheck.sh
```

Edit `GATEWAY="192.168.0.1"` in `system/wifi-check.sh` to the site router's IP.

## 11. Configure the system

1. Open `http://<pi-ip>:8001/settings` (login `admin`).
2. Add the beds: **Device** = `01`…`32` (matches the calling unit's `devNN`), **Room** = text shown on the display,
   **Section** = ward / floor.
3. Set hospital name / logo, extra button texts, escalation times, audio output (HDMI / jack).
4. Set each Wi-Fi calling unit's MQTT broker to the Pi's IP, port 1883, and its device number.
5. Press each unit and check it appears on the display and in `ncs logs`.

## 12. Optional: system check page

`tools/systemcheck/` is a small FastAPI app that checks the activation key, the RTC, and the Wi-Fi link.

```bash
pip3 install --break-system-packages fastapi uvicorn cryptography
cd /home/digitech/WIFI_NCS/tools/systemcheck
uvicorn main:app --host 0.0.0.0 --port 8000
```

Put the device's activation key (hex signature of the Pi CPU serial) in `tools/systemcheck/activation.key`
(ignored by git). See *Known issues* in [OPERATIONS.md](OPERATIONS.md).
