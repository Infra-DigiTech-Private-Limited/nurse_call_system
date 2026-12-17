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
// VERSION 13 (2026-12-16)
//   - The button that switches the board on is read AT ONCE, so a short press at power-up
//     (e.g. reset after reconnecting) is never lost.
//   - Power-up with no button: the saved state is sent again so the screen matches the unit:
//       no call open  -> RESET            (clears a call still shown on the TV)
//       call open     -> that call again  (the Pi ignores it if it is already shown)
//       emergency on  -> NURSE, then EMER
//     The LED does not wait for this; it shows the saved state at once.
//   - EEPROM now also remembers WHICH call is open (nurse / code blue / pantry / extra1).
// (from VERSION 12, 2026-12-16)
//   - POWER CUT: the open call is saved in EEPROM. When power comes back the unit continues
//     from there: LED steady ON (call) or blinking (emergency) until reset.
//   - Emergency blinks FAST: 250 ms ON / 250 ms OFF (2 blinks per second).
// (from VERSION 11, 2026-12-16)
//   NURSE, CODE BLUE, PANTRY, EXTRA1 : sent to the gateway. When the gateway ACKs ->
//                                      red LED STEADY ON until reset. First click only:
//                                      while a call is on, these buttons do nothing.
//   EMERGENCY : only after a nurse call is on. When the gateway ACKs ->
//               red LED BLINKS fast until reset. Pressing it again does nothing.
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
#include <EEPROM.h>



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
static uint8_t callCode = 0;       // which call is open (CODE_NURSE / EXTRA2 / EXTRA3 / EXTRA1)
static bool pendingSync = false;   // the packet waiting for its ACK is a power-up re-send
static uint8_t syncNext = 0;       // power-up re-send: send this code after the current one is ACKed

#define GATEWAY_ID     0x01
#define CODE_NURSE     0x12
#define CODE_RESET     0x13
#define CODE_EMER      0x14
#define CODE_EXTRA1    0x15
#define CODE_EXTRA2    0x16
#define CODE_EXTRA3    0x17

// ---- keep the call state through a power cut (EEPROM) ----
// Written only when the state changes (ACK of a call / emergency, or reset). The writes rotate over
// a ring of 128 EEPROM cells (wear levelling), so even 100 calls a day last for decades.
// Each cell: bit7 = lap (flips every time the ring wraps), bits 6..3 = 1010 marker, bits 2..0 = state:
//   0 no call   1 nurse   2 code blue   3 pantry   4 extra1   5 nurse + emergency
#define EE_RING_START  16
#define EE_RING_LEN    128
#define EE_MARK        0x50              // bits 6..3 = 1010 (a fresh chip reads 0xFF = not valid)
static uint8_t eePos = EE_RING_LEN - 1;  // last written cell
static uint8_t eeLap = 1;
static uint8_t eeLast = 0;               // last saved state

static bool eeValid(uint8_t b) { return (b & 0x78) == EE_MARK; }

static uint8_t stateNow() {
  if (!callActive) return 0;
  if (emerSent) return 5;
  switch (callCode) {
    case CODE_EXTRA2: return 2;
    case CODE_EXTRA3: return 3;
    case CODE_EXTRA1: return 4;
    default:          return 1;          // nurse
  }
}

static void saveState() {
  uint8_t st = stateNow();
  if (st == eeLast) return;              // nothing changed: no write
  if (++eePos >= EE_RING_LEN) { eePos = 0; eeLap ^= 1; }
  EEPROM.update(EE_RING_START + eePos, (uint8_t)((eeLap << 7) | EE_MARK | st));
  eeLast = st;
}

static void loadState() {
  uint8_t b0 = EEPROM.read(EE_RING_START);
  if (!eeValid(b0)) return;              // never saved (new chip): stay idle
  uint8_t lap = b0 >> 7, i = 0;          // newest cell = last one of the current lap
  while (i + 1 < EE_RING_LEN) {
    uint8_t b = EEPROM.read(EE_RING_START + i + 1);
    if (!eeValid(b) || (b >> 7) != lap) break;
    i++;
  }
  eePos = i; eeLap = lap;
  uint8_t st = EEPROM.read(EE_RING_START + i) & 7;
  if (st > 5) st = 0;
  eeLast = st;
  static const uint8_t codeOf[6] = { 0, CODE_NURSE, CODE_EXTRA2, CODE_EXTRA3, CODE_EXTRA1, CODE_NURSE };
  callActive = (st != 0);
  callCode   = codeOf[st];
  nurseOn    = (st == 1 || st == 5);
  emerSent   = (st == 5);
}

// Works for BOTH gateway (NODE_ID==0x01) and normal nodes.
// Assumes:
// - Nodes send PKT_DATA to gateway with payload[0] = 0x12/0x13/0x14
// - ACKs are handled inside LoraP2p (handlePacket won't see PKT_ACK)
// - If later you want gateway to send commands/data back to nodes, extend below.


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
    pendingSync = false; syncNext = 0;   // power-up re-send given up (gateway off)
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
#define EMER_BLINK_MS 250             // emergency: LED 250 ms ON / 250 ms OFF (fast), until reset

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
  if (code == CODE_EMER) {            // emergency accepted -> fast blink until reset
    if (nurseOn) { emerSent = true; ledBlink(); saveState(); }
    return;
  }
  // nurse / code blue / pantry / extra1 accepted -> steady on until reset
  callActive = true;
  callCode   = code;
  nurseOn    = (code == CODE_NURSE);
  ledOn();
  saveState();
}

