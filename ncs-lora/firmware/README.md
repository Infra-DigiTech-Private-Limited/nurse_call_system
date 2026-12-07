# Multi-booster LoRa nurse call: calling unit, booster, gateway

Folders (Arduino IDE sketches; each sketch folder is self-contained, open the `.ino` inside it):

| Folder | Files |
|---|---|
| `calling_unit/CALLING_UNIT/` | `CALLING_UNIT.ino` (test unit), `wireless.ino`, `wireless.h`, `packet.h`, `nursenet.h` |
| `booster/BOOSTER/` | `BOOSTER.ino`, `packet.h`, `nursenet.h` (no wireless lib) |
| `gateway/GATEWAY/` | `GATEWAY.ino`, `wireless.ino`, `wireless.h`, `packet.h`, `nursenet.h` |
| `calling_unit/CALLING_UNIT_BATTERY/` | battery calling unit (see HOSPITAL_SETUP.md); circuit: [`circuit/CALLING_UNIT_BATTERY_Circuit_Diagram.pdf`](calling_unit/CALLING_UNIT_BATTERY/circuit/CALLING_UNIT_BATTERY_Circuit_Diagram.pdf) |
| `calling_unit/CALLING_UNIT_POWER/` | wall-power calling unit (see HOSPITAL_SETUP.md) |
| `tests/` | host tests (g++ with stub Arduino/LoRa headers) |

`packet.h` is **byte-for-byte your original**. Library: `LoRa` by Sandeep Mistry. Pins and radio settings are unchanged (443 MHz, CS 10, RST 9, DIO0 2, SF7/BW125k/CR4-5/sync 0x12, no CRC).
Your real calling-unit main sketch was not supplied, so `wireless.h` keeps its public API (`init, loop, transmitDirect, setOnPacket/Ack/AckFail, lastTxPacketId, isAckPending`). `CALLING_UNIT.ino` is only a test sketch. NODE_ID is set in the main sketch before `#include "wireless.h"` (Arduino IDE concatenation; with PlatformIO pass `-DNODE_ID=...`).

## 1. What I found in the existing code (and how it is handled)

1. **Hop fields are not where the struct says.** On the wire the hop byte is `raw[11+dataN]`, but `f.hopN` sits at fixed offset 75, so `f.hopN`, `f.hops[]` and `usedLen()` never see it (your old booster already wrote `raw[11+dataN]` directly). I use the wire position and do not touch the layout.
2. **Checksum scope**: bytes 0..11+dataN except byte 4 (includes the hop byte). I keep it, and append hop entries *after* the checksummed part, so old units/gateway still accept forwarded frames. Cost: hop entries are not checksum-protected (diagnostic and routing hints only).
3. **Out-of-bounds read**: `pkt_verify` trusts `dataN`; a corrupted frame with dataN=200 reads past `raw[]`. `nn_parse_frame()` bounds-checks length, dataN, hopN before calling it.
4. **Old booster** blocked in `delay()` up to ~35 ms plus LBT waits while deaf, and the old wireless layer transmitted ACKs and ran `Serial` code inside the LoRa interrupt. New code: the interrupt only copies bytes into a 4-slot ring; everything else runs in `loop()`; the booster never blocks except during its own ~50 ms TX.
5. No retry, no backoff, `seq24` restarted at 0 after every reboot, no dedupe longer than 3 s. All changed (below).

## 2. Packet fields (wire format, unchanged)

`netId(2,0xBEEF LE) | src | dst | checksum | type | packetId(4) | dataN | data[dataN] | hopN | {nodeId,rssiN} x hopN`

| Field | Use |
|---|---|
| netId | network filter |
| src / dst | **original** sender / final destination. Never changed by boosters |
| checksum | XOR as in `packet.h` |
| type | 1 COMMAND, 2 DATA, 3 ACK |
| packetId | MSB = original source (room), low 24 bits = **sequence number** (random start per boot, +1 per new packet). Retries reuse it |
| dataN, data | DATA: `data[0]` = command (0x12 NURSE, 0x13 RESET, 0x14 EMER, 0x15-0x17 EXTRA1-3), optional `data[1]` battery %. ACK: `data[0]` = **next-hop hint** = last booster in the hop list of the packet it acknowledges (0 = heard directly) |
| hopN | **hop count**: number of boosters that forwarded it (max 3) |
| hop entries | booster ID + rssiN (= -RSSI dBm of the frame it received, e.g. 70 = -70 dBm) |

ID plan: gateway 0x01, boosters 0x02..0x0F, room = bed + 0x10 (0x11..0xFE), broadcast 0xFF.
**Building and room at the gateway**: room = NODE_ID - 0x10; building comes from the `BUILDINGS[]` table in `GATEWAY.ino` (edit it; the default 1-20/21-40/41-60/61-80 is only a placeholder). Unmapped beds print `B?-R..`. Output: `B1-R01,NURSE,65,87` (event, -RSSI as heard by the gateway, battery only if sent).

## 3. How it works

