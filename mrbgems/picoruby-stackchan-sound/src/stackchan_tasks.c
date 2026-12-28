#include "multicore_task.h"

#include "../engine/overlay/src/stackchan_voice_port.h"
#include "../include/stackchan_tasks.h"

static multicore_task_t ear, voice;
static bool (*hear)(void);
static void (*next_job)(void);

static int32_t
ear_step(void *context)
{
  (void)context;
  return hear() ? MULTICORE_TASK_UNTIL_WOKEN : MULTICORE_TASK_END;
}

bool
stackchan_tasks_start_ear(bool (*step)(void))
{
  static const multicore_task_config_t config = { .name = "ear", .step = ear_step, .core = 0, .priority = 1, .stack_bytes = 6144 };
  hear = step;
  return MULTICORE_task_start(&ear, &config) == 0;
}

bool
stackchan_tasks_wake_ear_from_isr(void)
{
  return MULTICORE_task_wake_from_isr(&ear);
}

int
stackchan_tasks_ear_stack_free(void)
{
  return MULTICORE_task_stack_free(&ear);
}

static int32_t
voice_step(void *context)
{
  (void)context;
  void (*job)(void) = __atomic_exchange_n(&next_job, NULL, __ATOMIC_ACQ_REL);
  if (job) job();
  return MULTICORE_TASK_UNTIL_WOKEN;
}

bool
stackchan_voice_port_run(void (*job)(void))
{
  static const multicore_task_config_t config = {
    .name = "voice", .step = voice_step, .core = 1, .priority = 2, .stack_bytes = 16384, .stack_in_psram = true,
  };
  if (MULTICORE_task_start(&voice, &config) != 0) return false;
  __atomic_store_n(&next_job, job, __ATOMIC_RELEASE);
  MULTICORE_task_wake(&voice);
  return true;
}
