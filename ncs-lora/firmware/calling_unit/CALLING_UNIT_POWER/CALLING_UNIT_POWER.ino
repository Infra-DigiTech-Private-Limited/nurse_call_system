// ======================= CALLING_UNIT_POWER.ino =======================
// VERSION 4 (2026-12-11)
//   - Red (sticker) LED turns ON when the gateway ACKs a call and STAYS ON until a reset is ACKed
//   - Gateway off -> no ACK -> LED does not change
// (from VERSION 3, 2026-12-10)
//   - Reset: single press always sends
//   - Code blue: sent only after a nurse call was ACKed (cleared when a reset is ACKed)
//   - Emergency, pantry, extra1: always send
//   - Pin 5 (PD3) held HIGH: battery-circuit power switch stays ON (no sleep)
// Your original calling unit (buttons, LEDs, battery, state machine unchanged).
// Only the radio layer was replaced: wireless.h / wireless.ino / packet.h / nursenet.h
// (same API; adds random backoff, listen-before-talk and automatic retries until the gateway ACKs,
//  and works through the new boosters). Per-unit settings: see "SET PER UNIT / PER STATION" below.
// third party imports
#include <Arduino.h>



// defenitions
#ifndef MAIN_DEBUG
#define MAIN_DEBUG 0
#endif

// #define BATTERY 0

#define DEBUG_ENABLED MAIN_DEBUG
#define DEBUG_TAG "main"

#define NODE_ID 0x11   // non-gateway node

// ===================== SET PER UNIT / PER STATION =====================
// NODE_ID above: bed + 0x10  (bed 1 = 0x11, bed 18 = 0x22). The Pi shows bed = NODE_ID - 0x10.
// NET_ID: nurse station this room belongs to. Must match that station's GATEWAY.ino.
//         Station 1 = 0xBEEF   Station 2 = 0xBEF0   Station 3 = 0xBEF1
#define NET_ID     0xBEEF
// FREQ_LORA: must be the SAME on every unit, booster and gateway of the shared network.
#define FREQ_LORA  443E6
// ======================================================================



// custom imports
#include "debug.h"

#include "nurse.h"
#include "wireless.h"
#include "scheduler.h"



static Nurse nurse;
static LoraP2p radio;

// ---- ACK-confirmed calls ----
// A button press only SENDS the event. The sticker (red) LED changes ONLY when the gateway
// ACKs that exact packet. Gateway off / out of range -> after all retries (~8 s) onAckFail
// fires and nothing changes, so the patient can press again.
static bool     pendingAck   = false;
static uint32_t pendingPid   = 0;
static uint8_t  pendingCode  = 0;   // which button's event is waiting for the ACK

// true after a NURSE call was ACKed by the gateway, false again after a RESET is ACKed.
// Code blue is sent only while this is true. (Unit is always powered, so RAM keeps it.)
static bool nurseCalled = false;


// Works for BOTH gateway (NODE_ID==0x01) and normal nodes.
// Assumes:
// - Nodes send PKT_DATA to gateway with payload[0] = 0x12/0x13/0x14
// - ACKs are handled inside LoraP2p (handlePacket won't see PKT_ACK)
// - If later you want gateway to send commands/data back to nodes, extend below.

#define GATEWAY_ID     0x01
#define CODE_NURSE     0x12
#define CODE_RESET     0x13
#define CODE_EMER      0x14
#define CODE_EXTRA1    0x15
#define CODE_EXTRA2    0x16
#define CODE_EXTRA3    0x17

long readVCC() {
  // Connect internal 1.1V ref to AREF, measure internal VCC channel
  ADMUX = _BV(REFS0) | _BV(MUX3) | _BV(MUX2) | _BV(MUX1);
  delay(2);              // let reference settle
  ADCSRA |= _BV(ADSC);  // start conversion
  while (bit_is_set(ADCSRA, ADSC)); // wait
  long result = ADCL;
  result |= ADCH << 8;
  // 1.1V * 1023 * 1000 / result = VCC in millivolts
  return 1125300L / result;
}

