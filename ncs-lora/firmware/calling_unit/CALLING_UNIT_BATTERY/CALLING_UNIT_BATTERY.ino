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

// ======================= CALLING_UNIT_BATTERY.ino =======================
// BATTERY PROGRAM VERSION 7 (2026-12-16) - battery-circuit board (soft power switch)
//   - EMERGENCY works only after a NURSE call: pressed directly it does nothing (no LED, not sent).
//     After a nurse call: red LED BLINKS for 1 s (not continuously), then off, call sent.
//   - "Nurse call made" is kept in EEPROM (the board switches off between presses);
//     RESET clears it. 128-cell ring, so the EEPROM does not wear out.
//   - Every other press: red LED STEADY ON for 1 s (no blinking), then off, then the board goes idle.
//   - No waiting for the gateway ACK for the LED.
//   - Red LED turns on the moment the board gets power (before the radio starts).
//   - The button that powered the board is read straight away, so short presses work.
//   - Every button sends (nurse, emergency, code blue, pantry, reset, extra1); the radio retries
//     until the gateway ACKs (up to ~8 s), but the LED does not depend on it.
//   - Pin 5 (PD3) HIGH keeps the board on; when the LED is off and the radio is done, pin 5 goes
//     LOW and the board switches itself off (zero current until the next press).
// Your original calling unit (buttons, LEDs, battery, state machine unchanged).
// Only the radio layer was replaced: wireless.h / wireless.ino / packet.h / nursenet.h
// (same API; adds random backoff, listen-before-talk and automatic retries until the gateway ACKs,
//  and works through the new boosters). Per-unit settings: see the block at the top of this file.
// third party imports
#include <Arduino.h>



// defenitions
#ifndef MAIN_DEBUG
#define MAIN_DEBUG 0
#endif

#define BATTERY 1

#define DEBUG_ENABLED MAIN_DEBUG
#define DEBUG_TAG "main"





// custom imports
#include "debug.h"

#include "nurse.h"
#include "wireless.h"
#include "scheduler.h"
#include <EEPROM.h>



static Nurse nurse;
static LoraP2p radio;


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
  // All retries used up (gateway off / out of range). The LED is not affected in this program.
  DEBUG_PRINTLN("no ACK from gateway");
}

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
        // DEBUGF("GW EVENT: NURSE from 0x%02X\n", pkt.f.src);
        Serial.print("NURSE,");
        Serial.print(pkt.f.src-0x10);
        Serial.print(","); 
        digitalWrite(DOOR_INDICATOR,HIGH);
        if(pkt.f.dataN>1){
          Serial.print(-(LoRa.rssi()));
          Serial.print(","); 
          Serial.println(pkt.f.data[1]);
        }
        else{
          Serial.println(-(LoRa.rssi()));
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
  // Gateway confirmed the call. The LED is not affected in this program.
  DEBUG_PRINTLN("ACK received");
}

// ---- press LED + soft power switch ----
#define POWER_HOLD          3        // ATmega328P pin 5 (PD3): HIGH = stay on, LOW = switch off
#define PRESS_LED_MS        1000     // red LED on for 1 s after a press
#define EMER_BLINK_MS       125      // emergency: LED toggles every 125 ms during that 1 s (4 blinks)
#define MAX_ON_MS           15000UL  // safety: switch off 15 s after the last press at the latest

SchedHandle hLedOff = 0;             // one-shot task that ends the 1 s
SchedHandle hBlink  = 0;             // repeating task while the emergency LED blinks
static bool     ledOn = false;
static uint8_t  blinkPhase = 0;
static uint32_t lastPressMs = 0;

static void ledOffNow() {
  if (hLedOff) { removeAfter(hLedOff); hLedOff = 0; }
  if (hBlink)  { removeEvery(hBlink);  hBlink  = 0; }
  digitalWrite(STICKER_LED, LOW);
  ledOn = false;
}

