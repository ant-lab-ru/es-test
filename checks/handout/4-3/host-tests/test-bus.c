#include "panel-model.h"
#include "ili9341-driver/ili9341-driver.h"

int main(void)
{
    panel_t panel = {.cs = true, .orientation = 0x08};
    ili9341_bus_t bus = connect(&panel);
    ili9341_driver_t driver;
    ili9341_init(&driver, &bus);
    bus.context = NULL; // Драйвер пользуется своей копией таблицы.

    assert(ili9341_probe(&driver) && panel.orientation == 0x08 && panel.cs);
    panel.ignore_a8 = true;
    assert(!ili9341_probe(&driver) && panel.orientation == 0x08 && panel.cs);
    panel.ignore_a8 = false;
    uint16_t id = 0;
    assert(ili9341_read_id(&driver, &id) && id == 0x9341);
    panel.short_read = true;
    assert(!ili9341_read_id(&driver, &id) && id == 0x9341 && panel.cs);
    panel.short_read = false;
    panel.short_write = true;
    assert(!ili9341_probe(&driver) && panel.cs);
    assert(!ili9341_write_command(&driver, MADCTL, (const uint8_t[]){0x48}, 1) && panel.cs);

    ili9341_reset(&driver);
    ili9341_set_backlight(&driver, true);
    assert(panel.reset && panel.light);
}
