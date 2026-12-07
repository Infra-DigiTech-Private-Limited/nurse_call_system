// ======================= GATEWAY.ino =======================
// LoRa GATEWAY (NODE_ID 0x01) for the Raspberry Pi nurse call system.
// Files in this sketch folder: GATEWAY.ino, wireless.ino, wireless.h, packet.h, nursenet.h
//
// One line on USB serial (9600) per NEW event:
//     NURSE,18,65,87          (PI_OUTPUT_FORMAT 0, default: CODE,bed,-RSSI,battery% if sent)
//     B1-R18,NURSE,65,87      (PI_OUTPUT_FORMAT 1: adds building from BUILDINGS[])
//   CODE: NURSE | RESET | EMER | EXTRA1 | EXTRA2 | EXTRA3   (same command bytes as before)
//   rssi: -(RSSI in dBm) of the frame as heard by THIS gateway (unit or last booster).
//
// Reliability:
//   * A packet is ACKed only after it is safely in the event queue (or is a known duplicate).
//   * Queue full -> NO ACK is sent, so the unit/boosters retry. Nothing ACKed is ever dropped.
//   * 4 of 16 slots are reserved for EMER; EMER is also printed before queued NURSE/RESET.
//   * Serial output never blocks: lines are only written when the TX buffer has room.

#include <Arduino.h>

#define NODE_ID      0x01
#define GATEWAY_ID   0x01

// >>> SET NET_ID PER NURSE STATION (same value in all units and the gateway of one station) <<<
//     Station 1 = 0xBEEF, station 2 = 0xBEF0, station 3 = 0xBEF1.
//     The booster's NCS_NET_IDS list must contain it.
#define NET_ID 0xBEEF

#define CODE_NURSE   0x12
#define CODE_RESET   0x13
#define CODE_EMER    0x14
#define CODE_EXTRA1  0x15
#define CODE_EXTRA2  0x16
#define CODE_EXTRA3  0x17

// Pi output line:
//   0 = CODE,bed,rssi[,battery]        e.g. NURSE,18,65,87   (same as your current gateway / Pi software)
//   1 = Bx-Rnn,CODE,rssi[,battery]     e.g. B1-R18,NURSE,65,87 (with building from BUILDINGS[])
#ifndef PI_OUTPUT_FORMAT
#define PI_OUTPUT_FORMAT 0
#endif

#ifndef DOOR_INDICATOR
#define DOOR_INDICATOR A1          // LED: on for 5 s after any event - ATmega328P pin 24 (PC1) - door / event LED
#endif

#include "wireless.h"

static_assert(NODE_ID == NN_GATEWAY_ID, "gateway must be NODE_ID 0x01");

// ---------------------------------------------------------------------
// EDIT: which beds belong to which building (bed = NODE_ID - 0x10).
// ---------------------------------------------------------------------
struct BedRange { uint8_t first; uint8_t last; uint8_t building; };
static const BedRange BUILDINGS[] = {
  {  1, 20, 1 },
  { 21, 40, 2 },
  { 41, 60, 3 },
  { 61, 80, 4 },
};
#define BUILDINGS_COUNT (sizeof(BUILDINGS) / sizeof(BUILDINGS[0]))

static uint8_t buildingOf(uint8_t bed) {
  for (uint8_t i = 0; i < BUILDINGS_COUNT; i++)
    if (bed >= BUILDINGS[i].first && bed <= BUILDINGS[i].last) return BUILDINGS[i].building;
  return 0;   // not mapped -> printed as B?
}

static LoraP2p radio;

// ---- event queue (all in loop() context, no interrupt sharing) ----
struct Event {
  uint8_t code;
  uint8_t bed;
  uint8_t building;
  uint8_t rssiAbs;
  int16_t batt;     // -1 = not sent
};

#define QN              16
#define QN_EMER_RESERVE 4
static Event   q[QN];
static uint8_t qCount = 0;

static uint16_t cntQueued = 0, cntDup = 0, cntRefused = 0, cntUnknown = 0;

static const char* codeName(uint8_t c) {
  switch (c) {
    case CODE_NURSE:  return "NURSE";
    case CODE_RESET:  return "RESET";
    case CODE_EMER:   return "EMER";
    case CODE_EXTRA1: return "EXTRA1";
    case CODE_EXTRA2: return "EXTRA2";
    case CODE_EXTRA3: return "EXTRA3";
    default:          return nullptr;
  }
}

