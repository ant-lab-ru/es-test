#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "ili9341-bus.h"
#if DISPLAY_STAGE >= 2
#include "ili9341-driver.h"
#endif
#if DISPLAY_STAGE >= 3
#include "display-geometry.h"
#endif
#if DISPLAY_STAGE >= 4
#include "display-text.h"
#endif

typedef struct {
    bool cs, dc, reset, light, short_read, short_write, ignore_a8;
    uint8_t command, orientation, format, column[4], row[4];
    uint8_t bytes[256];
    size_t pixel_bytes, transactions;
} panel_t;

static size_t tx(void *context, const uint8_t *data, size_t count)
{
    panel_t *panel = context;
    assert(!panel->cs);
    if (panel->short_write)
        return 0;
    if (!panel->dc) {
        assert(count == 1);
        panel->command = data[0];
        return count;
    }

    switch (panel->command) {
    case 0x36:
        assert(count == 1);
        if (!panel->ignore_a8 || *data != 0xA8)
            panel->orientation = *data;
        break;
    case 0x3A:
        assert(count == 1);
        panel->format = *data;
        break;
    case 0x2A:
        assert(count == sizeof panel->column);
        memcpy(panel->column, data, count);
        break;
    case 0x2B:
        assert(count == sizeof panel->row);
        memcpy(panel->row, data, count);
        break;
    case 0x2C:
        assert(panel->pixel_bytes + count <= sizeof panel->bytes);
        memcpy(panel->bytes + panel->pixel_bytes, data, count);
        panel->pixel_bytes += count;
        break;
    default:
        assert(!"unexpected parameter");
    }
    return count;
}

static size_t rx(void *context, uint8_t *buffer, size_t count)
{
    panel_t *panel = context;
    assert(!panel->cs && panel->dc);
    if (panel->short_read)
        return 0;
    if (panel->command == 0x0B) {
        assert(count == 1);
        *buffer = panel->orientation;
    } else {
        const uint8_t id[] = {0, 0, 0x93, 0x41};
        assert(panel->command == 0xD3 && count == sizeof id);
        memcpy(buffer, id, count);
    }
    return count;
}

static void cs(void *context, bool high)
{
    panel_t *panel = context;
    assert(panel->cs != high);
    panel->cs = high;
    if (!high)
        ++panel->transactions;
}

static void dc(void *context, bool high)
{
    ((panel_t *)context)->dc = high;
}

static void reset(void *context, bool high)
{
    panel_t *panel = context;
    panel->reset = high;
    if (!high)
        panel->orientation = 0;
}

static void light(void *context, bool on)
{
    ((panel_t *)context)->light = on;
}

static void delay(void *context, uint32_t ms)
{
    (void)context;
    assert(ms != 0);
}

static ili9341_bus_t connect(panel_t *panel)
{
    return (ili9341_bus_t){panel, tx, rx, cs, dc, reset, light, delay};
}

static void test_bus(void)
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
    assert(!ili9341_write_command(&bus, 0x36, (const uint8_t[]){0x48}, 1) && panel.cs);

    ili9341_reset(&bus);
    ili9341_set_backlight(&bus, true);
    assert(panel.reset && panel.light);
}

#if DISPLAY_STAGE >= 2
static void test_driver(void)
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
#endif

#if DISPLAY_STAGE >= 3
#define MOCK_W 32
#define MOCK_H 31

typedef struct {
    display_color_t pixels[MOCK_H][MOCK_W];
    size_t writes;
    bool fail;
} canvas_t;

static bool fill(void *context, display_rect_t rect, display_color_t color)
{
    canvas_t *canvas = context;
    assert(display_contains((display_size_t){MOCK_W, MOCK_H}, rect));
    if (canvas->fail)
        return false;
    ++canvas->writes;
    for (size_t y = rect.y; y < rect.y + rect.height; ++y)
        for (size_t x = rect.x; x < rect.x + rect.width; ++x)
            canvas->pixels[y][x] = color;
    return true;
}

