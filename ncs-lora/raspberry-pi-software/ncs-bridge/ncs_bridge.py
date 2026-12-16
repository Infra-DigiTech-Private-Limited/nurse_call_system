#!/usr/bin/env python3
"""
ncs_bridge.py - LoRa nurse call GATEWAY (Arduino) -> Raspberry Pi backend (port 8001)

The gateway prints one line per NEW call (9600 baud), e.g.

    NURSE,18,65,87       CODE, bed, -RSSI, battery%   (battery only from battery units)
    EMER,3,72
    B1-R18,NURSE,65,87   (also accepted: gateway built with PI_OUTPUT_FORMAT 1)

Each line becomes the HTTP call the backend already has:

    NURSE -> PUT /call/<bed>        EXTRA1 -> PUT /extra1/<bed>
    RESET -> PUT /reset/<bed>       EXTRA2 -> PUT /extra2/<bed>
    EMER  -> PUT /emergency/<bed>   EXTRA3 -> PUT /extra3/<bed>

<bed> is 2 digits ("01"). Body: {"rssi": -65, "battery": 87}. "rssi" is always sent: the
backend uses it to know the event came from LoRa.

Serial reading never waits for the backend: events go into a queue and a worker thread
sends them (with retries if the backend is restarting), so no call is lost while the
backend is slow.

Settings (environment, normally from /etc/ncs-bridge.conf via the systemd service):
    NCS_LORA_PORT   auto | /dev/serial0 | /dev/ttyUSB0 | /dev/ttyACM0   (default auto)
    NCS_LORA_BAUD   9600
    NCS_BACKEND     http://localhost:8001
    NCS_STATION     label for the log only (e.g. "Station 1")
    NCS_COOLDOWN    seconds: the same CODE for a bed again within this time is ignored, but only
                    if nothing else came from that bed in between (default 3). NURSE, RESET,
                    NURSE within 3 s therefore all go through.

Run by hand:   python3 ncs_bridge.py -v
Test, no HW:   echo "NURSE,18,65,87" | python3 ncs_bridge.py --stdin
Needs:         python3-serial   (sudo apt install python3-serial)
"""
import argparse
import glob
import json
import logging
import os
import queue
import re
import sys
import threading
import time
import urllib.error
import urllib.request

BACKEND = os.environ.get("NCS_BACKEND", "http://localhost:8001").rstrip("/")
BAUD = int(os.environ.get("NCS_LORA_BAUD", "9600"))
PORT = os.environ.get("NCS_LORA_PORT", "auto").strip()
STATION = os.environ.get("NCS_STATION", "")
COOLDOWN = float(os.environ.get("NCS_COOLDOWN", "3"))

ROUTES = {
    "NURSE": "call",
    "RESET": "reset",
    "EMER": "emergency",
    "EXTRA1": "extra1",
    "EXTRA2": "extra2",
    "EXTRA3": "extra3",
}

# [Bx-Rnn,]CODE,bed[,rssi[,battery]]  or  Bx-Rnn,CODE,rssi[,battery]
LINE_RE = re.compile(
    r"^(?:B[0-9?]+-R(?P<room>\d{1,3}),)?"
    r"(?P<code>NURSE|RESET|EMER|EXTRA1|EXTRA2|EXTRA3)"
    r"(?:,(?P<a>-?\d+))?(?:,(?P<b>-?\d+))?(?:,(?P<c>-?\d+))?\s*$"
)

log = logging.getLogger("ncs-bridge")


def parse_line(line):
    """Return (code, device, body) or None for anything that is not an event line."""
    m = LINE_RE.match(line.strip())
    if not m:
        return None
    code = m.group("code")
    nums = [m.group(k) for k in ("a", "b", "c") if m.group(k) is not None]
    if m.group("room") is not None:          # B1-R18,NURSE,rssi[,batt]
        bed = m.group("room")
    else:                                    # NURSE,bed[,rssi[,batt]]
        if not nums:
            return None
        bed, nums = nums[0], nums[1:]
    bed_i = int(bed)
    if bed_i < 1 or bed_i > 238:
        return None
    rssi = nums[0] if len(nums) >= 1 else None
    batt = nums[1] if len(nums) >= 2 else None
    body = {"rssi": -abs(int(rssi)) if rssi is not None else 0}
    if batt is not None:
        body["battery"] = max(0, min(100, int(batt)))
    return code, "%02d" % bed_i, body