static void ledOffTask(void* ctx) {
  hLedOff = 0;                       // this one-shot has already fired
  ledOffNow();
}

static void flashLed(void* ctx) {
  blinkPhase ^= 1;
  digitalWrite(STICKER_LED, blinkPhase ? HIGH : LOW);
}

// LED steady on for 1 s. A new press starts the 1 s again.
static void startPressLed() {
  ledOffNow();
  ledOn = true;
  digitalWrite(STICKER_LED, HIGH);
  hLedOff = addAfter(PRESS_LED_MS, ledOffTask, nullptr);
}

// LED blinks for 1 s (emergency), then off.
static void startEmergencyBlink() {
  ledOffNow();
  ledOn = true;
  blinkPhase = 1;
  digitalWrite(STICKER_LED, HIGH);
  hBlink  = addEvery(EMER_BLINK_MS, flashLed, nullptr);
  hLedOff = addAfter(PRESS_LED_MS, ledOffTask, nullptr);
}

// ---- "nurse call made" kept through the power-off between presses (EEPROM) ----
// Written only when it changes (nurse sets it, reset clears it), rotating over a ring of 128 cells.
// Each cell: bit7 = lap (flips when the ring wraps), bits 6..3 = 1010 marker, bit0 = nurse called.
#define EE_RING_START  16
#define EE_RING_LEN    128
#define EE_MARK        0x50              // a fresh chip reads 0xFF = not valid
static uint8_t eePos = EE_RING_LEN - 1;
static uint8_t eeLap = 1;
static bool    nurseCalled = false;

static bool eeValid(uint8_t b) { return (b & 0x78) == EE_MARK; }

static void saveNurseCalled(bool v) {
  if (v == nurseCalled) return;          // no change: no write
  nurseCalled = v;
  if (++eePos >= EE_RING_LEN) { eePos = 0; eeLap ^= 1; }
  EEPROM.update(EE_RING_START + eePos, (uint8_t)((eeLap << 7) | EE_MARK | (v ? 1 : 0)));
}

static void loadNurseCalled() {
  uint8_t b0 = EEPROM.read(EE_RING_START);
  if (!eeValid(b0)) return;              // never saved (new chip): no nurse call
  uint8_t lap = b0 >> 7, i = 0;
  while (i + 1 < EE_RING_LEN) {
    uint8_t b = EEPROM.read(EE_RING_START + i + 1);
    if (!eeValid(b) || (b >> 7) != lap) break;
    i++;
  }
  eePos = i; eeLap = lap;
  nurseCalled = EEPROM.read(EE_RING_START + i) & 1;
}

static void sendEventToGateway(uint8_t code) {
  if ((uint8_t)NODE_ID == (uint8_t)GATEWAY_ID) return;

  long batt = readVCC();
  float percent = (batt >= 4500) ? 100 : ((batt / 1000.0) - 3.2) / (4.5 - 3.2) * 100;
  if (percent < 0) percent = 0;
  uint8_t payload[2] = { code, (uint8_t)percent };

  // The radio retries this packet by itself until the gateway ACKs (up to 4 tries, ~8 s).
  // A new press while one is still retrying replaces it (the old one is reported as failed).
  if (!radio.transmitDirect(GATEWAY_ID, PKT_DATA, payload, sizeof(payload))) {
    DEBUG_PRINTLN("first send failed, radio will retry");
  }
}

// Every button: LED on 1 s at once, then send. No waiting for the ACK.
static void onPress(uint8_t code) {
  digitalWrite(POWER_HOLD, HIGH);    // stay on (also if we had already started switching off)
  lastPressMs = millis();
  if (code == CODE_EMER) startEmergencyBlink(); else startPressLed();
  sendEventToGateway(code);
}