static void sendEventToGateway(uint8_t code, bool sync);
static void handleAck(uint32_t packetId, uint8_t from) {
  DEBUG_PRINTLN("ACK received");
  if (from != GATEWAY_ID) return;
  if (pendingAck && packetId == pendingPid) {
    pendingAck = false;
    DEBUG_PRINTLN("ACK matched");
    if (pendingSync) {                // power-up re-send: state is already set, only continue
      uint8_t next = syncNext;
      syncNext = 0;
      pendingSync = false;
      if (next) sendEventToGateway(next, true);
      return;
    }
    applyConfirmed(pendingCode);
  }
}

// Sends one event. While an earlier press is still waiting for its ACK, only RESET and EMERGENCY
// may go out (they replace the waiting one; a late ACK for the old packet is ignored by the radio).
// A power-up re-send can be replaced by any press.
static void sendEventToGateway(uint8_t code, bool sync) {
  if ((uint8_t)NODE_ID == (uint8_t)GATEWAY_ID) return;
  // A real press always replaces a power-up re-send (that is only a background tidy-up).
  if (pendingAck && !pendingSync && !sync && code != CODE_RESET && code != CODE_EMER) {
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
  pendingSync = sync;
  if (!sync) syncNext = 0;            // a real press ends any power-up re-send
}
static void sendEventToGateway(uint8_t code) { sendEventToGateway(code, false); }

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
  callCode   = 0;
  saveState();                                   // a power cut now must not bring the call back
  ledOff();                                      // LED off at once
  sendEventToGateway(CODE_RESET);                // tell the gateway (radio retries until ACK)
}

#define FW_VERSION "13"
#define POWER_HOLD 3            // ATmega328P pin 5 (PD3): battery-circuit power hold

// ---- the press that switched the board on (battery-circuit board, soft switch not bridged) ----
static ButtonHandler bootPress = nullptr;
static uint8_t bootPin = 0xFF;                   // its pin; tick() ignores it until released once
static void readBootButton() {
  struct { uint8_t pin; ButtonHandler fn; } b[] = {
    { BUTTON_NURSE, onNursePressed }, { BUTTON_EMER, onEmergencyPressed },
    { BUTTON_E2, onExtra2Pressed },   { BUTTON_E3, onExtra3Pressed },
    { BUTTON_RESET, onResetPressed }, { BUTTON_E1, onExtra1Pressed } };
  for (uint8_t i = 0; i < sizeof(b) / sizeof(b[0]); i++) pinMode(b[i].pin, INPUT_PULLUP);
  delayMicroseconds(100);
  for (uint8_t i = 0; i < sizeof(b) / sizeof(b[0]); i++)
    if (digitalRead(b[i].pin) == LOW) { bootPress = b[i].fn; bootPin = b[i].pin; return; }
}
// tick() would see the power-up button as a new press once setup() is done: skip that one.
static bool skipBootRepeat(uint8_t pin) {
  if (pin != bootPin) return false;
  return true;
}
static void tickNurse()  { if (!skipBootRepeat(BUTTON_NURSE)) onNursePressed();     }
static void tickReset()  { if (!skipBootRepeat(BUTTON_RESET)) onResetPressed();     }
static void tickEmer()   { if (!skipBootRepeat(BUTTON_EMER))  onEmergencyPressed(); }
static void tickE1()     { if (!skipBootRepeat(BUTTON_E1))    onExtra1Pressed();    }
static void tickE2()     { if (!skipBootRepeat(BUTTON_E2))    onExtra2Pressed();    }
static void tickE3()     { if (!skipBootRepeat(BUTTON_E3))    onExtra3Pressed();    }

void setup() {
  // If the board is the battery-circuit PCB, keep its power switch ON all the time
  // (no sleep, never switches off). Harmless if pin 5 is not connected.
  pinMode(POWER_HOLD, OUTPUT);
  digitalWrite(POWER_HOLD, HIGH);
  readBootButton();                              // catch the press that switched the board on

  Serial.begin(2400);

  radio.setOnPacket(handlePacket);
  radio.setOnAck(handleAck);
  radio.setOnAckFail(handleAckFail);
  radio.init();

  schedulerInit();
  nurse.setOnNursePressed(tickNurse);
  nurse.setOnResetPressed(tickReset);
  nurse.setOnEmergencyPressed(tickEmer);
  // nurse.setOnBusy(onNursePressed);
  // nurse.setOnIdle(onResetPressed);
  // nurse.setOnEmergency(onEmergencyPressed);
  nurse.addExtraButton(BUTTON_E1, tickE1);
  nurse.addExtraButton(BUTTON_E2, tickE2);
  nurse.addExtraButton(BUTTON_E3, tickE3);

  nurse.initHardware();

  // Power came back: continue the call that was open before the power cut.
  loadState();
  if (emerSent)        ledBlink();               // emergency was on -> blink again
  else if (callActive) ledOn();                  // a call was on    -> steady on again
  Serial.print("?");
  delay(100);
  Serial.print("?");
  delay(100);
  Serial.print("?");
  delay(100);
  Serial.print("?");

  if (bootPress) {
    bootPress();                                 // the press that switched the board on
  } else {
    // Power came back with no button pressed: send the saved state again so the screen
    // matches this unit (clears a stale call on the TV, or shows a call the Pi lost).
    if (!callActive)   sendEventToGateway(CODE_RESET, true);
    else if (emerSent) { sendEventToGateway(CODE_NURSE, true); syncNext = CODE_EMER; }
    else               sendEventToGateway(callCode, true);
  }
}
#if (NODE_ID == GATEWAY_ID)
long lastLEDTIME;
#endif
void loop() {
  if (bootPin != 0xFF && digitalRead(bootPin) == HIGH) bootPin = 0xFF;   // power-up button released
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