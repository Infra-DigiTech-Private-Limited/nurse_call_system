#pragma once
#include <Arduino.h>

/*
  The including header must define:

    #define DEBUG_ENABLED 1 or 0
    #define DEBUG_TAG "GPS"   // or UI, I2C, etc.

  If not defined, defaults are safe.
*/

#ifndef DEBUG_ENABLED
  #define DEBUG_ENABLED 0
#endif

#ifndef DEBUG_TAG
  #define DEBUG_TAG "debug"
#endif


#if DEBUG_ENABLED

  #define DEBUG_PRINTLN(msg) \
    Serial.print(F("[" DEBUG_TAG "]\t")); \
    Serial.println(msg)

#else

  /* TRUE BLANK — zero code, zero memory */

  #define DEBUG_PRINTLN(msg)

#endif