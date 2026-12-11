# One hospital, 2 or 3 nurse stations, one shared booster network

## The idea in one paragraph
All calling units, boosters and gateways use the SAME radio channel (443 MHz, SF7).
Each nurse station has its own **network ID**. Every calling unit carries the ID of its
station inside each packet. Every booster repeats packets of ALL stations, without changing
them. Each gateway only accepts packets with its own ID, so each Raspberry Pi only shows the
calls of its own rooms. No booster needs to know which room belongs to which station.

```
 Room units (station 1, ID BEEF) ─┐                     ┌─> Gateway 1 (BEEF) ─USB─> Pi 1
 Room units (station 2, ID BEF0) ─┼─> any booster(s) ───┼─> Gateway 2 (BEF0) ─USB─> Pi 2
 Room units (station 3, ID BEF1) ─┘   (repeats all)     └─> Gateway 3 (BEF1) ─USB─> Pi 3
```

## What to set on each device
| Device | Setting | File |
|---|---|---|
| Calling units of station 1 / 2 / 3 | `NET_ID 0xBEEF` / `0xBEF0` / `0xBEF1`, plus `NODE_ID = bed + 0x10` | top of the unit sketch (before `#include "wireless.h"`) |
| Gateway of station 1 / 2 / 3 | `NET_ID 0xBEEF` / `0xBEF0` / `0xBEF1` | top of `GATEWAY.ino` |
| Every booster | `BOOSTER_ID` unique in the whole hospital (0x02..0x0F); `NCS_NET_IDS` lists all stations | top of `BOOSTER.ino` |

- Bed numbers may repeat between stations (bed 1 of station 1 and bed 1 of station 2 are both fine).
- The Pi line is unchanged: `CODE,bed,rssi[,battery]`, e.g. `NURSE,18,65,87` (`PI_OUTPUT_FORMAT 0`).
- The Raspberry Pis get different IP addresses on the access point (DHCP); LoRa does not use IP.
- Your real calling-unit sketch must use the `wireless.h / wireless.ino / packet.h / nursenet.h`
  from `calling_unit/CALLING_UNIT/` (same API as before, adds retries). The OLD unit library has no retry, so a
  collided call would be lost.

## Your calling units (ready to upload)
- `calling_unit/CALLING_UNIT_BATTERY/`: your battery unit, version 4 (sends battery %), for the battery-circuit
  board with the soft power switch.
  - Any single press: the red sticker LED (A0) blinks 2 s at once; it does not wait for the gateway ACK.
    Every button sends; the radio still retries until the gateway ACKs (up to ~8 s).
  - Pin 5 (PD3) is set HIGH first thing in setup() to keep the board on, and set LOW when the blink and
    the radio are done, so the board switches itself off (15 s safety limit).
  - The button that powered the board is read straight away in setup(). Use Optiboot or no bootloader
    so the board starts before a short press ends.
- `calling_unit/CALLING_UNIT_POWER/`: your wall-power unit, version 4 (Serial 2400). Runs on the battery-circuit
  board with pin 5 (PD3) held HIGH, so it stays on.
  - Red sticker LED (A0) turns ON only when the gateway ACKs a call and stays ON until a reset is ACKed.
    Gateway off -> no ACK -> the LED does not change.
  - Reset: a single press always sends. Code blue (EXTRA2) is sent only after a nurse call was ACKed.
    Nurse, emergency, pantry and EXTRA1 always send.
- Buttons, LEDs, pins (NURSE 7, RESET 6, EMER 8, extras A3/A2/A4, sticker LED A0, door A1, signal LED A5,
  LoRa CS 10 / RST 9 / DIO0 2), battery reading and state machine are unchanged.
- Only `wireless.h`, `wireless.ino`, `packet.h` were replaced and `nursenet.h` added.
- Per unit set at the top of the sketch: `NODE_ID` (bed + 0x10), `NET_ID` (station), `FREQ_LORA` (same everywhere).
- Your old hex files use 433 MHz (VANA wing 1) and 443 MHz (KSHEMA wing 2). With shared boosters ALL
  stations must use ONE frequency (default 443 MHz) and are separated by NET_ID instead.
- Battery unit: debug output (`MAIN_DEBUG`, `NURSE_DEBUG`, `SCHED_DEBUG`) is 0 in version 4 to save RAM and
  battery. Set them to 1 only on the bench.
- `calling_unit/CALLING_UNIT/` is only a simple test unit; use the two folders above for real rooms.

## How collisions are handled
On one radio channel two transmitters at the same moment can collide; no firmware can make that
physically impossible. What this design guarantees instead is that **a collision never loses a call**:

1. **Unit**: random wait 0-250 ms before sending, listens before talking, waits for the ACK from
   its gateway. No ACK in 1.5 s -> sends the same call again (up to 4 times, random growing waits).
2. **Boosters**: each booster has its own time slot (BOOSTER_ID), so boosters do not repeat at the
   same moment. If a booster hears another booster already repeat the call, it stays quiet (backup
   only if no ACK follows). Max 3 hops, never loops.
3. **Gateway**: ACKs only when the call is safely queued; duplicates (retries, two boosters) are
   printed once. EMER is printed first and has reserved queue space.
4. **Separation**: every record in the booster is per (station ID, packet), so calls of different
   stations never mix, even with the same bed number.

Capacity: one call with one booster hop uses about 0.18 s of air time (call + repeat + ACK + repeat).
Three stations pressing at the same moment are resolved by the retries within about 2-3 s.

## Placement rules
- Boosters that can hear each other should have different `(BOOSTER_ID - 2) % 4` values
  (e.g. 0x02, 0x03, 0x04, 0x05 in one area; 0x06.. can be reused further away).
- Up to 3 boosters in a chain between a room and its gateway.
- Place each gateway where at least one booster hears it well.

## If you need zero collisions between stations
Give each station its own frequency (e.g. 441 / 443 / 445 MHz, `FREQ_LORA` in every sketch;
check what your local regulations allow) and install one booster radio per station at each
booster point (3 booster boards side by side, or one board with 3 RA-02 modules). Stations
then never share air time. This costs more hardware; collisions inside one station are still
handled by the retry scheme above.

## Test before installing
Run the tests in README section 6 with units of all stations, then: press one unit of each station
at the same time, 20 times. Each Pi must show 20 calls of its own rooms only, none of the others.
