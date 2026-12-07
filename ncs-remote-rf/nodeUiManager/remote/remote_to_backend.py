#!/usr/bin/env python3
#python3 remote_to_backend.py --remote-port /dev/ttyUSB0
"""
remote_to_backend.py - ESP32 RF remote  ->  nurse call backend (Node, port 8001).

NO LoRa, NO gateway Uno, NO MQTT needed. The ESP32 prints one line per remote
button press over USB:

    NCS,<unit>,<CALL|EMER|RESET>

and this script turns each line into the same HTTP request a Wi-Fi calling unit
sends to the backend:

    Button 1 (CALL)   ->  PUT /call/<device>
    Button 2 (EMER)   ->  PUT /extra1/<device>      (TOILET call)   <- default
                          PUT /emergency/<device>   with --button2 emergency
    Button 3 (RESET)  ->  PUT /reset/<device>

The backend then does everything it does for any calling unit: updates the
display board, plays the announcement, logs the call, counts it for the report
and notifies the other systems.

<device> is the unit number zero-padded to 2 digits ("04"). These are the same
ids as the Device column of the Beds tab in Settings, so a remote for bed 04
needs a bed with device "04" in the bed list.

Button 2 is a TOILET call by default. The backend accepts a toilet call only
while the bed is idle (no other call active); if the bed already has a call, the
press is ignored and the reason is written to the log.

With --button2 emergency, button 2 is an EMERGENCY again. An EMERGENCY press
while the bed is idle then first raises a normal call, because the backend only
accepts an emergency on top of an active call. Turn this off with
--no-emergency-from-idle.

TWO REMOTES PRESSED AT THE SAME MOMENT
All remotes share one 433 MHz channel, so one receiver hears only the stronger
of two remotes transmitting together. A second ESP32 receiver at the other end
of the ward hears the OTHER remote more strongly, so between them both presses
are received. Give every receiver port after --remote-port; a press heard by
both receivers is sent to the backend once.

Run:
    python3 remote_to_backend.py --remote-port /dev/serial0 /dev/ttyUSB0
    python3 remote_to_backend.py --remote-port /dev/ttyUSB0
    python3 remote_to_backend.py --remote-port /dev/ttyUSB0 --map 1=4,2=5
    python3 remote_to_backend.py --remote-port /dev/ttyUSB0 --button2 emergency

Dependencies:  pip3 install pyserial requests
"""
import argparse
import logging
import threading
import time

import requests
import serial

logging.basicConfig(format="%(asctime)s - %(levelname)s - %(message)s",
                    level=logging.INFO)
log = logging.getLogger("remote")

REMOTE_BAUD = 115200
HTTP_TIMEOUT = 4          # seconds per request
HTTP_RETRIES = 3          # a press must not be lost because the backend is restarting
RETRY_DELAY = 1.0
RECONNECT_DELAY = 5
MAX_UNIT = 100
ACTIONS = ("CALL", "EMER", "RESET")
# One press often reaches the Pi 2-3 times: the remote repeats its code while
# the button is held, and a frame lost in the air splits that into two
# "presses". A line is skipped ONLY when it repeats the button that the SAME
# unit sent last, within this many seconds. Any change of button counts at
# once (CALL -> RESET -> CALL in quick succession all go through), and a
# different unit is never blocked, so two remotes pressed together both count.
DUPLICATE_WINDOW = 0.8

# Bed status numbers used by the backend, for readable log lines.
STATUS_NAMES = {0: "IDLE", 1: "CALLING (nurse)", 2: "CALLING (toilet)",
                3: "CALLING (housekeeping)", 4: "CALLING (pantry)",
                5: "EMERGENCY", 6: "CALLING (extra 4)"}


def parse_line(line: str):
    """Return (unit, action) for a valid 'NCS,<unit>,<ACTION>' line, else None.
    Any other text from the ESP32 (boot messages, debug) is ignored."""
    parts = line.strip().split(",")
    if len(parts) != 3 or parts[0] != "NCS" or not parts[1].isdigit():
        return None
    unit, action = int(parts[1]), parts[2].upper()
    if action not in ACTIONS or not (1 <= unit <= MAX_UNIT):
        log.warning(f"ignored bad line: {line.strip()}")
        return None
    return unit, action


