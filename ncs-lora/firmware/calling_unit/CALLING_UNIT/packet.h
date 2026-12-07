// ======================= packet.h =======================
#pragma once
#include <Arduino.h>

// ===============================
// Protocol constants
// ===============================
#ifndef NET_ID
  #define NET_ID 0xBEEF  // <- change to your predefined network ID
#endif

// Packet type
enum : uint8_t {
  PKT_COMMAND = 1,
  PKT_DATA    = 2,
  PKT_ACK     = 3
};

// Limits (tune for LoRa payload, RAM, etc.)
#ifndef PKT_MAX_DATA
  #define PKT_MAX_DATA  64
#endif

#ifndef PKT_MAX_HOPS
  #define PKT_MAX_HOPS  16
#endif

// Each hop = (nodeId, normalizedRSSI)
struct Hop {
  uint8_t nodeId;
  uint8_t rssiN;
} __attribute__((packed));

// ===============================
// Packet layout using union overlay
// ===============================
struct Packet {
  union {
    struct __attribute__((packed)) {
      uint16_t netId;      // 1) predefined network ID (LE on AVR)
      uint8_t  src;        // 2) src
      uint8_t  dst;        // 3) dst
      uint8_t  checksum;   // 4) overall checksum (set after building packet)

      uint8_t  type;       // 5) command/data/ack
      uint32_t packetId;   // 6) MSB is original source
      uint8_t  dataN;      // 7) number of data bytes
      uint8_t  data[PKT_MAX_DATA]; // 8) data bytes

      uint8_t  hopN;       // 9) number of hops
      Hop      hops[PKT_MAX_HOPS]; // 10) hop list (ignored for now)
    } f;

    uint8_t raw[ sizeof(uint16_t) + 1 + 1 + 1 + 1 + 4 + 1 + PKT_MAX_DATA + 1 + (PKT_MAX_HOPS * sizeof(Hop)) ];
  };

  // Bytes actually used (serialize length)
  inline uint16_t usedLen() const {
    // netId(2)+src(1)+dst(1)+checksum(1)+type(1)+packetId(4)+dataN(1)=11
    const uint16_t base = 11;
    const uint16_t dataLen = f.dataN;
    const uint16_t hopPart = 1 + (uint16_t)f.hopN * (uint16_t)sizeof(Hop);
    return (uint16_t)(base + dataLen + hopPart);
  }

  inline void clear() {
    memset(raw, 0, sizeof(raw));
    f.netId = (uint16_t)NET_ID;
  }
} __attribute__((packed));

// XOR checksum over all used bytes, excluding checksum byte itself
static inline uint8_t pkt_checksum_xor(const Packet &pkt) {
  const uint16_t len = pkt.usedLen();
  uint8_t x = 0;
  // Offsets: netId[0..1], src[2], dst[3], checksum[4], ...
  for (uint16_t i = 0; i < len; i++) {
    if (i == 4) continue; // skip checksum field
    x ^= pkt.raw[i];
  }
  return x;
}

static inline void pkt_finalize(Packet &pkt) {
  pkt.f.checksum = 0;
  pkt.f.checksum = pkt_checksum_xor(pkt);
}

static inline bool pkt_verify(const Packet &pkt) {
  if (pkt.f.netId != (uint16_t)NET_ID) return false;
  Packet tmp = pkt;
  tmp.f.checksum = 0;
  return (pkt.f.checksum == pkt_checksum_xor(tmp));
}

// PacketId helpers
static inline uint32_t make_packet_id(uint8_t originalSrc, uint32_t seq24) {
  return ((uint32_t)originalSrc << 24) | (seq24 & 0x00FFFFFFUL);
}

static inline uint8_t packet_id_origin(uint32_t pid) {
  return (uint8_t)(pid >> 24);
}