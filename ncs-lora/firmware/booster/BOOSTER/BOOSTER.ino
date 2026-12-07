// ======================= BOOSTER.ino =======================
// NURSE CALL LORA BOOSTER (repeater) - Arduino Uno/Nano + RA-02
// Files in this folder: BOOSTER.ino, packet.h, nursenet.h
//
// >>> SET BOOSTER_ID (0x02..0x0F, unique per booster) BEFORE UPLOADING <<<
//
// A booster forwards, unchanged (same src / dst / packetId / data):
//   UPLINK   room -> gateway          DOWNLINK  gateway -> room (ACKs and commands)
// It appends {BOOSTER_ID, rssiN} to the hop list, increments hopN and fixes the checksum.
// There is no building/bed filter: any booster that hears a valid frame may forward it.
//
// Who forwards (one booster at a time, others are backup):
//   1. New frame -> schedule forward after  D = (class*4 + idSlot)*60 ms + rand(0..10 ms)
//        class 0 = heard stronger than -100 dBm, class 1 = weaker; idSlot = (ID-2) % 4
//   2. If another booster's copy (higher hopN) is overheard first -> cancel (SUPPRESSED).
//   3. If the gateway's ACK is overheard -> cancel everything for that packet.
//   4. A SUPPRESSED booster arms a backup timer 400 ms + idSlot*60 ms; if no ACK was heard by
//      then, it forwards its own copy.
//   5. ACKs go back via the booster named in the ACK data[0] hint (fast), then on-path boosters,
//      then others (slower backup). Frames with my own ID in the hop list, or hopN >= 3, are never
//      forwarded again -> no loops.
// Never blocks: all waiting is done with timers, so the radio keeps being polled.
//
// MULTI-NCS: one booster can serve several nurse call systems (each with its own Raspberry Pi
// gateway) on the same radio channel. Each NCS has its own network ID (NET_ID in its units and
// gateway). The booster forwards frames of every netId listed in NCS_NET_IDS, keeps the netId
// unchanged, and keeps the systems apart: every timer / dedupe / ACK match is keyed by
// (netId, packetId, type), so room 0x11 of NCS 1 and room 0x11 of NCS 2 never mix.
// A gateway or unit simply rejects frames with another netId (pkt_verify).

#include <Arduino.h>
#include <SPI.h>
#include <LoRa.h>
#include "packet.h"
#include "nursenet.h"
#include "booster_types.h"

#define BOOSTER_ID      0x03

static_assert(BOOSTER_ID >= NN_BOOSTER_ID_MIN && BOOSTER_ID <= NN_BOOSTER_ID_MAX, "BOOSTER_ID must be 0x02..0x0F");

// Radio pins / frequency (unchanged; library defaults SF7 BW125k CR4/5 sync 0x12 no CRC)
#define LORA_SS     10    // ATmega328P pin 16 (PB2) - Ra-02 NSS (Ra-02 pin 15)
#define LORA_RST    9     // ATmega328P pin 15 (PB1) - Ra-02 RESET (Ra-02 pin 4)
#define LORA_DIO0   2     // ATmega328P pin 4 (PD2) - Ra-02 DIO0 (Ra-02 pin 5)
#ifndef FREQ_LORA
#define FREQ_LORA   443E6       // must be the same on every unit, booster and gateway
#endif

#define RX_LED      A0    // ATmega328P pin 23 (PC0) - RX LED
#define TX_LED      A1    // ATmega328P pin 24 (PC1) - TX LED
#define LED_MS      120UL

#ifndef BACKUP_FORWARD
#define BACKUP_FORWARD 1
#endif
#ifndef BOOSTER_LOG
#define BOOSTER_LOG 1
#endif

// ---------------------------------------------------------------------
// EDIT: network IDs of the nurse call systems this booster serves (1..4 entries).
// Must match NET_ID in the calling units and gateway of each NCS.
// ---------------------------------------------------------------------
static const uint16_t NCS_NET_IDS[] = {
  0xBEEF,   // nurse station 1 (original default)
  0xBEF0,   // nurse station 2
  0xBEF1,   // nurse station 3   (delete unused stations)
};
#define NCS_COUNT (sizeof(NCS_NET_IDS) / sizeof(NCS_NET_IDS[0]))
static_assert(NCS_COUNT >= 1 && NCS_COUNT <= 4, "NCS_NET_IDS must list 1..4 network IDs");

