# HUB_NCS – Operations, maintenance and troubleshooting

## The `ncs` command

Link once: `sudo ln -sf /home/digitech/HUB_NCS/ncs /usr/local/bin/ncs`.

| Command | Does |
|---|---|
| `ncs` / `ncs status` | Server and hub bridge running? Port 8001 answering? Page addresses |
| `ncs restart` | Restart `nodeuimanager` and `ncswire` |
| `ncs stop` / `ncs start` | Stop / start both |
| `ncs logs` | Follow `hub-bridge/hub_bridge.log` (falls back to `journalctl -u ncswire`) |
| `ncs logs server` | Follow the server journal |

`ncs` does not check socat – use `systemctl status socat-ttyS0`.

## Testing

```bash
# Raw serial: stop socat first, then watch the hub directly
sudo systemctl stop socat-ttyS0
stty -F /dev/ttyS0 2400 raw -echo && cat /dev/ttyS0      # press a bed – expect *01R07#
sudo systemctl start socat-ttyS0

# Through socat (what the bridge sees)
nc localhost 1234

# Without a hub: call the server directly (skips socat and the bridge)
curl -X PUT http://localhost:8001/call/07
curl -X PUT http://localhost:8001/reset/07
curl -s localhost:8001/beds | python3 -m json.tool
```

## Maintenance tools (`tools/`)

| Tool | Does | Careful |
|---|---|---|
| `diskcheck.sh` | Empties syslog / daemon.log if `/` ≥ 85 % full | safe |
| `factoryreset.sh` | `redis-cli SET data "[]"` – **deletes all beds**; run `ncs restart` after | destructive |
| `systemcheck/` | FastAPI self-test (activation key, DS3231 RTC, Wi-Fi) on port 8000 | see known issues |

## Backups

- `server/.env`
- Redis: `redis-cli SAVE` → `/var/lib/redis/dump.rdb`
- `server/static/img/`, `server/static/voice/` if files were uploaded in Settings
- `server/logs/` for call history

## Troubleshooting

| Symptom | Check |
|---|---|
| Display stuck on logo | `ncs`; `ncs logs server`; `redis-cli ping` |
| No calls at all | `systemctl status socat-ttyS0`; `ls /dev/ttyS0`; serial console disabled in `raspi-config`? TX/RX crossed? Converter powered? |
| `ncs logs` shows `connecting to localhost:1234` repeatedly | socat not running or `/dev/ttyS0` missing |
| `RAW` lines appear but `discarded garbage` | Wrong baud (must be 2400) or noise on the line / poor GND |
| `frame … -> call device 07` but `-> 400` | Bed `07` not in Settings, or bed already active |
| `ignored (device out of range)` | Hub sent bed > 28 or panel 00 – check hub firmware `PNO` |
| `ignored duplicate` | Normal – same call within 5 s |
| Hub 2 beds show as hub 1 | Hub 2 must run `MVV12` (`PNO EQU 02`) |
| Wrong call type | `hub_bridge.log` shows the exact letter the hub sent – compare with the hub's pulse-width table |
| No sound | Settings → Audio output; Chromium flag `--autoplay-policy=no-user-gesture-required` |
| Wi-Fi drops | `system/wifi-check.sh` – check `GATEWAY` IP |

## Updating the software

```bash
cd ~/nurse_call_system && git pull
rsync -av --exclude node_modules --exclude logs --exclude .env --exclude 'hub_bridge.log*' \
      ~/nurse_call_system/ncs-wired/hub/HUB_NCS_PI/ /home/digitech/HUB_NCS/
cd /home/digitech/HUB_NCS/server && npm ci
ncs restart
```

## Known issues / behaviour to note

1. **Emergency on an idle bed is ignored** – `E` only upgrades a bed that already has a call.
2. **Adding, editing or deleting a bed clears every active call.**
3. **No login needed for** bed add/edit/delete (`/beds*`), `/reboot`, the report page and `GET /logs`.
4. The server has routes for pages that are **not in this folder**: `/nursehead`, `/reminders-page`
   (`nursehead.html`, `reminders.html`) and the browser calling units `/bed/:id`, `/room/:id`, `/advanced/:id`
   (no `views/` folder). They return an error here; copy them from `WIFI_NCS/server` if needed.
5. The server connects to MQTT on localhost even though the wired system does not use it. Without Mosquitto it
   just keeps retrying in the background.
6. `tools/systemcheck/verify.py` returns `True` even when the signature check fails; `checkFirmware.py` checks old
   folder names (`uiManager`, `logic`) and also always returns `True`.
7. `NODE_TLS_REJECT_UNAUTHORIZED=0` is set in `index.js` (self-signed certificates for the central XMPP server).
