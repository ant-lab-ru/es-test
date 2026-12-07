#include "panel-model.h"
#include "ili9341-driver/ili9341-driver.h"

int main(void)
{
    panel_t panel = {.cs = true};
    const ili9341_bus_t bus = connect(&panel);
    ili9341_driver_t driver;
    ili9341_init(&driver, &bus);

    assert(ili9341_start(&driver));
    assert(panel.format == 0x55 && panel.orientation == 0x48 && panel.light);

    const uint32_t colors[] = {0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF};
    assert(ili9341_write_pixels(&driver, 2, 4, 2, 2, colors));
    assert(memcmp(panel.column, (uint8_t[]){0, 2, 0, 3}, 4) == 0);
    assert(memcmp(panel.row, (uint8_t[]){0, 4, 0, 5}, 4) == 0);
    assert(panel.pixel_bytes == 8);
    assert(memcmp(panel.bytes, (uint8_t[]){0xF8, 0, 7, 0xE0, 0, 0x1F, 0xFF, 0xFF}, 8) == 0);

    panel.pixel_bytes = 0;
    uint32_t blue[65];
    for (size_t i = 0; i < sizeof blue / sizeof blue[0]; ++i)
        blue[i] = 0x0000FF;
    assert(ili9341_write_pixels(&driver, 0, 255, 65, 1, blue));
    assert(panel.pixel_bytes == 130);
    assert(memcmp(panel.row, (uint8_t[]){0, 255, 0, 255}, 4) == 0);
    for (size_t i = 0; i < panel.pixel_bytes; i += 2)
        assert(panel.bytes[i] == 0 && panel.bytes[i + 1] == 0x1F);

    size_t transactions = panel.transactions;
    assert(!ili9341_write_pixels(&driver, 239, 0, 2, 1, blue));
    assert(!ili9341_write_pixels(&driver, 0, 0, 1, 1, NULL));
    assert(panel.transactions == transactions && panel.cs);
}
