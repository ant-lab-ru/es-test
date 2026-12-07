#pragma once

#include "ili9341-bus.h"
#include <assert.h>
#include <string.h>

#define MADCTL 0x36
#define COLMOD 0x3A
#define CASET 0x2A
#define PASET 0x2B
#define RAMWR 0x2C
#define RDDMADCTL 0x0B
#define RDID4 0xD3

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
    case MADCTL:
        assert(count == 1);
        if (!panel->ignore_a8 || *data != 0xA8)
            panel->orientation = *data;
        break;
    case COLMOD:
        assert(count == 1);
        panel->format = *data;
        break;
    case CASET:
        assert(count == sizeof panel->column);
        memcpy(panel->column, data, count);
        break;
    case PASET:
        assert(count == sizeof panel->row);
        memcpy(panel->row, data, count);
        break;
    case RAMWR:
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
    if (panel->command == RDDMADCTL) {
        assert(count == 1);
        *buffer = panel->orientation;
    } else {
        const uint8_t id[] = {0, 0, 0x93, 0x41};
        assert(panel->command == RDID4 && count == sizeof id);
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
