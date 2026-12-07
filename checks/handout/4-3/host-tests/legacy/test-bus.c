#include "panel-model.h"

int main(void)
{
    panel_t panel = {.cs = true, .orientation = 0x08};
    ili9341_bus_t bus = connect(&panel);

    assert(ili9341_probe(&bus) && panel.orientation == 0x08 && panel.cs);
    panel.ignore_a8 = true;
    assert(!ili9341_probe(&bus) && panel.orientation == 0x08 && panel.cs);
    panel.ignore_a8 = false;
    uint16_t id = 0;
    assert(ili9341_read_id(&bus, &id) && id == 0x9341);
    panel.short_read = true;
    assert(!ili9341_read_id(&bus, &id) && id == 0x9341 && panel.cs);
    panel.short_read = false;
    panel.short_write = true;
    assert(!ili9341_probe(&bus) && panel.cs);
    assert(!ili9341_write_command(&bus, MADCTL, (const uint8_t[]){0x48}, 1) && panel.cs);

    ili9341_reset(&bus);
    ili9341_set_backlight(&bus, true);
    assert(panel.reset && panel.light);
}