// ---- duplicate guard keyed by packetId ----
// A unit retries the SAME packetId for up to ~8 s and several boosters may forward the same
// packet, so duplicates are remembered for 30 s.
#define GW_DUP_N          16
#define GW_DUP_WINDOW_MS  30000UL
static uint32_t dupPid[GW_DUP_N];
static uint32_t dupMs[GW_DUP_N];
static uint8_t  dupNext = 0;

static bool isDuplicate(uint32_t pid) {
  const uint32_t now = millis();
  for (uint8_t i = 0; i < GW_DUP_N; i++)
    if (dupMs[i] != 0 && dupPid[i] == pid && (uint32_t)(now - dupMs[i]) < GW_DUP_WINDOW_MS) return true;
  return false;
}
static void rememberPid(uint32_t pid) {
  dupPid[dupNext] = pid;
  dupMs[dupNext]  = millis() | 1;   // never 0
  dupNext = (uint8_t)((dupNext + 1) % GW_DUP_N);
}

// Called by the radio layer BEFORE it ACKs. true = ACK it, false = stay silent (sender retries).
static bool acceptPacket(const Packet& pkt) {
  if (pkt.f.type != PKT_DATA || pkt.f.dataN < 1) return true;   // not an event: ACK, ignore
  if (!nn_isRoom(pkt.f.src)) return true;

  const uint8_t code = pkt.f.data[0];
  if (!codeName(code)) { cntUnknown++; return true; }
  if (isDuplicate(pkt.f.packetId)) { cntDup++; return true; }  // already queued/printed; re-ACK

  const bool emer = (code == CODE_EMER);
  if (qCount >= QN || (!emer && qCount >= QN - QN_EMER_RESERVE)) { cntRefused++; return false; }

  Event& e = q[qCount++];
  e.code = code;
  e.bed = (uint8_t)(pkt.f.src - NN_ROOM_ID_MIN + 1);
  e.building = buildingOf(e.bed);
  e.rssiAbs = nn_rssiN(radio.rxRssi());
  e.batt = (pkt.f.dataN > 1) ? (int16_t)pkt.f.data[1] : (int16_t)-1;
  rememberPid(pkt.f.packetId);
  cntQueued++;
  return true;
}

static uint32_t lastEventMs = 0;
static bool     ledOn = false;

static void flushQueue() {
  while (qCount > 0 && Serial.availableForWrite() >= 32) {
    uint8_t idx = 0;                                   // EMER first, otherwise oldest
    for (uint8_t i = 0; i < qCount; i++) if (q[i].code == CODE_EMER) { idx = i; break; }
    const Event e = q[idx];
    for (uint8_t i = idx; i + 1 < qCount; i++) q[i] = q[i + 1];
    qCount--;

#if PI_OUTPUT_FORMAT == 1
    Serial.print('B');
    if (e.building) Serial.print(e.building); else Serial.print('?');
    Serial.print(F("-R"));
    if (e.bed < 10) Serial.print('0');
    Serial.print(e.bed);
    Serial.print(',');
    Serial.print(codeName(e.code));
    Serial.print(',');
#else
    Serial.print(codeName(e.code));
    Serial.print(',');
    Serial.print(e.bed);
    Serial.print(',');
#endif
    Serial.print(e.rssiAbs);
    if (e.batt >= 0) { Serial.print(','); Serial.print(e.batt); }
    Serial.println();

    digitalWrite(DOOR_INDICATOR, HIGH);
    ledOn = true;
    lastEventMs = millis();
  }
}

void setup() {
  Serial.begin(9600);
  pinMode(DOOR_INDICATOR, OUTPUT);
  digitalWrite(DOOR_INDICATOR, LOW);

  radio.setAccept(acceptPacket);
  while (!radio.init()) delay(2000);   // keep trying if the radio is not ready
}

void loop() {
  radio.loop();
  flushQueue();

  if (ledOn && (uint32_t)(millis() - lastEventMs) > 5000UL) {
    digitalWrite(DOOR_INDICATOR, LOW);
    ledOn = false;
  }
}
