#pragma once

#include "display.h"
#include <assert.h>

#define MOCK_W 32
#define MOCK_H 31

typedef struct {
    display_color_t pixels[MOCK_H][MOCK_W];
    size_t writes;
    bool fail;
} canvas_t;

#ifndef COURSE_WRITE_ONLY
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

#endif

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
    return (display_t){.context = canvas, .size = {MOCK_W, MOCK_H}, .write = write,
#ifndef COURSE_WRITE_ONLY
                       .fill = fill,
#endif
    };
}