void onNursePressed()     { DEBUG_PRINTLN("nurse");     saveNurseCalled(true);  onPress(CODE_NURSE);  }
void onResetPressed()     { DEBUG_PRINTLN("reset");     saveNurseCalled(false); onPress(CODE_RESET);  }
void onExtra1Pressed()    { DEBUG_PRINTLN("extra1");    onPress(CODE_EXTRA1); }
void onExtra2Pressed()    { DEBUG_PRINTLN("code blue"); onPress(CODE_EXTRA2); }
void onExtra3Pressed()    { DEBUG_PRINTLN("pantry");    onPress(CODE_EXTRA3); }

// Emergency only after a nurse call: pressed directly -> nothing (no LED, nothing sent).
void onEmergencyPressed() {
  if (!nurseCalled) { DEBUG_PRINTLN("emergency ignored: no nurse call"); return; }
  DEBUG_PRINTLN("emergency");
  onPress(CODE_EMER);
}

// Switch the board off once the LED is off and the radio has nothing left to send.
static void powerOffWhenDone() {
  const bool busy = ledOn || radio.isAckPending();
  if (busy && (uint32_t)(millis() - lastPressMs) < MAX_ON_MS) return;
  ledOffNow();
  digitalWrite(POWER_HOLD, LOW);     // Q2 off -> Q1 off -> board off
  // If power is still there (a button is still held, or the board is fed another way),
  // the program keeps running and simply waits for the next press.
}

// Which button switched the board on? Read straight away, before the finger lifts.
static ButtonHandler bootPress = nullptr;
static void readBootButton() {
  struct { uint8_t pin; ButtonHandler fn; } b[] = {
    { BUTTON_NURSE, onNursePressed }, { BUTTON_EMER, onEmergencyPressed },
    { BUTTON_E2, onExtra2Pressed },   { BUTTON_E3, onExtra3Pressed },
    { BUTTON_RESET, onResetPressed }, { BUTTON_E1, onExtra1Pressed } };
  for (uint8_t i = 0; i < sizeof(b) / sizeof(b[0]); i++) pinMode(b[i].pin, INPUT_PULLUP);
  delayMicroseconds(100);
  for (uint8_t i = 0; i < sizeof(b) / sizeof(b[0]); i++)
    if (digitalRead(b[i].pin) == LOW) { bootPress = b[i].fn; return; }
}

void setup() {
  // FIRST: keep the soft power switch on, light the red LED at once, then catch the button
  // that turned the board on (before the finger lifts).
  pinMode(POWER_HOLD, OUTPUT);
  digitalWrite(POWER_HOLD, HIGH);
  pinMode(STICKER_LED, OUTPUT);
  readBootButton();
  loadNurseCalled();
  // instant LED feedback, before the radio starts - but not for an emergency press without a
  // nurse call (that press must do nothing)
  if (!(bootPress == onEmergencyPressed && !nurseCalled)) digitalWrite(STICKER_LED, HIGH);

  Serial.begin(9600);

  radio.setOnPacket(handlePacket);
  radio.setOnAck(handleAck);
  radio.setOnAckFail(handleAckFail);
  radio.init();

  schedulerInit();
  nurse.setOnNursePressed(onNursePressed);
  nurse.setOnResetPressed(onResetPressed);
  nurse.setOnEmergencyPressed(onEmergencyPressed);
  nurse.addExtraButton(BUTTON_E1, onExtra1Pressed);
  nurse.addExtraButton(BUTTON_E2, onExtra2Pressed);
  nurse.addExtraButton(BUTTON_E3, onExtra3Pressed);
  nurse.initHardware();
  nurse.syncStates();                // the power-up button is handled below, not again by tick()

  lastPressMs = millis();
  if (bootPress) {
    bootPress();                     // LED on 1 s + send the call
  } else {
    // Power came from a press, but the finger left before we could read the button.
    // We cannot know which call it was, so nothing is sent; the LED still lights for 1 s.
    DEBUG_PRINTLN("button released too early: LED only");
    startPressLed();
  }
}

void loop() {
  radio.loop();
  nurse.tick();
  schedulerLoop();
  powerOffWhenDone();
}
