#include "nurse.h"

// ---------------- Debug (module-local) ----------------
// Turn scheduler debug on/off here (or override via build flags before compile).
#ifndef NURSE_DEBUG
#define NURSE_DEBUG 0
#endif

#define DEBUG_ENABLED NURSE_DEBUG
#define DEBUG_TAG "nurse"
#include "debug.h"

Nurse::Nurse()
: nurseBtn_{BUTTON_NURSE, HIGH, HIGH, 0},
  resetBtn_{BUTTON_RESET, HIGH, HIGH, 0},
  emerBtn_{BUTTON_EMER,  HIGH, HIGH, 0}
{
  // extras start empty
}

void Nurse::initHardware() {
  DEBUG_PRINTLN("Init hardware function");
  pinMode(STICKER_LED, OUTPUT);
  pinMode(DOOR_INDICATOR, OUTPUT);

  pinMode(BUTTON_NURSE, INPUT_PULLUP);
  pinMode(BUTTON_RESET, INPUT_PULLUP);
  pinMode(BUTTON_EMER,  INPUT_PULLUP);

  // configure any added extra pins
  for (uint8_t i = 0; i < extraCount_; i++) {
    pinMode(extraBtns_[i].pin, INPUT_PULLUP);
  }
}

bool Nurse::addExtraButton(uint8_t pin, ButtonHandler fn) {
  if (extraCount_ >= MAX_EXTRA_BUTTONS) return false;
  DEBUG_PRINTLN(String("Adding a new button: ")+pin);
  // initialize button state as HIGH (pullup)
  extraBtns_[extraCount_] = Button{pin, HIGH, HIGH, 0};
  extraHandlers_[extraCount_] = fn;
  extraCount_++;
  return true;
}

void Nurse::clearExtraButtons() {
  extraCount_ = 0;
}

void Nurse::tick() {
  uint32_t now = millis();

  // Mandatory buttons
  if (updateButton_(nurseBtn_, now)) call_(onNursePressed_);
  if (updateButton_(resetBtn_, now)) call_(onResetPressed_);
  if (updateButton_(emerBtn_,  now)) call_(onEmergencyPressed_);

  // Optional extras
  for (uint8_t i = 0; i < extraCount_; i++) {
    if (updateButton_(extraBtns_[i], now)) call_(extraHandlers_[i]);
  }
}

bool Nurse::updateButton_(Button &b, uint32_t now) {
  bool reading = digitalRead(b.pin);

  // If reading changed → reset debounce timer
  if (reading != b.lastReadState) {
    b.lastDebounceTime = now;
    b.lastReadState = reading;
  }

  // If stable beyond debounce time
  if ((now - b.lastDebounceTime) > DEBOUNCE_MS) {
    if (reading != b.lastStableState) {
      b.lastStableState = reading;

      // LOW = pressed (flash trigger, only once per press)
      if (reading == LOW) {
        return true;
      }
    }
  }

  return false;
}

void Nurse::setState(State s) {
  if (onStateChange_(state_, s)) {
    state_ = s;
  }
}

bool Nurse::onStateChange_(State previous, State current) {
  // keep your original rules (you can adjust)
  if (previous == Nurse::State::IDLE && current == Nurse::State::EMERGENCY) {
    return false;
  }
  if (previous == current) {
    return false;
  }

  // state-entry callbacks (safe)
  if (current == Nurse::State::EMERGENCY) {
    call_(onEmergencyState_);
  } else if (current == Nurse::State::IDLE) {
    call_(onIdle_);
  } else if (current == Nurse::State::BUSY) {
    call_(onBusy_);
  }

  return true;
}
void Nurse::syncStates() {
  uint32_t now = millis();
  Button* fixed[3] = { &nurseBtn_, &resetBtn_, &emerBtn_ };
  for (uint8_t i = 0; i < 3; i++) {
    bool r = digitalRead(fixed[i]->pin);
    fixed[i]->lastStableState = r; fixed[i]->lastReadState = r; fixed[i]->lastDebounceTime = now;
  }
  for (uint8_t i = 0; i < extraCount_; i++) {
    bool r = digitalRead(extraBtns_[i].pin);
    extraBtns_[i].lastStableState = r; extraBtns_[i].lastReadState = r; extraBtns_[i].lastDebounceTime = now;
  }
}
