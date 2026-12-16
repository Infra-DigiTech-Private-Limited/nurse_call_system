// #####################################################################
// ##########   SET THESE FOR EACH CALLING UNIT BEFORE UPLOAD   ##########
// #####################################################################
#define BED_NUMBER  1                 // <-- bed number of THIS unit: 1 ... 238
#define NODE_ID     (0x10 + BED_NUMBER) //  automatic: bed 1 = 0x11, bed 2 = 0x12 ... bed 18 = 0x22
                                      //  (the Pi shows bed = NODE_ID - 0x10)
#define NET_ID      0xBEEF            // nurse station: 1 = 0xBEEF, 2 = 0xBEF0, 3 = 0xBEF1
                                      //  must match that station's GATEWAY.ino
#define FREQ_LORA   443E6             // SAME on every unit, booster and gateway
#if (BED_NUMBER < 1) || (BED_NUMBER > 238)
  #error "BED_NUMBER must be 1 ... 238"
#endif
// #####################################################################

// ======================= CALLING_UNIT_POWER.ino =======================
// VERSION 11 (2026-12-16)
//   NURSE, CODE BLUE, PANTRY, EXTRA1 : sent to the gateway. When the gateway ACKs ->
//                                      red LED STEADY ON until reset. First click only:
//                                      while a call is on, these buttons do nothing.
//   EMERGENCY : only after a nurse call is on. When the gateway ACKs ->
//               red LED BLINKS 1 s ON / 1 s OFF until reset. Pressing it again does nothing.
//   RESET     : red LED OFF at once, and the reset is sent to the gateway.
//   Gateway OFF -> no ACK -> the LED never lights up.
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

// Call state: set by gateway ACKs, cleared at once by the RESET button (RAM; unit is always powered).
static bool callActive  = false;   // a call (nurse / code blue / pantry / extra1) ACKed, not reset yet
static bool nurseOn     = false;   // that call was NURSE (emergency allowed)
static bool emerSent    = false;   // emergency ACKed, not reset yet (LED blinking)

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

// ---- red (sticker) LED ----
#define EMER_BLINK_MS 1000            // emergency: LED 1 s ON, 1 s OFF, repeating until reset

SchedHandle hBlink = 0;
static uint8_t blinkPhase = 0;

void flashLed(void* ctx) {
  blinkPhase ^= 1;
  digitalWrite(STICKER_LED, blinkPhase ? HIGH : LOW);
}

static void stopBlink() {
  if (hBlink) { removeEvery(hBlink); hBlink = 0; }
}

static void ledOff() { stopBlink(); digitalWrite(STICKER_LED, LOW);  }
static void ledOn()  { stopBlink(); digitalWrite(STICKER_LED, HIGH); }
static void ledBlink() {
  if (hBlink) return;                 // already blinking
  blinkPhase = 1;
  digitalWrite(STICKER_LED, HIGH);
  hBlink = addEvery(EMER_BLINK_MS, flashLed, nullptr);
}

// Called only when the gateway ACKs the packet we are waiting for.
static void applyConfirmed(uint8_t code) {
  if (code == CODE_RESET) return;     // LED was already turned off when reset was pressed
  if (code == CODE_EMER) {            // emergency accepted -> blink 1 s / 1 s until reset
    if (nurseOn) { emerSent = true; ledBlink(); }
    return;
  }
  // nurse / code blue / pantry / extra1 accepted -> steady on until reset
  callActive = true;
  nurseOn    = (code == CODE_NURSE);
  ledOn();
}

static void handleAck(uint32_t packetId, uint8_t from) {
  DEBUG_PRINTLN("ACK received");
  if (from != GATEWAY_ID) return;
  if (pendingAck && packetId == pendingPid) {
    pendingAck = false;
    DEBUG_PRINTLN("ACK matched");
    applyConfirmed(pendingCode);
  }
}

// Sends one event. While an earlier press is still waiting for its ACK, only RESET and EMERGENCY
// may go out (they replace the waiting one; a late ACK for the old packet is ignored by the radio).
static void sendEventToGateway(uint8_t code) {
  if ((uint8_t)NODE_ID == (uint8_t)GATEWAY_ID) return;
  if (pendingAck && code != CODE_RESET && code != CODE_EMER) {
    DEBUG_PRINTLN("waiting for ACK, press ignored");
    return;
  }
  uint8_t payload[1] = { code };
  if (!radio.transmitDirect(GATEWAY_ID, PKT_DATA, payload, sizeof(payload))) {
    DEBUG_PRINTLN("first send failed, radio will retry");
  }
  pendingPid  = radio.lastTxPacketId();   // remember it even if the first send failed
  pendingCode = code;
  pendingAck  = true;
}

// First click: nurse / code blue / pantry / extra1 are sent only when no call is on.
static void sendCall(uint8_t code, const char* name) {
  DEBUG_PRINTLN(name);
  if (callActive) { DEBUG_PRINTLN("a call is already on: ignored, press reset"); return; }
  sendEventToGateway(code);
}

void onNursePressed()  { sendCall(CODE_NURSE,  "NURSE pressed");     }
void onExtra2Pressed() { sendCall(CODE_EXTRA2, "CODE BLUE pressed"); }
void onExtra3Pressed() { sendCall(CODE_EXTRA3, "PANTRY pressed");    }
void onExtra1Pressed() { sendCall(CODE_EXTRA1, "EXTRA1 pressed");    }

void onEmergencyPressed() {
  DEBUG_PRINTLN("EMERGENCY pressed");
  if (!nurseOn || emerSent) { DEBUG_PRINTLN("emergency ignored (needs nurse call on, once)"); return; }
  sendEventToGateway(CODE_EMER);
}

void onResetPressed() {
  DEBUG_PRINTLN("RESET pressed");
  callActive = false;                            // clear at once
  nurseOn    = false;
  emerSent   = false;
  ledOff();                                      // LED off at once
  sendEventToGateway(CODE_RESET);                // tell the gateway (radio retries until ACK)
}

#define FW_VERSION "11"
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