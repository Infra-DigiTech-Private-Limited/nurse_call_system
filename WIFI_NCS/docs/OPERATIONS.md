# WIFI_NCS – Operations, maintenance and troubleshooting

## The `ncs` command

`ncs` is a bash script in the folder root. Link it once: `sudo ln -sf /home/digitech/WIFI_NCS/ncs /usr/local/bin/ncs`.

| Command | Does |
|---|---|
| `ncs` / `ncs status` | Shows whether the server, the Wi-Fi bridge and Mosquitto are running, whether port 8001 answers, and all page addresses |
| `ncs restart` | Restarts Mosquitto, `nodeuimanager` and `cumanager` |
| `ncs stop` / `ncs start` | Stops / starts the server and the bridge |
| `ncs logs` | Live log of the Wi-Fi bridge – every call from a unit appears here |
| `ncs logs server` | Live server log (`journalctl -u nodeuimanager -f`) |
| `ncs help` | Help text |

## Useful commands

```bash
mosquitto_sub -h localhost -t '#' -v               # watch all MQTT traffic
mosquitto_pub -h localhost -t call/dev05 -m nurse  # simulate a nurse call on bed 05
mosquitto_pub -h localhost -t reset/dev05 -m reset # reset bed 05
curl -s localhost:8001/beds | python3 -m json.tool # bed list with status
redis-cli GET data                                 # stored bed list
ls server/logs/                                    # one file per day
```

## Maintenance tools (`tools/`)

| Tool | What it does | Careful |
|---|---|---|
| `diskcheck.sh` | If `/` is ≥ 85 % full, empties `/var/log/syslog` and `/var/log/daemon.log` | safe |
| `factoryreset.sh` | `redis-cli SET data "[]"` – **deletes every bed**. Restart the server afterwards (`ncs restart`) | destructive |
| `systemcheck/` | FastAPI page (`uvicorn main:app --port 8000`) that checks activation key, RTC (DS3231 at I2C 0x68) and Wi-Fi, reporting over a WebSocket | see known issues |

## Backups

What to back up from a working Pi:

- `server/.env` (passwords)
- Redis: `redis-cli SAVE`, then copy `/var/lib/redis/dump.rdb` (beds, options, reminders)
- `server/static/img/` and `server/static/voice/` if logos / voices were uploaded through Settings
- `server/logs/` if the call history must be kept

## Troubleshooting

| Symptom | Check |
|---|---|
| Display shows splash forever | `ncs` – is the server running? `ncs logs server` for errors. Is Redis running (`redis-cli ping`)? |
| A unit's press does not appear | `ncs logs` while pressing. Nothing → unit not on the Wi-Fi or wrong broker IP. "Invalid device" → unit number outside 01–32 |
| Bridge logs `HTTP error 400` | The bed is not in the bed list (add it in Settings), or the bed already has an active call |
| Units stopped after a router change | The Pi's IP changed – set a fixed IP / DHCP reservation and update the units |
| Unit LED does not follow the display | New firmware must subscribe to `led/devNN` (two-digit). Old firmware uses `devNN` with `nurse/emer/reset` |
| No sound | Settings → Audio output (HDMI vs jack), `PUT /audio-output/test`; Chromium must have `--autoplay-policy=no-user-gesture-required` |
| Report empty / too slow | Date range outside the 90-day window, or more than 60 MB of log in range – choose a shorter range |
| Wi-Fi drops | `system/wifi-check.sh` restarts `wlan0` when the gateway does not answer; check `GATEWAY` is the right router IP |
| Disk full | Run `tools/diskcheck.sh`; check `server/logs/` size |
| Time wrong after power cut | RTC missing or not set; open Settings and save (sends the browser time) |

## Updating the software

```bash
cd ~/nurse_call_system && git pull
rsync -av --exclude node_modules --exclude logs --exclude .env \
      ~/nurse_call_system/WIFI_NCS/ /home/digitech/WIFI_NCS/
cd /home/digitech/WIFI_NCS/server && npm ci
ncs restart
```

## Known issues / behaviour to note

These are in the current code and are documented here so they are not a surprise:

1. **Emergency only upgrades an active call.** `PUT /emergency/:device` sets status 5 only if the bed already has
   a call (status 1–4 or 6). An emergency press on an idle bed is ignored (400).
2. **Adding, editing or deleting a bed resets every bed** (all active calls are cleared).
3. **Bed management routes are public.** `/beds*` is whitelisted so calling units can read the bed list, which
   also allows `POST/PUT/DELETE /beds` without a login. `/reboot` is also public.
4. **MQTT broker is open** (`allow_anonymous true`, no TLS). Keep the system on its own Wi-Fi network.
5. `tools/systemcheck/verify.py` returns `True` even when the signature check fails, so the activation check never
   blocks. `checkFirmware.py` looks for the old folders `uiManager` and `logic`, and also always returns `True`.
6. `server/cleanup-logs.sh` (cron, 60 days) deletes logs earlier than the server's own 90-day window.
7. `server/index.js` sets `NODE_TLS_REJECT_UNAUTHORIZED=0` (accepts self-signed certificates for the central
   XMPP server).
8. Uploaded images and voices keep their original file names (spaces allowed); some names in `static/img/` and
   `static/voice/` contain spaces.
