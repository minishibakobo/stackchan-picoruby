#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"

#include "../../include/stackchan_desk.h"

static StaticSemaphore_t memory;
static SemaphoreHandle_t lock;

__attribute__((constructor)) static void
make_lock(void)
{
  lock = xSemaphoreCreateMutexStatic(&memory);
}

void
stackchan_desk_port_lock(void)
{
  xSemaphoreTake(lock, portMAX_DELAY);
}

void
stackchan_desk_port_unlock(void)
{
  xSemaphoreGive(lock);
}
