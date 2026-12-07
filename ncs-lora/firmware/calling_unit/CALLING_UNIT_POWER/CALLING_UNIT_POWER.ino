// ======================= CALLING_UNIT_POWER.ino =======================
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

static volatile bool waitAckNurse = false;
static volatile bool waitAckReset = false;
static volatile bool waitAckEmer  = false;

static volatile uint32_t lastPidNurse = 0;
static volatile uint32_t lastPidReset = 0;
static volatile uint32_t lastPidEmer  = 0;

uint8_t nState;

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

  if (waitAckNurse && packetId == lastPidNurse) {
    waitAckNurse = false;
    DEBUG_PRINTLN("FAIL matched: NURSE");
  } else if (waitAckReset && packetId == lastPidReset) {
    waitAckReset = false;
    DEBUG_PRINTLN("FAIL matched: RESET");
  } else if (waitAckEmer && packetId == lastPidEmer) {
    waitAckEmer = false;
    DEBUG_PRINTLN("FAIL matched: EMERGENCY");
  } else {
    DEBUG_PRINTLN("FAIL did not match any pending event");
  }

  // Called only after ALL retries failed (about 8 s, up to 4 sends of the same packet).
  // Optional: you might want to show error UI / buzzer pattern here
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

static void handleAck(uint32_t packetId, uint8_t from) {
  DEBUG_PRINTLN("ACK received");

  if (from != GATEWAY_ID) return;

  if (waitAckNurse && packetId == lastPidNurse) {
    waitAckNurse = false;
    DEBUG_PRINTLN("ACK matched: NURSE");
  } else if (waitAckReset && packetId == lastPidReset) {
    waitAckReset = false;
    DEBUG_PRINTLN("ACK matched: RESET");
  } else if (waitAckEmer && packetId == lastPidEmer) {
    waitAckEmer = false;
    DEBUG_PRINTLN("ACK matched: EMERGENCY");
  } else {
    DEBUG_PRINTLN("ACK did not match any pending event");
  }
}

static void sendEventToGateway(uint8_t code,
                               volatile bool &waitFlag,
                               volatile uint32_t &lastPid,
                               const char* tag) {
  if ((uint8_t)NODE_ID == (uint8_t)GATEWAY_ID) {
    DEBUG_PRINTLN("I am gateway; TODO: handle locally");
    return;
  }

  if (waitFlag) {
    DEBUG_PRINTLN(": already waiting for ACK, ignoring press");
    return;
  }
  #ifndef BATTERY
  uint8_t payload[1] = { code };
  #else
  long batt = readVCC();
  DEBUG_PRINTLN(batt);
  float percent;
  if(batt>=4500){
    percent = 100;
  }
  else{
    DEBUG_PRINTLN((batt/1000.0));
    DEBUG_PRINTLN((batt/1000.0)-3.2);
    DEBUG_PRINTLN((4.5-3.2));
    DEBUG_PRINTLN(((batt/1000.0)-3.2)/(4.5-3.2));
    DEBUG_PRINTLN();
    
    // percent = (uint8_t)(((batt/1000.0)-3.2)/(4.5-3.2))*100;
    percent = ((batt/1000.0)-3.2)/(4.5-3.2)*100;
  }
  if(percent<0){
    percent=0;
  }
  DEBUG_PRINTLN((uint8_t)percent);
  uint8_t payload[2] = { code,(uint8_t)percent };
  #endif
  bool ok = radio.transmitDirect(GATEWAY_ID, PKT_DATA, payload, sizeof(payload));

  if (!ok) {
    DEBUG_PRINTLN(": transmit failed");
    return;
  }

  lastPid = radio.lastTxPacketId();
  waitFlag = true;

}

void flashLed( void* ctx){
  static uint8_t state = 0;
  if(state){
    digitalWrite(STICKER_LED,HIGH);
  }
  else{
    digitalWrite(STICKER_LED,LOW);
  }
  state = (state+1)%2;
}

SchedHandle h;


void onNursePressed() {
  #ifndef BATTERY
    if(nState!=0){
      return;
    }
  #endif
  nState = 1;
  DEBUG_PRINTLN("nurse button is pressed");
  sendEventToGateway(CODE_NURSE, waitAckNurse, lastPidNurse, "NURSE");
  digitalWrite(STICKER_LED,HIGH);
}

void onResetPressed() {
  #ifndef BATTERY
    if(nState==0){
      return;
    }
  #endif
  nState = 0;
  DEBUG_PRINTLN("reset button is pressed");
  sendEventToGateway(CODE_RESET, waitAckReset, lastPidReset, "RESET");
  #ifndef BATTERY
  digitalWrite(STICKER_LED,LOW);
  if(h){
    removeEvery(h);
  }
  #else
  digitalWrite(STICKER_LED,HIGH);
  #endif
}

void onEmergencyPressed() {
  #ifndef BATTERY
    if(nState!=1){
      return;
    }
  #endif
  nState = 2;
  DEBUG_PRINTLN("emergency button is pressed");
  sendEventToGateway(CODE_EMER, waitAckEmer, lastPidEmer, "EMER");
  #ifndef BATTERY
  h = addEvery(500,flashLed,nullptr);
  #else
  digitalWrite(STICKER_LED,HIGH);
  #endif
}

void onExtra1Pressed() {
  #ifndef BATTERY
    if(nState!=0){
      return;
    }
  #endif
  nState = 1;
  DEBUG_PRINTLN("nurse button is pressed");
  sendEventToGateway(CODE_EXTRA1, waitAckNurse, lastPidNurse, "EXTRA1");
  digitalWrite(STICKER_LED,HIGH);
}

void onExtra2Pressed() {
  #ifndef BATTERY
    if(nState!=0){
      return;
    }
  #endif
  nState = 1;
  DEBUG_PRINTLN("nurse button is pressed");
  sendEventToGateway(CODE_EXTRA2, waitAckNurse, lastPidNurse, "EXTRA2");
  digitalWrite(STICKER_LED,HIGH);
}

void onExtra3Pressed() {
  #ifndef BATTERY
    if(nState!=0){
      return;
    }
  #endif
  nState = 1;
  DEBUG_PRINTLN("nurse button is pressed");
  sendEventToGateway(CODE_EXTRA3, waitAckNurse, lastPidNurse, "EXTRA3");
  digitalWrite(STICKER_LED,HIGH);
}

void setup() {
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