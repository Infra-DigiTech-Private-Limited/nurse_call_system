// ======================= booster_types.h =======================
// Types used by BOOSTER.ino. They are in a header because the Arduino IDE generates
// function prototypes near the top of the .ino; a struct defined inside the .ino after the
// first function would not be known yet ("'Entry' does not name a type").
#pragma once
#include <Arduino.h>
#include "nursenet.h"

enum : uint8_t { E_FREE = 0, E_PENDING, E_FORWARDED, E_SUPPRESSED, E_DONE };

struct Entry {
  uint32_t pid;
  uint16_t net;       // netId of the NCS the frame belongs to
  uint32_t dueMs;
  uint32_t lastMs;
  uint8_t  type;
  uint8_t  state;
  uint8_t  level;     // hopN of the frame I first heard
  uint8_t  len;
  uint8_t  rssiN;
  uint8_t  lbt;
  uint8_t  buf[NN_MAX_FRAME];
};