static void handleAckFail(uint32_t packetId, uint8_t to) {
  if (to != GATEWAY_ID) return;
  if (pendingAck && packetId == pendingPid) {
    pendingAck = false;              // no ACK after all retries: LED and state NOT changed
    DEBUG_PRINTLN("NO ACK from gateway: LED unchanged");
  }
}

//TODO: Retrofit code, fix later
#define MAX_ROWS 5

int beds[MAX_ROWS] = {0};

static void handlePacket(const Packet& pkt) {
  // Safety: only accept correct netId packets (already verified in wireless.cpp)
  // pkt_verify() already done before callback, so no need here.

  // Ignore anything that's not DATA/COMMAND (ACK is not forwarded here anyway)
  if (pkt.f.type != PKT_DATA && pkt.f.type != PKT_COMMAND) {
    return;
  }

  // -----------------------------
  // GATEWAY behavior
  // -----------------------------
#if (NODE_ID == GATEWAY_ID)
  // Gateway expects event DATA packets from nodes (dst==0x01)
  if (pkt.f.type == PKT_DATA) {
    if (pkt.f.dataN < 1) {
      // DEBUGF("GW RX: short DATA from 0x%02X (dataN=0)\n", pkt.f.src);
      return;
    }

    const uint8_t code = pkt.f.data[0];
    // DEBUGF("GW RX: from 0x%02X code=0x%02X pid=0x%08lX rssi=%d\n",
          //  pkt.f.src, code, (unsigned long)pkt.f.packetId, LoRa.packetRssi());

    switch (code) {
      case CODE_NURSE:
        for(int i=MAX_ROWS-1;i>=0;i--){
          if(i<(MAX_ROWS-1)){
            beds[i+1] = beds[i];
          }
        }
        beds[0] = pkt.f.src-0x10;
        
        for (int i = 0; i < MAX_ROWS; i++) {
    int high = beds[i] / 100;  // first two digits
    int low  = beds[i] % 100;  // last two digits

    Serial.print("a");

    Serial.print(i * 2 < 10 ? "0" : "");
    Serial.print(i * 2);
    Serial.print(high < 10 ? "0" : "");
    Serial.print(high);

            Serial.print((i * 2 + 1) < 10 ? "0" : "");
            Serial.print(i * 2 + 1);
            Serial.print(low < 10 ? "0" : "");
            Serial.print(low);

            Serial.print("0");
            Serial.println("b");
        }
        // DEBUGF("GW EVENT: NURSE from 0x%02X\n", pkt.f.src);
        // Serial.print("NURSE,");
        // Serial.print(pkt.f.src-0x10);
        // Serial.print(","); 
        digitalWrite(DOOR_INDICATOR,HIGH);
        if(pkt.f.dataN>1){
          // Serial.print(-(LoRa.rssi()));
          // Serial.print(","); 
          // Serial.println(pkt.f.data[1]);
        }
        else{
          // Serial.println(-(LoRa.rssi()));
        }
        // TODO: start/queue nurse call UI for pkt.f.src
        break;

      case CODE_RESET:
        // DEBUGF("GW EVENT: RESET from 0x%02X\n", pkt.f.src);
        Serial.print("RESET,");
        Serial.println(pkt.f.src-0x10);
        digitalWrite(DOOR_INDICATOR,HIGH);
        // TODO: clear/stop UI for pkt.f.src
        break;

      case CODE_EMER:
        // DEBUGF("GW EVENT: EMERGENCY from 0x%02X\n", pkt.f.src);
        Serial.print("EMER,");
        Serial.println(pkt.f.src-0x10);
        digitalWrite(DOOR_INDICATOR,HIGH);
        // TODO: escalate alarm for pkt.f.src
        break;

      case CODE_EXTRA1:
        // DEBUGF("GW EVENT: RESET from 0x%02X\n", pkt.f.src);
        Serial.print("EXTRA1,");
        Serial.println(pkt.f.src-0x10);
        digitalWrite(DOOR_INDICATOR,HIGH);
        // TODO: clear/stop UI for pkt.f.src
        break;
      
      case CODE_EXTRA2:
        // DEBUGF("GW EVENT: RESET from 0x%02X\n", pkt.f.src);
        Serial.print("EXTRA2,");
        Serial.println(pkt.f.src-0x10);
        digitalWrite(DOOR_INDICATOR,HIGH);
        // TODO: clear/stop UI for pkt.f.src
        break;

      case CODE_EXTRA3:
        // DEBUGF("GW EVENT: RESET from 0x%02X\n", pkt.f.src);
        Serial.print("EXTRA3,");
        Serial.println(pkt.f.src-0x10);
        digitalWrite(DOOR_INDICATOR,HIGH);
        // TODO: clear/stop UI for pkt.f.src
        break;

      default:
        // DEBUGF("GW EVENT: unknown code=0x%02X from 0x%02X\n", code, pkt.f.src);
        // TODO: optionally log raw payload
        break;
    }
    return;
  }

  // If you later add gateway->node commands:
  if (pkt.f.type == PKT_COMMAND) {
    // DEBUGF("GW RX: COMMAND from 0x%02X (dataN=%u)\n", pkt.f.src, pkt.f.dataN);
    // TODO: implement gateway command processing
    return;
  }

  return;

#else
  // -----------------------------
  // NORMAL NODE behavior
  // -----------------------------
  // For now, nodes usually won't receive DATA unless gateway sends something.
  // Keep a generic parser so future gateway commands work without rewrite.

  if (pkt.f.type == PKT_COMMAND) {
    if (pkt.f.dataN < 1) {
      // DEBUGF("NODE RX: short COMMAND from 0x%02X\n", pkt.f.src);
      return;
    }

    const uint8_t cmd = pkt.f.data[0];
    // DEBUGF("NODE RX: COMMAND from 0x%02X cmd=0x%02X pid=0x%08lX\n",
          //  pkt.f.src, cmd, (unsigned long)pkt.f.packetId);

    // TODO: implement node command handling (e.g., display/buzzer control)
    return;
  }

  if (pkt.f.type == PKT_DATA) {
    if (pkt.f.dataN < 1) {
      // DEBUGF("NODE RX: short DATA from 0x%02X\n", pkt.f.src);
      return;
    }

    const uint8_t kind = pkt.f.data[0];
    // DEBUGF("NODE RX: DATA from 0x%02X kind=0x%02X dataN=%u pid=0x%08lX\n",
    //        pkt.f.src, kind, pkt.f.dataN, (unsigned long)pkt.f.packetId);

    // TODO: implement node data handling (if gateway sends data back)
    return;
  }
#endif
}

