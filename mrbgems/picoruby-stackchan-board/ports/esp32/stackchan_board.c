#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "host/ble_gap.h"

#include "../../include/stackchan_board.h"

int
stackchan_board_stack_free(void)
{
  return (int)uxTaskGetStackHighWaterMark(NULL);
}

bool
stackchan_board_drop_central(void)
{
  struct ble_gap_conn_desc link;
  for (uint16_t handle = 0; handle <= BLE_HCI_LE_CONN_HANDLE_MAX; handle++) {
    if (ble_gap_conn_find(handle, &link) == 0 && link.role == BLE_GAP_ROLE_SLAVE) {
      return ble_gap_terminate(handle, BLE_ERR_REM_USER_CONN_TERM) == 0;
    }
  }
  return false;
}
