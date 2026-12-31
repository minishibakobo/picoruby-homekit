#include <picoruby-esp32.h>
#ifdef QEMU
#include <qemu_eth.h>
#else
#include <board_wifi.h>
#endif

void app_main(void)
{
#ifdef QEMU
    ESP_ERROR_CHECK(qemu_eth_init());
    ESP_ERROR_CHECK(qemu_eth_start(pdMS_TO_TICKS(30000)));
#else
    board_wifi_start(pdMS_TO_TICKS(30000));
#endif
    picoruby_esp32();
}