// ---- ACK LED: the sticker (red) LED shows an ACKed, still-open call ----
// Call ACKed (nurse, emergency, code blue, pantry, extra1) -> LED ON and it stays ON.
// Reset ACKed -> LED OFF. No ACK (gateway off) -> LED unchanged.

// Called only after the gateway ACK.
static void applyConfirmed(uint8_t code) {
  if (code == CODE_RESET) {
    nurseCalled = false;                         // code blue blocked again
    digitalWrite(STICKER_LED, LOW);              // call cleared -> LED off
  } else {
    if (code == CODE_NURSE) nurseCalled = true;  // code blue allowed now
    digitalWrite(STICKER_LED, HIGH);             // call accepted -> LED on until reset
  }
}

static void handleAck(uint32_t packetId, uint8_t from) {
  DEBUG_PRINTLN("ACK received");
  if (from != GATEWAY_ID) return;
  if (pendingAck && packetId == pendingPid) {
    pendingAck = false;
    DEBUG_PRINTLN("ACK matched: applying LED state");
    applyConfirmed(pendingCode);
  } else {
    DEBUG_PRINTLN("ACK did not match pending event");
  }
}

// Sends the event; the LED is NOT touched here. It changes only when the ACK arrives.
static void sendEventToGateway(uint8_t code) {
  if ((uint8_t)NODE_ID == (uint8_t)GATEWAY_ID) return;

  if (pendingAck) {                  // one call in flight at a time
    DEBUG_PRINTLN("already waiting for ACK, ignoring press");
    return;
  }

  #ifndef BATTERY
  uint8_t payload[1] = { code };
  #else
  long batt = readVCC();
  float percent = (batt >= 4500) ? 100 : ((batt / 1000.0) - 3.2) / (4.5 - 3.2) * 100;
  if (percent < 0) percent = 0;
  uint8_t payload[2] = { code, (uint8_t)percent };
  #endif

  bool ok = radio.transmitDirect(GATEWAY_ID, PKT_DATA, payload, sizeof(payload));
  if (!ok) DEBUG_PRINTLN("first send failed, radio will retry");

  // The radio arms the ACK wait and retries even if the first send failed,
  // so always remember this packet - otherwise a later ACK would be missed.
  pendingPid   = radio.lastTxPacketId();
  pendingCode  = code;
  pendingAck   = true;
}