static bool write(void *context, display_rect_t rect, const display_color_t *pixels)
{
    canvas_t *canvas = context;
    assert(display_contains((display_size_t){MOCK_W, MOCK_H}, rect));
    if (canvas->fail)
        return false;
    ++canvas->writes;
    for (size_t y = rect.y; y < rect.y + rect.height; ++y)
        for (size_t x = rect.x; x < rect.x + rect.width; ++x)
            canvas->pixels[y][x] = *pixels++;
    return true;
}

static display_t screen(canvas_t *canvas)
{
    return (display_t){canvas, {MOCK_W, MOCK_H}, write, fill};
}

static void test_geometry(void)
{
    canvas_t canvas = {0};
    display_t display = screen(&canvas);
    assert(disp_size(&display).width == MOCK_W);
    assert(disp_screen(&display, 7) && canvas.pixels[MOCK_H - 1][MOCK_W - 1] == 7);
    assert(disp_rect(&display, 1, 1, 4, 4, 8));
    assert(canvas.pixels[1][1] == 8 && canvas.pixels[2][4] == 8);
    assert(canvas.pixels[2][2] == 7);
    assert(disp_frect(&display, 2, 2, 2, 2, 9));
    assert(canvas.pixels[3][3] == 9 && canvas.pixels[2][2] == 9);
    assert(disp_line(&display, 0, 0, 3, 2, 4));
    assert(canvas.pixels[0][0] == 4 && canvas.pixels[1][1] == 4 &&
           canvas.pixels[1][2] == 4 && canvas.pixels[2][3] == 4);
    assert(disp_line(&display, 9, 8, 6, 9, 3));
    assert(canvas.pixels[8][9] == 3 && canvas.pixels[9][6] == 3);
    size_t writes = canvas.writes;
    assert(!disp_frect(&display, 1, 1, 0, 4, 0));
    assert(!disp_frect(&display, 31, 30, 2, 1, 0));
    assert(!disp_line(&display, 0, 0, 32, 4, 0));
    assert(canvas.writes == writes);
    canvas.fail = true;
    assert(!disp_px(&display, 0, 0, 1));
}
#endif

#if DISPLAY_STAGE >= 4
static void test_text(void)
{
    canvas_t canvas = {0};
    display_t display = screen(&canvas);
    assert(disp_text(&display, 0, 0, 4, 5, "2 2"));
    assert(canvas.writes == 3);
    bool foreground = false;
    for (size_t row = 0; row < DISPLAY_GLYPH_HEIGHT; ++row) {
        for (size_t col = 0; col < DISPLAY_GLYPH_WIDTH; ++col) {
            assert(canvas.pixels[row][col] == canvas.pixels[row][col + 2 * DISPLAY_GLYPH_WIDTH]);
            assert(canvas.pixels[row][col + DISPLAY_GLYPH_WIDTH] == 5);
            foreground |= canvas.pixels[row][col] == 4;
        }
    }
    assert(foreground);
    for (size_t col = 0; col < DISPLAY_GLYPH_WIDTH; ++col)
        assert(canvas.pixels[3][col] == ((0x38u & (1u << (6 - col))) ? 4u : 5u));
    assert(disp_text(&display, MOCK_W - DISPLAY_GLYPH_WIDTH,
                     MOCK_H - DISPLAY_GLYPH_HEIGHT, 3, 4, "2"));
    assert(!disp_text(&display, 0, 0, 4, 5, "2\t"));
    assert(!disp_text(&display, MOCK_W - DISPLAY_GLYPH_WIDTH + 1, 0, 4, 5, "2"));
    assert(!disp_text(&display, 0, 0, 4, 5, ""));
    assert(canvas.writes == 4);
}
#endif

int main(int argc, char **argv)
{
    assert(argc == 2);
    if (strcmp(argv[1], "bus") == 0)
        test_bus();
#if DISPLAY_STAGE >= 2
    else if (strcmp(argv[1], "pixels") == 0)
        test_driver();
#endif
#if DISPLAY_STAGE >= 3
    else if (strcmp(argv[1], "geometry") == 0)
        test_geometry();
#endif
#if DISPLAY_STAGE >= 4
    else if (strcmp(argv[1], "text") == 0)
        test_text();
#endif
    else
        return 1;
    printf("%s OK\n", argv[1]);
}
