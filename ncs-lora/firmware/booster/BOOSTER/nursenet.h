// ======================= nursenet.h =======================
// Shared network rules for calling units, boosters and gateway.
// Does NOT change the packet format of packet.h. It only adds helpers that
// read/write the hop byte and hop list at their REAL wire positions:
//
//   wire = netId(2) src dst checksum type packetId(4) dataN | data[dataN] | hopN | {nodeId,rssiN} x hopN
//   hopN is at raw[11+dataN]  (NOT at f.hopN, which sits at fixed offset 75 in the union)
//   The checksum (packet.h) covers bytes 0..11+dataN (incl. hopN byte), skipping byte 4.
//   The hop entries are appended AFTER the checksummed part, so old firmware still verifies frames.
#pragma once
#include <Arduino.h>
#include "packet.h"

// ---- Node ID plan ----
#define NN_GATEWAY_ID      0x01
#define NN_BOOSTER_ID_MIN  0x02
#define NN_BOOSTER_ID_MAX  0x0F
#define NN_ROOM_ID_MIN     0x11     // room/bed number = NODE_ID - 0x10
#define NN_ROOM_ID_MAX     0xFE
#define NN_BROADCAST_ID    0xFF

// ---- Network limits (buffer limits, not wire format) ----
#ifndef NN_MAX_DATA
  #define NN_MAX_DATA 8             // calling units send 1..2 data bytes, ACK carries 1
#endif
#ifndef NN_MAX_HOPS
  #define NN_MAX_HOPS 3             // a frame is never forwarded more than 3 times
#endif
#define NN_MAX_FRAME (12 + NN_MAX_DATA + 2 * NN_MAX_HOPS)

static_assert(NN_MAX_DATA <= PKT_MAX_DATA, "NN_MAX_DATA exceeds PKT_MAX_DATA");
static_assert(NN_MAX_HOPS <= PKT_MAX_HOPS, "NN_MAX_HOPS exceeds PKT_MAX_HOPS");
static_assert(NN_MAX_DATA < 60, "hop bytes would alias f.hopN");

// ---- Timing (see README for the calculation) ----
#define NN_SLOT_MS          60UL    // > worst airtime 51.5 ms (2 data bytes, 2 hops) + turnaround; 8 data bytes would need ~70
#define NN_JITTER_MS        10UL
#define NN_ID_SLOTS         4       // booster ID -> slot (ID-2) % 4
#define NN_GOOD_RSSI_DBM    (-100)  // heard stronger than this -> earlier class
#define NN_BACKUP_BASE_MS   400UL
#define NN_DEDUPE_MS        1000UL  // must stay < unit ACK timeout (checked in wireless.h)
#define NN_BUSY_RSSI_DBM    (-90)
#define NN_LBT_MAX_DEFER    4

static inline bool nn_isRoom(uint8_t id) { return id >= NN_ROOM_ID_MIN && id <= NN_ROOM_ID_MAX; }

// normalised RSSI = magnitude of dBm (65 means -65 dBm), 0..255; smaller = stronger
static inline uint8_t nn_rssiN(int rssiDbm) {
  int m = -rssiDbm;
  if (m < 0) m = 0;
  if (m > 255) m = 255;
  return (uint8_t)m;
}

// Validate a received frame of n bytes sitting in p.raw. On success hopN is the wire hop count.
// legacy = frame from the OLD booster (hopN byte = 1, no hop entries, length 12+dataN).
// anyNet = false (units, gateway): netId must equal this build's NET_ID.
// anyNet = true  (booster serving several NCS): netId is NOT checked here, only the checksum;
//                the caller decides which netIds it serves.
static inline bool nn_parse_frame(const Packet& p, uint16_t n, uint8_t& hopN, bool& legacy,
                                  bool anyNet = false) {
  legacy = false;
  if (n < 12) return false;
  const uint8_t d = p.f.dataN;
  if (d > NN_MAX_DATA) return false;                    // also protects pkt_verify from OOB reads
  if (n < (uint16_t)(12 + d)) return false;
  const uint8_t h = p.raw[11 + d];
  if (h > NN_MAX_HOPS) return false;
  if (n != (uint16_t)(12 + d + 2 * h)) {
    if (h == 1 && n == (uint16_t)(12 + d)) legacy = true;
    else return false;
  }
  if (anyNet) {                                         // XOR checksum only
    Packet tmp = p;
    tmp.f.checksum = 0;
    if (p.f.checksum != pkt_checksum_xor(tmp)) return false;
  } else if (!pkt_verify(p)) return false;              // netId + XOR checksum
  hopN = h;
  return true;
}

static inline bool nn_hasHop(const Packet& p, uint8_t id, uint8_t hopN) {
  const uint8_t base = 12 + p.f.dataN;
  for (uint8_t i = 0; i < hopN; i++) if (p.raw[base + 2 * i] == id) return true;
  return false;
}

static inline uint8_t nn_lastHop(const Packet& p, uint8_t hopN) {
  return hopN ? p.raw[12 + p.f.dataN + 2 * (hopN - 1)] : 0;
}

// Append {id, rssiN}, bump hopN, recompute checksum. Returns new wire length.
static inline uint16_t nn_append_hop(Packet& p, uint8_t id, uint8_t rssiN) {
  const uint8_t d = p.f.dataN;
  const uint8_t h = p.raw[11 + d];
  p.raw[12 + d + 2 * h] = id;
  p.raw[13 + d + 2 * h] = rssiN;
  p.raw[11 + d] = (uint8_t)(h + 1);
  pkt_finalize(p);
  return (uint16_t)(12 + d + 2 * (h + 1));
}