// returns 1..NCS_COUNT for a served netId, 0 if not served
static uint8_t ncsIndex(uint16_t netId) {
  for (uint8_t i = 0; i < NCS_COUNT; i++) if (NCS_NET_IDS[i] == netId) return (uint8_t)(i + 1);
  return 0;
}

#ifndef MAX_ENTRIES
#define MAX_ENTRIES 12          // shared by all stations (8 for one system + headroom)
#endif

// enum + struct Entry live in booster_types.h (Arduino IDE needs types in a header)

static Entry  tbl[MAX_ENTRIES];
static Packet pkt;      // receive buffer
static Packet txPkt;    // forward buffer

static uint32_t rxLedStart = 0, txLedStart = 0;
static bool rxLedOn = false, txLedOn = false;
static uint16_t cntFwd = 0, cntBackup = 0, cntSupp = 0, cntDup = 0, cntIgn = 0, cntBad = 0, cntEvict = 0, cntForeign = 0;

static void ledRx() { digitalWrite(RX_LED, HIGH); rxLedStart = millis(); rxLedOn = true; }
static void ledTx() { digitalWrite(TX_LED, HIGH); txLedStart = millis(); txLedOn = true; }
static void updateLeds() {
  if (rxLedOn && millis() - rxLedStart >= LED_MS) { digitalWrite(RX_LED, LOW); rxLedOn = false; }
  if (txLedOn && millis() - txLedStart >= LED_MS) { digitalWrite(TX_LED, LOW); txLedOn = false; }
}

static uint8_t  idSlot()  { return (uint8_t)((BOOSTER_ID - NN_BOOSTER_ID_MIN) % NN_ID_SLOTS); }
static uint32_t jitter()  { return (uint32_t)random(0, NN_JITTER_MS + 1); }

static uint32_t primaryDelay(int rssiDbm) {
  const uint8_t cls = (rssiDbm >= NN_GOOD_RSSI_DBM) ? 0 : 1;
  return (uint32_t)(cls * NN_ID_SLOTS + idSlot()) * NN_SLOT_MS + jitter();
}
static uint32_t backupDelay() { return NN_BACKUP_BASE_MS + (uint32_t)idSlot() * NN_SLOT_MS + jitter(); }

static bool isDue(const Entry& e, uint32_t now) { return (int32_t)(now - e.dueMs) >= 0; }

static bool alive(const Entry& e, uint32_t now) {
  if (e.state == E_FREE) return false;
  if (e.state == E_PENDING || e.state == E_SUPPRESSED) return true;   // timer still owed
  return (uint32_t)(now - e.lastMs) < NN_DEDUPE_MS;
}

static Entry* findEntry(uint16_t net, uint32_t pid, uint8_t type, uint32_t now) {
  for (uint8_t i = 0; i < MAX_ENTRIES; i++)
    if (alive(tbl[i], now) && tbl[i].net == net && tbl[i].pid == pid && tbl[i].type == type) return &tbl[i];
  return nullptr;
}
// the original (non-ACK) frame that an ACK with this packetId belongs to
static Entry* findPaired(uint16_t net, uint32_t pid, uint32_t now) {
  for (uint8_t i = 0; i < MAX_ENTRIES; i++)
    if (alive(tbl[i], now) && tbl[i].net == net && tbl[i].pid == pid && tbl[i].type != PKT_ACK) return &tbl[i];
  return nullptr;
}

static Entry* allocEntry(uint32_t now) {
  for (uint8_t i = 0; i < MAX_ENTRIES; i++) if (!alive(tbl[i], now)) return &tbl[i];
  Entry* victim = nullptr;                       // prefer evicting finished entries
  for (uint8_t i = 0; i < MAX_ENTRIES; i++)
    if ((tbl[i].state == E_DONE || tbl[i].state == E_FORWARDED) &&
        (!victim || (uint32_t)(now - tbl[i].lastMs) > (uint32_t)(now - victim->lastMs))) victim = &tbl[i];
  if (!victim) {
    victim = &tbl[0];
    for (uint8_t i = 1; i < MAX_ENTRIES; i++)
      if ((uint32_t)(now - tbl[i].lastMs) > (uint32_t)(now - victim->lastMs)) victim = &tbl[i];
  }
  cntEvict++;
  return victim;
}

