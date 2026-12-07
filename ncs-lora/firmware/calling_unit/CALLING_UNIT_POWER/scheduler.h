#pragma once
#include <Arduino.h>

#ifdef __cplusplus
extern "C" {
#endif

// ---- Config ----
#ifndef SCHED_MAX_TASKS
#define SCHED_MAX_TASKS 16
#endif

// Handle: 0 = invalid, otherwise (index+1)
typedef uint8_t SchedHandle;

// Callback signature (context is optional, can be nullptr)
typedef void (*SchedFn)(void* ctx);

// ---- API ----
void schedulerInit();

// Call this frequently from loop().
// Uses millis() internally.
void schedulerLoop();

// Optional: pass your own "now" (unit tests / custom time base)
void schedulerLoopAt(uint32_t nowMs);

// Repeating task: runs every intervalMs. First run occurs after intervalMs.
// Returns handle (0 on failure).
SchedHandle addEvery(uint32_t intervalMs, SchedFn fn, void* ctx);

// One-shot task: runs once after delayMs.
// Returns handle (0 on failure).
SchedHandle addAfter(uint32_t delayMs, SchedFn fn, void* ctx);

// Remove task by handle (safe to call multiple times).
void removeEvery(SchedHandle h);
void removeAfter(SchedHandle h);

// Optional utility
bool schedulerIsValid(SchedHandle h);

#ifdef __cplusplus
}
#endif