def parse_map(text: str):
    """'1=4,2=5' -> {1: 4, 2: 5}  (remote unit on the ESP32 page -> bed device)"""
    result = {}
    for pair in text.split(","):
        pair = pair.strip()
        if not pair:
            continue
        left, sep, right = pair.partition("=")
        if not (sep and left.strip().isdigit() and right.strip().isdigit()):
            raise ValueError(f"bad --map entry '{pair}' (use 1=4,2=5)")
        result[int(left)] = int(right)
    if not result:
        raise ValueError("--map is empty")
    return result


class Backend:
    """Thin client for the nurse call backend."""

    def __init__(self, base_url: str):
        self.base = base_url.rstrip("/")
        self.session = requests.Session()

    def _request(self, method: str, path: str):
        last = None
        for attempt in range(1, HTTP_RETRIES + 1):
            try:
                return self.session.request(method, self.base + path,
                                            timeout=HTTP_TIMEOUT)
            except requests.RequestException as e:
                last = e
                log.warning(f"backend not reachable ({e.__class__.__name__}), "
                            f"try {attempt}/{HTTP_RETRIES}")
                time.sleep(RETRY_DELAY)
        log.error(f"backend unreachable - button press LOST: {method} {path} ({last})")
        return None

    def put(self, path: str):
        return self._request("PUT", path)

    def bed_status(self, device: str):
        """Returns (status, state): state is 'ok', 'unknown' (bed not in the
        list) or 'unreachable'."""
        r = self._request("GET", f"/beds/{device}")
        if r is None:
            return None, "unreachable"
        if r.status_code == 404:
            return None, "unknown"
        try:
            return int(r.json().get("status", 0)), "ok"
        except Exception:
            return None, "unreachable"


class RemoteBridge:
    def __init__(self, backend: Backend, unit_map=None, emergency_from_idle=True,
                 button2="toilet"):
        self.backend = backend
        self.unit_map = unit_map              # None = unit N -> device N
        self.emergency_from_idle = emergency_from_idle
        self.button2 = button2                # "toilet" or "emergency"
        self._last_by_unit = {}               # unit -> (last action, time of last line)
        self._lock = threading.Lock()         # several receivers share one bridge

    # ---- helpers -------------------------------------------------------
    def _explain_refusal(self, device: str, what: str):
        """The backend answered 400. Say WHY, so an installer can fix it."""
        status, state = self.backend.bed_status(device)
        if state == "unknown":
            log.error(f"device {device}: NOT in the bed list - add it on the "
                      f"Beds tab in Settings (or fix --map). {what} not sent.")
        elif state == "ok":
            log.info(f"device {device}: {what} ignored (bed status is {status})")

    # ---- actions -------------------------------------------------------
    def call(self, device: str):
        r = self.backend.put(f"/call/{device}")
        if r is None:
            return
        if r.ok:
            log.info(f"device {device}: CALL sent")
        else:
            self._explain_refusal(device, "CALL")

    def toilet(self, device: str):
        """Toilet call (backend /extra1). Accepted only while the bed is idle."""
        r = self.backend.put(f"/extra1/{device}")
        if r is None:
            return
        if r.ok:
            log.info(f"device {device}: TOILET call sent")
        else:
            self._explain_refusal(device, "TOILET call")

    def reset(self, device: str):
        r = self.backend.put(f"/reset/{device}")
        if r is None:
            return
        if r.ok:
            log.info(f"device {device}: RESET sent")
        elif r.status_code == 404:
            log.error(f"device {device}: NOT in the bed list - RESET not sent")
        else:
            log.info(f"device {device}: RESET ignored (nothing active to reset)")

    def emergency(self, device: str):
        r = self.backend.put(f"/emergency/{device}")
        if r is None:
            return
        if r.ok:
            log.info(f"device {device}: EMERGENCY sent")
            return

        # Refused. Either the bed is idle (no call to escalate), already in
        # emergency, or not in the bed list.
        status, state = self.backend.bed_status(device)
        if state == "ok" and status == 0 and self.emergency_from_idle:
            log.info(f"device {device}: no active call - raising CALL first, "
                     f"then EMERGENCY")
            rc = self.backend.put(f"/call/{device}")
            if rc is not None and rc.ok:
                re_ = self.backend.put(f"/emergency/{device}")
                if re_ is not None and re_.ok:
                    log.info(f"device {device}: EMERGENCY sent")
                else:
                    log.warning(f"device {device}: call raised, but EMERGENCY "
                                f"was refused")
            else:
                log.warning(f"device {device}: could not raise the call")
        elif state == "unknown":
            log.error(f"device {device}: NOT in the bed list - EMERGENCY not sent")
        elif state == "ok":
            log.info(f"device {device}: EMERGENCY ignored (bed status is {status})")

    # ---- entry point for one serial line --------------------------------
    def handle_line(self, line: str):
        # Lines from several receivers arrive on different threads. Handle
        # one at a time so the duplicate filter and the bed state checks
        # always see a consistent picture.
        with self._lock:
            self._handle_line(line)

    def _handle_line(self, line: str):
        parsed = parse_line(line)
        if not parsed:
            return
        unit, action = parsed
        number = unit
        if self.unit_map is not None:
            number = self.unit_map.get(unit)
            if number is None:
                log.warning(f"remote unit {unit} is not in --map; ignored")
                return
        device = f"{number:02d}"

        # Drop a repeat of the SAME press (see DUPLICATE_WINDOW). Only the
        # last button of this one unit is compared, so pressing a different
        # button - or a different remote - is never skipped.
        now = time.monotonic()
        prev = self._last_by_unit.get(unit)
        self._last_by_unit[unit] = (action, now)
        if prev is not None and prev[0] == action and now - prev[1] < DUPLICATE_WINDOW:
            log.info(f"remote unit {unit} button {ACTIONS.index(action) + 1}: "
                     f"repeat of the same press - skipped")
            return

        button2 = self.toilet if self.button2 == "toilet" else self.emergency
        label = "TOILET" if (action == "EMER" and self.button2 == "toilet") else action
        log.info(f"remote unit {unit} pressed button {ACTIONS.index(action) + 1} "
                 f"({label}) -> device {device}")
        {"CALL": self.call, "EMER": button2, "RESET": self.reset}[action](device)

        # Say plainly what state the bed is in now, so the log alone shows
        # whether the press did what was expected (no need to watch the TV).
        status, state = self.backend.bed_status(device)
        if state == "ok":
            log.info(f"device {device}: bed is now {STATUS_NAMES.get(status, status)}")


