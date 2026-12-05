// XS-1's microSD socket, for the no-OS-FatFS-SD-SDIO-SPI-RPi-Pico library:
// SPI0 on GP16 (MISO), GP17 (CS), GP18 (SCK), GP19 (MOSI), as
// ../../wiring.svg.  No card-detect pin: a card is found by mounting it.

#include "hw_config.h"

static spi_t spi = {
    .hw_inst = spi0,
    .miso_gpio = 16,
    .mosi_gpio = 19,
    .sck_gpio = 18,
    .baud_rate = 12500 * 1000,      // 12.5 MHz: safe on wires and perfboard
};

static sd_spi_if_t spi_if = {
    .spi = &spi,
    .ss_gpio = 17,
};

static sd_card_t sd_card = {
    .type = SD_IF_SPI,
    .spi_if_p = &spi_if,
    .use_card_detect = false,
};

size_t sd_get_num(void) { return 1; }

sd_card_t *sd_get_by_num(size_t num) {
    return num == 0 ? &sd_card : NULL;
}