static void newEntry(Entry* e, uint32_t now, uint8_t level, uint16_t n, uint8_t rssiN, uint32_t delayMs) {
  e->pid = pkt.f.packetId;
  e->net = pkt.f.netId;
  e->type = pkt.f.type;
  e->state = E_PENDING;
  e->level = level;
  e->len = (uint8_t)n;
  e->rssiN = rssiN;
  e->lbt = 0;
  e->lastMs = now;
  e->dueMs = now + delayMs;
  memcpy(e->buf, pkt.raw, n);
}

static void logLine(const __FlashStringHelper* tag, uint16_t net, uint32_t pid, uint8_t hop, uint8_t src, uint8_t dst) {
#if BOOSTER_LOG
  if (Serial.availableForWrite() < 56) return;     // never let logging stall the radio
  Serial.print('B'); Serial.print(BOOSTER_ID); Serial.print(' ');
  Serial.print(tag);
  Serial.print(F(" ncs=")); Serial.print(ncsIndex(net));
  Serial.print(F(" s=")); Serial.print(src, HEX);
  Serial.print(F(" d=")); Serial.print(dst, HEX);
  Serial.print(F(" id=")); Serial.print(pid, HEX);
  Serial.print(F(" h=")); Serial.println(hop);
#endif
}

// ---------------------------------------------------------------------
// Transmit the stored frame with my hop entry appended. Non-blocking listen-before-talk:
// if the channel looks busy, push the due time out a little (max NN_LBT_MAX_DEFER times).
// LBT is only a courtesy; the slot/suppress/ACK/retry scheme is what limits collisions.
// ---------------------------------------------------------------------
static void doForward(Entry& e, bool backup) {
  const uint32_t now = millis();
  if (e.lbt < NN_LBT_MAX_DEFER && LoRa.rssi() >= NN_BUSY_RSSI_DBM) {
    e.lbt++;
    e.dueMs = now + (uint32_t)random(15, 45);
    return;
  }
  txPkt.clear();
  memcpy(txPkt.raw, e.buf, e.len);
  const uint16_t len = nn_append_hop(txPkt, BOOSTER_ID, e.rssiN);

  LoRa.idle();
  LoRa.beginPacket();
  LoRa.write(txPkt.raw, len);
  LoRa.endPacket();                // blocks ~50 ms (half duplex: nothing is heard meanwhile)
  LoRa.receive();

  e.state = E_FORWARDED;
  e.lastMs = millis();
  cntFwd++;
  if (backup) cntBackup++;
  ledTx();
  logLine(backup ? F("BACKUP") : F("FWD"), e.net, e.pid, (uint8_t)(e.level + 1), txPkt.f.src, txPkt.f.dst);
}

static void serviceTimers() {
  const uint32_t now = millis();
  for (uint8_t i = 0; i < MAX_ENTRIES; i++) {
    Entry& e = tbl[i];
    if (e.state == E_PENDING && isDue(e, now)) doForward(e, false);
    else if (e.state == E_SUPPRESSED && isDue(e, now)) doForward(e, true);
    else if ((e.state == E_FORWARDED || e.state == E_DONE) && (uint32_t)(now - e.lastMs) >= NN_DEDUPE_MS)
      e.state = E_FREE;
  }
}

// ---- non-ACK frames (uplink DATA/COMMAND, downlink commands) ----
static void handleData(uint32_t now, int rssi, uint8_t hopN, bool legacy, uint16_t n) {
  Entry* e = findEntry(pkt.f.netId, pkt.f.packetId, pkt.f.type, now);
  if (e) {
    if (hopN > e->level && e->state == E_PENDING) {      // a peer forwarded it first
#if BACKUP_FORWARD
      e->state = E_SUPPRESSED;
      e->dueMs = now + backupDelay();
      e->lbt = 0;
#else
      e->state = E_DONE;
#endif
      e->lastMs = now;
      cntSupp++;
    } else {
      cntDup++;
    }
    return;
  }
  if (legacy || hopN >= NN_MAX_HOPS) { cntIgn++; return; }
  e = allocEntry(now);
  newEntry(e, now, hopN, n, nn_rssiN(rssi), primaryDelay(rssi));
}