def run(port: str, bridge: RemoteBridge):
    """Read one ESP32 receiver forever. With several receivers, one of these
    runs per port in its own thread (see main)."""
    while True:
        ser = None
        try:
            ser = serial.Serial()           # configure BEFORE open so the
            ser.port, ser.baudrate = port, REMOTE_BAUD
            ser.timeout = 0.5               # ESP32 is not auto-reset by
            ser.dtr = False                 # DTR/RTS when we connect
            ser.rts = False
            ser.open()
            log.info(f"remote receiver link up ({port})")
            while True:
                raw = ser.readline()
                if raw:
                    bridge.handle_line(raw.decode(errors="replace"))
        except Exception as e:
            log.warning(f"remote receiver lost: {e}; retry in {RECONNECT_DELAY}s")
            try:
                if ser:
                    ser.close()
            except Exception:
                pass
            time.sleep(RECONNECT_DELAY)


def main():
    ap = argparse.ArgumentParser(description="ESP32 RF remote -> nurse call backend")
    ap.add_argument("--remote-port", required=True, nargs="+",
                    help="serial port(s) of the ESP32 receiver(s), e.g. "
                         "/dev/serial0  or  /dev/serial0 /dev/ttyUSB0 for two "
                         "receivers placed at different ends of the ward")
    ap.add_argument("--url", default="http://localhost:8001",
                    help="backend base URL (default http://localhost:8001)")
    ap.add_argument("--map", metavar="MAP",
                    help="map remote unit numbers to bed devices, e.g. 1=4,2=5 "
                         "(default: unit N -> device N)")
    ap.add_argument("--button2", choices=("toilet", "emergency"), default="toilet",
                    help="what the remote's 2nd button sends (default: toilet)")
    ap.add_argument("--no-emergency-from-idle", action="store_true",
                    help="with --button2 emergency: ignore EMERGENCY when the bed "
                         "has no active call")
    args = ap.parse_args()

    unit_map = parse_map(args.map) if args.map else None
    bridge = RemoteBridge(Backend(args.url), unit_map,
                          emergency_from_idle=not args.no_emergency_from_idle,
                          button2=args.button2)
    ports = args.remote_port
    if len(ports) == 1:
        try:
            run(ports[0], bridge)
        except KeyboardInterrupt:
            pass
        return

    # Several receivers: each is read in its own thread. All of them feed the
    # same bridge, so a press heard by BOTH receivers is sent only once (the
    # second copy is caught by the duplicate filter in handle_line).
    log.info(f"{len(ports)} receivers: {', '.join(ports)}")
    for p in ports:
        threading.Thread(target=run, args=(p, bridge), daemon=True,
                         name=f"rx-{p}").start()
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()