def put(code, device, body, retries=5):
    url = "%s/%s/%s" % (BACKEND, ROUTES[code], device)
    data = json.dumps(body).encode()
    for attempt in range(1, retries + 1):
        req = urllib.request.Request(url, data=data, method="PUT",
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                log.info("%s bed %s -> HTTP %s", code, device, r.status)
                return True
        except urllib.error.HTTPError as e:
            # 400 = backend refused (call already active / nothing to reset), 404 = bed not
            # configured. Retrying does not change either.
            log.warning("%s bed %s -> HTTP %s %s", code, device, e.code,
                        e.read().decode(errors="replace")[:120])
            return False
        except Exception as e:                      # backend down / restarting
            log.error("%s bed %s attempt %d/%d failed: %s", code, device, attempt, retries, e)
            time.sleep(min(attempt * 2, 10))
    log.error("%s bed %s GIVEN UP after %d attempts (backend at %s?)", code, device, retries, BACKEND)
    return False


class Bridge:
    def __init__(self):
        self.q = queue.Queue(maxsize=200)
        self.last = {}                               # device -> (last code, time)
        threading.Thread(target=self._worker, daemon=True).start()

    def handle(self, line):
        parsed = parse_line(line)
        if not parsed:
            if line.strip():
                log.debug("ignored: %r", line.strip())
            return False
        code, device, body = parsed
        now = time.monotonic()
        # Drop only a true repeat: the same code for this bed with nothing else in between.
        # (The gateway already removes radio retries; this is a second safety net.)
        last_code, last_t = self.last.get(device, (None, -1e9))
        if code == last_code and now - last_t < COOLDOWN:
            log.info("duplicate ignored: %s", line.strip())
            return False
        self.last[device] = (code, now)
        log.info("RX %s", line.strip())
        try:
            self.q.put_nowait((code, device, body))
        except queue.Full:
            log.error("queue full, dropped %s", line.strip())
            return False
        return True

    def _worker(self):
        while True:
            code, device, body = self.q.get()
            try:
                put(code, device, body)
            except Exception as e:
                log.error("send error: %s", e)
            finally:
                self.q.task_done()

    def drain(self):
        self.q.join()


def find_port():
    if PORT and PORT.lower() != "auto":
        return PORT if os.path.exists(PORT) else None
    # USB gateway first (Uno = ttyACM, Nano/CH340 = ttyUSB), then the header UART.
    for pat in ("/dev/ttyACM*", "/dev/ttyUSB*", "/dev/serial0", "/dev/ttyAMA0", "/dev/ttyS0"):
        found = sorted(glob.glob(pat))
        if found:
            return found[0]
    return None


def run_serial(bridge):
    import serial                                    # python3-serial
    while True:
        port = find_port()
        if not port:
            log.warning("gateway serial port not found (NCS_LORA_PORT=%s), retrying in 5 s", PORT)
            time.sleep(5)
            continue
        try:
            log.info("opening %s @ %d", port, BAUD)
            ser = serial.Serial()
            ser.port, ser.baudrate, ser.timeout = port, BAUD, 1
            ser.dtr = False                          # USB Uno: try not to reset it on open
            ser.open()
            ser.reset_input_buffer()
            while True:
                raw = ser.readline()
                if raw:
                    bridge.handle(raw.decode("utf-8", errors="replace"))
        except Exception as e:
            log.error("serial error on %s: %s - reopening in 3 s", port, e)
            try:
                ser.close()
            except Exception:
                pass
            time.sleep(3)


def main():
    ap = argparse.ArgumentParser(description="LoRa nurse call gateway -> backend bridge")
    ap.add_argument("--stdin", action="store_true", help="read lines from stdin (testing)")
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args()
    logging.basicConfig(level=logging.DEBUG if a.verbose else logging.INFO,
                        format="%(asctime)s %(levelname)s " + (STATION + " " if STATION else "") + "%(message)s")
    log.info("ncs-bridge start: backend %s, port %s, baud %d", BACKEND, PORT, BAUD)
    bridge = Bridge()
    if a.stdin:
        for line in sys.stdin:
            bridge.handle(line)
        bridge.drain()
    else:
        run_serial(bridge)


if __name__ == "__main__":
    main()