// ---- ACK frames ----
static void handleAck(uint32_t now, int rssi, uint8_t hopN, bool legacy, uint16_t n) {
  const uint32_t pid = pkt.f.packetId;
  const uint16_t net = pkt.f.netId;
  Entry* pe = findPaired(net, pid, now);
  const bool onPath = (pe && pe->state == E_FORWARDED);
  const uint8_t hint = (pkt.f.dataN >= 1) ? pkt.f.data[0] : 0;

  if (pe && (pe->state == E_PENDING || pe->state == E_SUPPRESSED)) {   // delivered: stop forwarding it
    pe->state = E_DONE;
    pe->lastMs = now;
  }

  Entry* ae = findEntry(net, pid, PKT_ACK, now);
  if (ae) {
    if (hopN > ae->level && ae->state == E_PENDING) { ae->state = E_DONE; ae->lastMs = now; cntSupp++; }
    else cntDup++;
    return;
  }
  if (legacy || hopN >= NN_MAX_HOPS) { cntIgn++; return; }

  const bool isHint = (hint == BOOSTER_ID);
  // forward only ACKs for traffic I know about, named to me, or (on-path) coming back from a peer
  if (!isHint && !(pe && (onPath || hopN == 0))) { cntIgn++; return; }

  uint32_t d;
  if (isHint)      d = jitter();                                                    // fastest
  else if (onPath) d = (uint32_t)(1 + idSlot()) * NN_SLOT_MS + jitter();            // on-path peer
  else             d = (uint32_t)(NN_ID_SLOTS + 1 + idSlot()) * NN_SLOT_MS + jitter(); // backup
  ae = allocEntry(now);
  newEntry(ae, now, hopN, n, nn_rssiN(rssi), d);
}

static void receiveFrame(int sz) {
  const int rssi = LoRa.packetRssi();
  const uint32_t now = millis();

  if (sz > NN_MAX_FRAME) {                       // not a nurse-call frame
    while (LoRa.available()) LoRa.read();
    cntBad++;
    return;
  }
  pkt.clear();
  uint16_t n = 0;
  while (LoRa.available() && n < (uint16_t)sz) pkt.raw[n++] = (uint8_t)LoRa.read();

  uint8_t hopN = 0;
  bool legacy = false;
  if (!nn_parse_frame(pkt, n, hopN, legacy, true)) { cntBad++; return; }   // checksum only
  if (!ncsIndex(pkt.f.netId)) { cntForeign++; return; }                     // not one of my NCS

  const uint8_t src = pkt.f.src, dst = pkt.f.dst;
  const bool up   = (dst == NN_GATEWAY_ID && nn_isRoom(src));
  const bool down = (src == NN_GATEWAY_ID && nn_isRoom(dst));
  if (!up && !down) { cntIgn++; return; }
  if (!legacy && nn_hasHop(pkt, BOOSTER_ID, hopN)) { cntIgn++; return; }   // loop guard

  ledRx();
  if (pkt.f.type == PKT_ACK) handleAck(now, rssi, hopN, legacy, n);
  else                       handleData(now, rssi, hopN, legacy, n);
}

void setup() {
  pinMode(RX_LED, OUTPUT);
  pinMode(TX_LED, OUTPUT);
  digitalWrite(RX_LED, LOW);
  digitalWrite(TX_LED, LOW);

  Serial.begin(9600);
  Serial.println();
  Serial.print(F("NURSE CALL BOOSTER 0x")); Serial.println(BOOSTER_ID, HEX);
  for (uint8_t i = 0; i < NCS_COUNT; i++) {
    Serial.print(F("  serves NCS ")); Serial.print(i + 1);
    Serial.print(F(" netId 0x")); Serial.println(NCS_NET_IDS[i], HEX);
  }

  LoRa.setPins(LORA_SS, LORA_RST, LORA_DIO0);
  if (!LoRa.begin(FREQ_LORA)) {
    Serial.println(F("LORA INIT FAILED"));
    while (1) {
      digitalWrite(RX_LED, HIGH); digitalWrite(TX_LED, HIGH); delay(250);
      digitalWrite(RX_LED, LOW);  digitalWrite(TX_LED, LOW);  delay(250);
    }
  }
  uint32_t seed = micros() ^ ((uint32_t)BOOSTER_ID << 16);
  for (uint8_t i = 0; i < 8; i++) seed = (seed << 3) ^ (seed >> 29) ^ (uint32_t)analogRead(A3);
  randomSeed(seed);
  LoRa.receive();
  Serial.println(F("BOOSTER READY"));

  digitalWrite(RX_LED, HIGH); digitalWrite(TX_LED, HIGH); delay(300);   // power-on LED test
  digitalWrite(RX_LED, LOW);  digitalWrite(TX_LED, LOW);
}

void loop() {
  updateLeds();
  const int sz = LoRa.parsePacket();
  if (sz > 0) receiveFrame(sz);
  serviceTimers();
}