**Unit**: random wait 0..250 ms, light listen-before-talk, send. No ACK within 1500 ms -> retry the same packetId after random 0..250/500/1000 ms (binary exponential, max 4 sends), then `onAckFail`. A new `transmitDirect` while one is unconfirmed reports the old one through `onAckFail` (no silent drop).

**Booster** (any booster in range of any valid frame whose src/dst is room <-> gateway):
1. First hearing of (packetId,type) creates an entry and schedules `D = (class*4 + idSlot)*60 ms + rand(0..10 ms)`; class 0 if RSSI > -100 dBm, idSlot = (ID-2) mod 4. Slots are unique per booster (IDs 2-5), so boosters in the same class never pick the same slot.
2. If a copy with a higher hopN is overheard first, cancel (suppressed). If the gateway's ACK is overheard, cancel everything for that packet.
3. **Backup**: a suppressed booster waits 400 ms + idSlot*60 ms; if no ACK was heard by then it forwards its own copy.
4. **ACK routing**: the booster named in the ACK hint forwards at once (0-10 ms); on-path boosters (those that forwarded the uplink) after (1+idSlot)*60 ms; others after (5+idSlot)*60 ms, cancelled when a peer's ACK copy is overheard. The ACK keeps the gateway as src and the room as dst, so the unit's existing matching works.
5. **Multi-hop**: a booster that first hears a frame at hopN 1 or 2 forwards it again (hopN+1). Limit 3.
6. **Loops**: never forward if my ID is in the hop list, if hopN >= 3, or if (packetId,type) is in the 8-entry table (1 s window, shorter than the unit's 1.5 s ACK timeout so a unit retry is forwarded again).

**Gateway**: verifies, asks `acceptPacket()`; if the event is queued (or already known) it ACKs with the hint, else it stays silent so the sender retries. Queue 16 events, 4 reserved for EMER, EMER printed first, serial writes never block, duplicates keyed by packetId for 30 s (covers the unit's ~8 s retry span).

## 4. Timing calculation (SF7, BW125 kHz, CR4/5, 8-symbol preamble, explicit header, no CRC)

Tsym = 2^7/125000 = 1.024 ms; preamble = 12.25 x 1.024 = 12.5 ms; payload symbols = 8 + ceil(8*PL/28) x 5.

| Frame | bytes | airtime |
|---|---|---|
| DATA 1-2 B, hop 0 | 13-14 | 41.2 ms |
| DATA 2 B, 1 hop / ACK 1 hop | 16 / 15 | 46.3 ms |
| DATA 2 B, 2 hops | 18 | 51.5 ms |
| 8 data bytes, 3 hops (limit) | 27 | 61.7 ms |

Slot 60 ms > 51.5 ms + turnaround, valid for <= 2 data bytes (the unit's format). If you ever send 8-byte payloads, raise `NN_SLOT_MS` to about 70.
Booster forward delay max = (1*4+3)*60+10 = 430 ms. Worst round trip, 2 hops: 41 + 430 + 46 + 430 + 52 + (5-13) + 41 + 10 + 46 + ~100 = ~1.2 s < 1.5 s ACK timeout. Backup path (single hop) about 1.1 s. Whole retry sequence <= 4 x 1.5 s + ~1.75 s backoff = ~8 s; gateway dedupe window 30 s.

## 5. Compatibility

| | old unit | new unit | old gateway | new gateway | old booster | new booster |
|---|---|---|---|---|---|---|
| frame format | same | same | - | - | - | - |
| new booster forwarded frames | accepted (checksum scope unchanged) | yes | accepted | yes | n/a | yes |
| old-booster frames (hopN=1, no entries) | - | - | accepted | accepted (flagged legacy, never re-forwarded) | - | not forwarded again, counted as a peer forward |
| ACK with data[0] hint | ignores data | ignores | n/a | sends | - | uses |

Mixing is possible but not recommended: replace old boosters; old units work but get no retry/backoff. The gateway needs the new `wireless.*` (accept hook, hint).
Host checks done: all four sketches and `wireless.ino` compile with `-Wall` against stub Arduino/LoRa headers; `tests/test_wire.cpp` checks old-format frames, hop append, old-verify acceptance, corruption, bad lengths, legacy frames and the ACK hint. **I have not compiled for AVR with the real core or run it on radios**; RAM estimate for the booster is roughly 0.9-1.1 KB of 2 KB.

## 6. Test procedure (3 units, 2 boosters)

Setup: gateway on the Pi USB serial (9600). Units NODE_ID 0x11, 0x12, 0x13 (beds 1-3). Boosters BOOSTER_ID 0x02 and 0x03 with serial monitors (9600).
1. **Bench, direct**: all within range. Press `1` on unit A. Expect `B1-R01,NURSE,<rssi>` once and `ACK ok`. Boosters log `FWD` or nothing; exactly one forward per packet, the other silent or `BACKUP` only if it missed the ACK.
2. **One booster**: power off booster 0x03, place unit A out of gateway range but within booster 0x02. Expect event + `ACK ok`; booster log `FWD ... h=1`, then forwards the ACK.
3. **Redundancy**: both boosters on, unit in range of both. One `FWD`, the other silent. Power off the one that forwarded (or unplug mid-test), press again: the other forwards (primary or backup).
4. **Backup**: put booster 0x03 where it hears 0x02 but not the gateway ACK; confirm `BACKUP` appears about 0.4-0.6 s after the peer's `FWD` only when the ACK was not heard.
5. **Multi-hop**: place booster 0x02 near the unit and 0x03 near the gateway, 0x02 out of gateway range. Expect `FWD h=1` at 0x02, `FWD h=2` at 0x03, event at gateway, ACK returning `h=1` then `h=2`.
6. **Simultaneous presses**: press `1` on all three units within 1 s, 20 times. Count events at the Pi vs presses (must be 60/60 after retries) and the number of `NO ACK` messages (should be 0). Repeat with `3` (EMER).
7. **Loss/duplicate**: shield the gateway ACK (cover antenna briefly): the unit retries, the gateway prints the event once.
8. **Queue**: stop reading the Pi serial (or unplug the cable of a test gateway) while sending many NURSE; confirm EMER is still accepted and refused packets are retried, not lost.
9. **Loop check**: three boosters in a triangle: each packet produces at most one `FWD` per booster per hop level, never hopN > 3.

## 7. Limitations (no zero-collision claim)

- LoRa without CRC; the 8-bit XOR misses about 1 in 256 corrupted frames. Enabling `LoRa.enableCrc()` on all nodes is advisable but changes a radio setting, so I left it.
- Half duplex: a booster or unit transmitting cannot hear others (about 50 ms per frame). Collisions are reduced (random backoff, unique slots, overhearing, retries) but still possible, and hidden-node cases (two boosters that cannot hear each other) can duplicate forwards. Duplicates are harmless; losses are handled by retry.
- Slot uniqueness holds for 4 boosters in one RF neighbourhood (IDs 0x02-0x05); beyond that, slots repeat and only the 0-10 ms jitter separates them.
- Hop entries and the ACK hint are not checksum-protected; a wrong hint only slows ACK routing (other boosters take over).
- Boosters keep 8 entries for 1 s; a burst of more than 8 distinct packets within that time can evict entries (counted in `cntEvict`).
- A unit that exhausts 4 attempts gets `onAckFail` only; what the unit does then (LED, repeat) depends on your main sketch. RSSI printed by the gateway is of the last hop, not unit-to-gateway.
- Building mapping is static in the gateway table.
- Unverified on real hardware: timing constants should be re-tuned with the test above (watch `NO ACK` counts).

## 8. Two (or more) nurse call systems sharing the same boosters (see HOSPITAL_SETUP.md for 3 stations)

Each NCS = its own Raspberry Pi + gateway + calling units. Both use the **same radio settings**
(443 MHz, SF7, ...) because a booster has one radio and can only listen on one channel.
The systems are kept apart by the **network ID** (first 2 bytes of every frame):

| Where | What to set |
|---|---|
| `CALLING_UNIT.ino`, `GATEWAY.ino` of NCS 1 | `#define NET_ID 0xBEEF` |
| `CALLING_UNIT.ino`, `GATEWAY.ino` of NCS 2 | `#define NET_ID 0xBEF0` |
| `BOOSTER.ino` (every booster) | `NCS_NET_IDS[] = { 0xBEEF, 0xBEF0 }` (1 to 4 IDs) |

Room/bed numbers may repeat in both systems (bed 1 of NCS 1 and bed 1 of NCS 2 are both 0x11).
Booster IDs (0x02..0x0F) must be **unique across the whole site**, because the slot timing
is based on them.

How it avoids mixing and collisions:
- Gateway and units drop every frame whose netId is not their own (`pkt_verify`), so Pi 1 never
  shows a call of NCS 2.
- The booster forwards a frame only if its netId is in `NCS_NET_IDS`; the netId is never changed.
  Frames of other LoRa systems are ignored (`cntForeign`).
- Every booster record (timer, dedupe, suppression, ACK match) is keyed by (netId, packetId, type),
  so an ACK of gateway 1 never cancels a pending frame of NCS 2, even with the same room and sequence.
- On air, both systems share the channel. The existing random backoff, listen-before-talk, unique
  booster slots, and unit retries (up to 4 sends) handle simultaneous calls from both systems, as
  they do for many rooms in one system. Collisions are reduced, not impossible; a lost frame is retried.
- The booster table is 10 entries (was 8) to give room for traffic of two systems.
- Booster log lines show `ncs=1` / `ncs=2`.

The Raspberry Pis: each Pi reads its own gateway on USB serial, so the LoRa side does not depend on
IP addresses. On the same access point the two Pis get **different** IP addresses from DHCP. If your
software or remote access needs fixed addresses, reserve them in the access point (DHCP reservation)
or set a static IP on each Pi.

Extra test: run tests 1-6 above with one unit of each NCS pressed at the same time; each Pi must
show only its own events, and the counts must match the presses.
Host checks: `tests/test_multi_ncs.cpp` (build line at the top of the file) simulates a booster
hearing the same room/sequence from both systems plus a foreign netId.