// Nurse, reset, emergency, extra1 and pantry always send.
// Code blue is sent only after a nurse call was ACKed (and not reset yet).
// The red LED turns on when the gateway ACKs a call and stays on until a reset is ACKed.
void onNursePressed() {
  DEBUG_PRINTLN("nurse button is pressed");
  sendEventToGateway(CODE_NURSE);
}

void onResetPressed() {
  DEBUG_PRINTLN("reset button is pressed");
  sendEventToGateway(CODE_RESET);
}

void onEmergencyPressed() {
  DEBUG_PRINTLN("emergency button is pressed");
  sendEventToGateway(CODE_EMER);
}

void onExtra1Pressed() {
  DEBUG_PRINTLN("extra1 button is pressed");
  sendEventToGateway(CODE_EXTRA1);
}

void onExtra2Pressed() {                         // CODE BLUE
  if (!nurseCalled) {
    DEBUG_PRINTLN("code blue ignored: press nurse call first");
    return;
  }
  DEBUG_PRINTLN("code blue button is pressed");
  sendEventToGateway(CODE_EXTRA2);
}

void onExtra3Pressed() {                         // PANTRY
  DEBUG_PRINTLN("pantry button is pressed");
  sendEventToGateway(CODE_EXTRA3);
}

#define FW_VERSION "4"
#define POWER_HOLD 3            // ATmega328P pin 5 (PD3): battery-circuit power hold

void setup() {
  // If the board is the battery-circuit PCB, keep its power switch ON all the time
  // (no sleep, never switches off). Harmless if pin 5 is not connected.
  pinMode(POWER_HOLD, OUTPUT);
  digitalWrite(POWER_HOLD, HIGH);

  Serial.begin(2400);

  radio.setOnPacket(handlePacket);
  radio.setOnAck(handleAck);
  radio.setOnAckFail(handleAckFail);
  radio.init();

  schedulerInit();
  nurse.setOnNursePressed(onNursePressed);
  nurse.setOnResetPressed(onResetPressed);
  nurse.setOnEmergencyPressed(onEmergencyPressed);
  // nurse.setOnBusy(onNursePressed);
  // nurse.setOnIdle(onResetPressed);
  // nurse.setOnEmergency(onEmergencyPressed);
  nurse.addExtraButton(BUTTON_E1, onExtra1Pressed);
  nurse.addExtraButton(BUTTON_E2, onExtra2Pressed);
  nurse.addExtraButton(BUTTON_E3, onExtra3Pressed);

  nurse.initHardware();
  Serial.print("?");
  delay(100);
  Serial.print("?");
  delay(100);
  Serial.print("?");
  delay(100);
  Serial.print("?");
}
#if (NODE_ID == GATEWAY_ID)
long lastLEDTIME;
#endif
void loop() {
  radio.loop();
  nurse.tick();
  schedulerLoop();
  #if (NODE_ID == GATEWAY_ID)
  if(millis()-lastLEDTIME>5000){
    lastLEDTIME = millis();
    digitalWrite(DOOR_INDICATOR,LOW);
  }
  #endif
}