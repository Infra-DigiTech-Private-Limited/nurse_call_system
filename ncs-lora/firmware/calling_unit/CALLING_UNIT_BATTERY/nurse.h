#ifndef NURSE_H
#define NURSE_H

#include <Arduino.h>

/* =========================
   Pins (defaults overridable)
   ========================= */

#ifndef STICKER_LED
  #define STICKER_LED      A0  // ATmega328P pin 23 (PC0) - sticker LED
#endif

#ifndef DOOR_INDICATOR
  #define DOOR_INDICATOR   A1  // ATmega328P pin 24 (PC1) - door / event LED
#endif

// Mandatory buttons (must exist as defines; but still guardable if you want)
#ifndef BUTTON_NURSE
  #define BUTTON_NURSE     7  // ATmega328P pin 13 (PD7) - nurse call button
#endif

#ifndef BUTTON_RESET
  #define BUTTON_RESET     6  // ATmega328P pin 12 (PD6) - reset button
#endif

#ifndef BUTTON_EMER
  #define BUTTON_EMER      8  // ATmega328P pin 14 (PB0) - emergency button
#endif

// Optional extras (purely optional; only used if you call addExtraButton)
#ifndef BUTTON_E1
  #define BUTTON_E1        A3  // ATmega328P pin 26 (PC3) - EXTRA1 button
#endif
#ifndef BUTTON_E2
  #define BUTTON_E2        A2  // ATmega328P pin 25 (PC2) - EXTRA2 button (code blue on the battery unit)
#endif
#ifndef BUTTON_E3
  #define BUTTON_E3        A4  // ATmega328P pin 27 (PC4) - EXTRA3 button (pantry)
#endif

#ifndef DEBOUNCE_MS
  #define DEBOUNCE_MS      50
#endif

typedef void (*ButtonHandler)();
typedef void (*StateHandler)();

class Nurse {
public:
  // ---- State machine (your existing 3 states) ----
  enum State : uint8_t {
    IDLE = 0,
    BUSY = 1,
    EMERGENCY = 2
  };

  Nurse();

  // ---- main lifecycle ----
  void initHardware();   // sets pinModes, initial states
  void tick();           // call every loop; debounces + fires callbacks once per press
  void syncStates();     // take the current pin levels as "already seen" (no callback for a button held at power-up)

  // ---- state ----
  void setState(State s);
  State getState() const { return state_; }

  void setOnIdle(StateHandler fn)      { onIdle_ = fn; }
  void setOnBusy(StateHandler fn)      { onBusy_ = fn; }
  void setOnEmergency(StateHandler fn) { onEmergencyState_ = fn; }

  // ---- mandatory press events ----
  void setOnNursePressed(ButtonHandler fn)     { onNursePressed_ = fn; }
  void setOnResetPressed(ButtonHandler fn)     { onResetPressed_ = fn; }
  void setOnEmergencyPressed(ButtonHandler fn) { onEmergencyPressed_ = fn; }

  // ---- optional extra buttons ----
  // Add as many as you want up to MAX_EXTRA_BUTTONS
  bool addExtraButton(uint8_t pin, ButtonHandler fn);
  void clearExtraButtons();

private:
  struct Button {
    uint8_t pin;
    bool lastStableState;
    bool lastReadState;
    uint32_t lastDebounceTime;
  };

  static constexpr uint8_t MAX_EXTRA_BUTTONS = 10;

  // mandatory button slots
  Button nurseBtn_;
  Button resetBtn_;
  Button emerBtn_;

  // extra buttons
  Button extraBtns_[MAX_EXTRA_BUTTONS];
  ButtonHandler extraHandlers_[MAX_EXTRA_BUTTONS];
  uint8_t extraCount_ = 0;

  // handlers
  ButtonHandler onNursePressed_ = nullptr;
  ButtonHandler onResetPressed_ = nullptr;
  ButtonHandler onEmergencyPressed_ = nullptr;

  StateHandler onIdle_ = nullptr;
  StateHandler onBusy_ = nullptr;
  StateHandler onEmergencyState_ = nullptr;

  // state
  State state_ = IDLE;

  // internal
  bool onStateChange_(State previous, State current);

  // returns true if "pressedFlash" happened this tick
  bool updateButton_(Button &b, uint32_t now);

  // safe invoke helper
  static inline void call_(void (*fn)()) { if (fn) fn(); }
};

#endif