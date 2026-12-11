#include "scheduler.h"

// ---------------- Debug (module-local) ----------------
// Turn scheduler debug on/off here (or override via build flags before compile).
#ifndef SCHED_DEBUG
#define SCHED_DEBUG 0
#endif

#define DEBUG_ENABLED SCHED_DEBUG
#define DEBUG_TAG "sched"
#include "debug.h"

// ---------------- Internals ----------------
enum TaskType : uint8_t {
  TASK_NONE  = 0,
  TASK_EVERY = 1,
  TASK_AFTER = 2,
};

struct TaskSlot {
  uint8_t   type;       // TaskType
  uint32_t  periodMs;   // interval or delay
  uint32_t  t0;         // for EVERY: lastRun; for AFTER: start time
  SchedFn   fn;
  void*     ctx;
  uint8_t   nextFree;   // free-list link (index)
};

static TaskSlot g_tasks[SCHED_MAX_TASKS];
static uint8_t  g_freeHead = 0;   // index of first free slot
static bool     g_inited = false;

static inline bool timeDue(uint32_t now, uint32_t since, uint32_t delta) {
  // millis() wrap-safe: due if (now - since) >= delta
  return (uint32_t)(now - since) >= delta;
}

static inline bool handleToIndex(SchedHandle h, uint8_t* outIdx) {
  if (h == 0) return false;
  uint16_t idx = (uint16_t)h - 1;
  if (idx >= SCHED_MAX_TASKS) return false;
  *outIdx = (uint8_t)idx;
  return true;
}

static uint8_t allocSlot() {
  if (g_freeHead >= SCHED_MAX_TASKS) return 0xFF;
  uint8_t idx = g_freeHead;
  g_freeHead = g_tasks[idx].nextFree;
  return idx;
}

static void freeSlot(uint8_t idx) {
  g_tasks[idx].type = TASK_NONE;
  g_tasks[idx].fn   = nullptr;
  g_tasks[idx].ctx  = nullptr;
  g_tasks[idx].periodMs = 0;
  g_tasks[idx].t0 = 0;

  g_tasks[idx].nextFree = g_freeHead;
  g_freeHead = idx;
}

// ---------------- Public API ----------------
void schedulerInit() {
  // Build free list 0 -> 1 -> 2 -> ... -> (N-1) -> 0xFF sentinel
  for (uint8_t i = 0; i < SCHED_MAX_TASKS; i++) {
    g_tasks[i].type = TASK_NONE;
    g_tasks[i].fn = nullptr;
    g_tasks[i].ctx = nullptr;
    g_tasks[i].periodMs = 0;
    g_tasks[i].t0 = 0;
    g_tasks[i].nextFree = (i + 1 < SCHED_MAX_TASKS) ? (uint8_t)(i + 1) : 0xFF;
  }
  g_freeHead = 0;
  g_inited = true;
  DEBUG_PRINTLN("init");
}

bool schedulerIsValid(SchedHandle h) {
  uint8_t idx;
  if (!handleToIndex(h, &idx)) return false;
  return g_tasks[idx].type != TASK_NONE;
}

SchedHandle addEvery(uint32_t intervalMs, SchedFn fn, void* ctx) {
  if (!g_inited) schedulerInit();
  if (!fn || intervalMs == 0) return 0;

  uint8_t idx = allocSlot();
  if (idx == 0xFF) {
    DEBUG_PRINTLN("addEvery fail: no slots");
    return 0;
  }

  g_tasks[idx].type = TASK_EVERY;
  g_tasks[idx].periodMs = intervalMs;
  g_tasks[idx].fn = fn;
  g_tasks[idx].ctx = ctx;
  g_tasks[idx].t0 = millis(); // lastRun = now; first run after intervalMs

  DEBUG_PRINTLN("addEvery ok");
  return (SchedHandle)(idx + 1);
}

SchedHandle addAfter(uint32_t delayMs, SchedFn fn, void* ctx) {
  if (!g_inited) schedulerInit();
  if (!fn) return 0;

  uint8_t idx = allocSlot();
  if (idx == 0xFF) {
    DEBUG_PRINTLN("addAfter fail: no slots");
    return 0;
  }

  g_tasks[idx].type = TASK_AFTER;
  g_tasks[idx].periodMs = delayMs;
  g_tasks[idx].fn = fn;
  g_tasks[idx].ctx = ctx;
  g_tasks[idx].t0 = millis(); // start time

  DEBUG_PRINTLN("addAfter ok");
  return (SchedHandle)(idx + 1);
}

void removeEvery(SchedHandle h) {
  uint8_t idx;
  if (!handleToIndex(h, &idx)) return;
  if (g_tasks[idx].type != TASK_EVERY) return;
  freeSlot(idx);
  DEBUG_PRINTLN("removeEvery");
}

void removeAfter(SchedHandle h) {
  uint8_t idx;
  if (!handleToIndex(h, &idx)) return;
  if (g_tasks[idx].type != TASK_AFTER) return;
  freeSlot(idx);
  DEBUG_PRINTLN("removeAfter");
}

void schedulerLoop() {
  schedulerLoopAt(millis());
}

void schedulerLoopAt(uint32_t nowMs) {
  if (!g_inited) schedulerInit();

  // Iterate all slots (fixed small N; simplest & fast enough for AVR).
  for (uint8_t i = 0; i < SCHED_MAX_TASKS; i++) {
    uint8_t type = g_tasks[i].type;
    if (type == TASK_NONE) continue;

    SchedFn fn = g_tasks[i].fn;
    if (!fn) {
      // Corrupt slot -> free it
      freeSlot(i);
      continue;
    }

    if (type == TASK_AFTER) {
      if (timeDue(nowMs, g_tasks[i].t0, g_tasks[i].periodMs)) {
        // Run then free (memory reuse)
        void* ctx = g_tasks[i].ctx;
        freeSlot(i);
        fn(ctx);
      }
      continue;
    }

    if (type == TASK_EVERY) {
      uint32_t interval = g_tasks[i].periodMs;
      if (timeDue(nowMs, g_tasks[i].t0, interval)) {
        // Move lastRun forward to reduce drift.
        // If we fell behind badly, we "catch up" by stepping in chunks.
        uint32_t last = g_tasks[i].t0;
        uint32_t elapsed = (uint32_t)(nowMs - last);
        uint32_t steps = elapsed / interval;
        if (steps == 0) steps = 1;
        g_tasks[i].t0 = last + steps * interval;

        fn(g_tasks[i].ctx);
      }
      continue;
    }
  }
}