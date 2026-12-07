#include "panel-model.h"
#include "ili9341-driver.h"

int main(void)
{
    panel_t panel = {.cs = true};
    ili9341_bus_t bus = connect(&panel);
    display_t display;

    assert(ili9341_init(&bus, &display));
    assert(panel.format == 0x55 && panel.orientation == 0x48 && panel.light);
    assert(display.size.width == 240 && display.size.height == 320);

    const display_color_t colors[] = {0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF};
    assert(display.write(display.context, (display_rect_t){2, 4, 2, 2}, colors));
    assert(memcmp(panel.column, (uint8_t[]){0, 2, 0, 3}, 4) == 0);
    assert(memcmp(panel.row, (uint8_t[]){0, 4, 0, 5}, 4) == 0);
    assert(panel.pixel_bytes == 8);
    assert(memcmp(panel.bytes, (uint8_t[]){0xF8, 0, 7, 0xE0, 0, 0x1F, 0xFF, 0xFF}, 8) == 0);

    panel.pixel_bytes = 0;
    assert(display.fill(display.context, (display_rect_t){0, 255, 65, 1}, 0x0000FF));
    assert(panel.pixel_bytes == 130);
    assert(memcmp(panel.row, (uint8_t[]){0, 255, 0, 255}, 4) == 0);
    for (size_t i = 0; i < panel.pixel_bytes; i += 2)
        assert(panel.bytes[i] == 0 && panel.bytes[i + 1] == 0x1F);

    size_t transactions = panel.transactions;
    assert(!display.fill(display.context, (display_rect_t){239, 0, 2, 1}, 0));
    assert(!display.write(display.context, (display_rect_t){0, 0, 1, 1}, NULL));
    assert(panel.transactions == transactions && panel.cs);
}
