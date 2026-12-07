// ======================= CALLING_UNIT.ino =======================
// Room calling unit: Arduino Uno/Nano + RA-02 (LoRa pins CS 10, RST 9, DIO0 2, SPI 11/12/13)
// Files in this folder: CALLING_UNIT.ino, wireless.ino, wireless.h, packet.h, nursenet.h
//
// >>> SET PER ROOM <<<   NODE_ID = bed + 0x10   (bed 1 -> 0x11, bed 2 -> 0x12, bed 18 -> 0x22)
// >>> SET PER STATION << NET_ID  (must match the gateway / Pi of that nurse station)
//
// Buttons (to GND, internal pull-up):  D3 = NURSE   D4 = RESET   D5 = EMER   (edit below)
// LED SIGNAL_LED (A5): ON while waiting for the gateway ACK, OFF when ACK received,
//                      fast blink 3 s when no ACK after all retries (press again).
// Serial Monitor 9600 (optional test): type 1 = NURSE, 2 = RESET, 3 = EMER.

#include <Arduino.h>

#define NODE_ID 0x11

// >>> SET NET_ID PER NURSE STATION (same value in all units and the gateway of one station) <<<
//     Station 1 = 0xBEEF, station 2 = 0xBEF0, station 3 = 0xBEF1.
//     The booster's NCS_NET_IDS list must contain it.
#define NET_ID 0xBEEF

// ---- buttons (set a pin to -1 if that button is not fitted) ----
#define BTN_NURSE   3     // ATmega328P pin 5 (PD3) - nurse call button
#define BTN_RESET   4     // ATmega328P pin 6 (PD4) - reset button
#define BTN_EMER    5     // ATmega328P pin 11 (PD5) - emergency button
#define DEBOUNCE_MS 40UL

#define CODE_NURSE  0x12
#define CODE_RESET  0x13
#define CODE_EMER   0x14

#include "wireless.h"

static_assert(NODE_ID >= NN_ROOM_ID_MIN && NODE_ID <= NN_ROOM_ID_MAX, "NODE_ID must be a room ID 0x11..0xFE");

static LoraP2p radio;

struct Button { int8_t pin; uint8_t code; bool last; uint32_t changedMs; };
static Button buttons[] = {
  { BTN_NURSE, CODE_NURSE, true, 0 },
  { BTN_RESET, CODE_RESET, true, 0 },
  { BTN_EMER,  CODE_EMER,  true, 0 },
};
#define BUTTON_COUNT (sizeof(buttons) / sizeof(buttons[0]))

static uint32_t failBlinkUntil = 0;

static void onAck(uint32_t pid, uint8_t from) {
  Serial.print(F("ACK ok pid=")); Serial.print(pid, HEX);
  Serial.print(F(" from=0x")); Serial.println(from, HEX);
}

static void onAckFail(uint32_t pid, uint8_t to) {
  (void)to;
  Serial.print(F("NO ACK after retries pid=")); Serial.println(pid, HEX);
  failBlinkUntil = millis() + 3000UL;      // show the failure; the user can press again
}

static void sendCode(uint8_t code) {
  uint8_t d[1] = { code };                 // battery units: add d[1] = percent and length 2
  Serial.print(F("SEND code=0x")); Serial.println(code, HEX);
  radio.transmitDirect(NN_GATEWAY_ID, PKT_DATA, d, 1);
}

static void pollButtons() {
  const uint32_t now = millis();
  for (uint8_t i = 0; i < BUTTON_COUNT; i++) {
    Button& b = buttons[i];
    if (b.pin < 0) continue;
    const bool level = digitalRead(b.pin);              // HIGH = released (pull-up)
    if (level != b.last && (uint32_t)(now - b.changedMs) >= DEBOUNCE_MS) {
      b.last = level;
      b.changedMs = now;
      if (level == LOW) sendCode(b.code);               // pressed
    }
  }
}

static void updateFailBlink() {
  if (failBlinkUntil == 0) return;
  if ((int32_t)(millis() - failBlinkUntil) >= 0 || radio.isAckPending()) {
    failBlinkUntil = 0;
    if (!radio.isAckPending()) digitalWrite(SIGNAL_LED, LOW);
    return;
  }
  digitalWrite(SIGNAL_LED, ((millis() / 100) & 1) ? HIGH : LOW);
}

void setup() {
  Serial.begin(9600);
  for (uint8_t i = 0; i < BUTTON_COUNT; i++)
    if (buttons[i].pin >= 0) pinMode(buttons[i].pin, INPUT_PULLUP);

  radio.setOnAck(onAck);
  radio.setOnAckFail(onAckFail);
  while (!radio.init()) delay(2000);       // "# LORA INIT FAILED" on Serial = check wiring
  Serial.print(F("UNIT READY node=0x")); Serial.print(NODE_ID, HEX);
  Serial.print(F(" bed=")); Serial.print(NODE_ID - 0x10);
  Serial.print(F(" net=0x")); Serial.println((uint16_t)NET_ID, HEX);
}

void loop() {
  radio.loop();                            // ACK timeout + retries run here: call often
  pollButtons();
  updateFailBlink();
  if (Serial.available()) {
    const char c = Serial.read();
    if (c == '1') sendCode(CODE_NURSE);
    else if (c == '2') sendCode(CODE_RESET);
    else if (c == '3') sendCode(CODE_EMER);
  }
}
