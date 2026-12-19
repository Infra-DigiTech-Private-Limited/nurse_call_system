#!/usr/bin/env python3
"""
Hub -> Nurse Calling System bridge.

Reads frames from the hub over TCP (localhost:1234) and turns them into
PUT requests on the Node server (port 8001).

Frame formats (unchanged from the old script):
    *GGTDD#   call     GG = hub group, T = type letter, DD = device in group
                       R = call, E = emergency, T = extra1 (toilet),
                       H = extra2 (house keeping), P = extra3 (pantry),
                       M = extra4
    -GGDD#    reset

device number sent to the server = (GG - 1) * 28 + DD

What changed compared with the old script:
  * A garbled frame can no longer crash the script (the old one died with an
    uncaught ValueError / IndexError, then needed a restart).
  * Frames are matched strictly. Anything that is not a complete valid frame
    is thrown away and logged, and the reader re-syncs on the next frame.
  * HTTP calls run in a worker thread with a 3 s timeout, so a slow server
    never stops the script from reading the hub.
  * One keep-alive HTTP connection to 127.0.0.1 instead of a new connection
    to "localhost" for every call.
  * Every raw chunk from the hub is logged with a timestamp
    (hub_bridge.log). If a bed ever shows the wrong call type again, the log
    shows whether the HUB sent the wrong letter or the script misread it.
  * Reconnect delay 5 s -> 2 s.
"""
import logging
import queue
import re
import socket
import threading
import time
from logging.handlers import RotatingFileHandler

import requests

HOST = 'localhost'
PORT = 1234
RECONNECT_DELAY = 2
BUFFER_SIZE = 1024
COOLDOWN = 5                 # seconds to suppress duplicate (device, type)
DEVICES_PER_GROUP = 28       # same multiplier as the old script
API = 'http://127.0.0.1:8001'
HTTP_TIMEOUT = 3
LOG_FILE = 'hub_bridge.log'

CALL_TYPES = {
    'R': 'call',
    'E': 'emergency',
    'T': 'extra1',
    'H': 'extra2',
    'P': 'extra3',
    'M': 'extra4',
}

# A complete call frame or a complete reset frame - nothing else matches.
FRAME_RE = re.compile(rb'\*(\d{2})([REPTHM])(\d{2})#|-(\d{2})(\d{2})#')
MAX_FRAME_LEN = 7            # "*01R05#"

# ---------------------------------------------------------------- logging
log = logging.getLogger('hub')
log.setLevel(logging.INFO)
_fmt = logging.Formatter('%(asctime)s.%(msecs)03d %(message)s', '%H:%M:%S')
for _h in (logging.StreamHandler(),
           RotatingFileHandler(LOG_FILE, maxBytes=1_000_000, backupCount=3)):
    _h.setFormatter(_fmt)
    log.addHandler(_h)

# ------------------------------------------------------------ HTTP worker
jobs = queue.Queue()
session = requests.Session()
last_sent = {}               # {(device, endpoint): timestamp}


def worker():
    while True:
        key, url, raw = jobs.get()
        t0 = time.time()
        try:
            r = session.put(url, json={}, timeout=HTTP_TIMEOUT)
            log.info('PUT %s -> %s in %d ms (frame %s)',
                     url, r.status_code, (time.time() - t0) * 1000, raw)
        except Exception as e:  # never let the worker die
            log.info('HTTP error for %s (frame %s): %s', url, raw, e)
            # let a repeat press try again instead of being treated as a duplicate
            last_sent.pop(key, None)
        finally:
            jobs.task_done()


# ----------------------------------------------------------------- parsing
def device_number(group, dev):
    g, d = int(group), int(dev)
    if g < 1 or d < 1 or d > DEVICES_PER_GROUP:
        return None
    return str((g - 1) * DEVICES_PER_GROUP + d).zfill(2)


def extract_frames(buf):
    """Return (list of complete valid frames, leftover bytes to keep)."""
    frames = []
    pos = 0
    for m in FRAME_RE.finditer(buf):
        if m.start() > pos:
            log.info('discarded garbage %r', buf[pos:m.start()])
        frames.append(m)
        pos = m.end()

    rest = buf[pos:]
    # Keep only what could still become a frame (starts at the last * or -).
    cut = max(rest.rfind(b'*'), rest.rfind(b'-'))
    if cut == -1:
        if rest.strip():
            log.info('discarded garbage %r', rest)
        return frames, b''
    if cut > 0 and rest[:cut].strip():
        log.info('discarded garbage %r', rest[:cut])
    partial = rest[cut:]
    if len(partial) >= MAX_FRAME_LEN:      # too long to ever become valid
        log.info('discarded garbage %r', partial)
        return frames, b''
    return frames, partial


def handle_frame(m):
    raw = m.group(0).decode('ascii')
    if m.group(1) is not None:
        group, letter, dev = m.group(1).decode(), m.group(2).decode(), m.group(3).decode()
        endpoint = CALL_TYPES[letter]
    else:
        group, dev = m.group(4).decode(), m.group(5).decode()
        endpoint = 'reset'

    device = device_number(group, dev)
    if device is None:
        log.info('ignored (device out of range): %s', raw)
        return

    key = (device, endpoint)
    now = time.time()
    if now - last_sent.get(key, 0) < COOLDOWN:
        log.info('ignored duplicate: %s', raw)
        return

    last_sent[key] = now
    log.info('frame %s -> %s device %s', raw, endpoint, device)
    jobs.put((key, f'{API}/{endpoint}/{device}', raw))


# ------------------------------------------------------------------ socket
def listen_forever():
    while True:
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
                s.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
                log.info('connecting to %s:%s ...', HOST, PORT)
                s.connect((HOST, PORT))
                log.info('connected, listening')
                buf = b''

                while True:
                    data = s.recv(BUFFER_SIZE)
                    if not data:
                        log.info('connection closed, reconnecting')
                        break

                    log.info('RAW %r', data)      # exactly what the hub sent
                    buf += data
                    frames, buf = extract_frames(buf)
                    for m in frames:
                        try:
                            handle_frame(m)
                        except Exception:
                            log.exception('could not handle frame %r', m.group(0))

        except KeyboardInterrupt:
            log.info('exiting')
            break
        except OSError as e:
            log.info('socket error: %s (retry in %ss)', e, RECONNECT_DELAY)
        except Exception:
            log.exception('unexpected error (retry in %ss)', RECONNECT_DELAY)

        time.sleep(RECONNECT_DELAY)


if __name__ == '__main__':
    threading.Thread(target=worker, daemon=True).start()
    listen_forever()