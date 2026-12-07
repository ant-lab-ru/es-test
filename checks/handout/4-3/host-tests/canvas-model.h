#pragma once

#include "display/display.h"
#include <assert.h>

#define MOCK_W 32
#define MOCK_H 31

typedef struct {
    display_color_t pixels[MOCK_H][MOCK_W];
    size_t writes;
    bool fail;
} canvas_t;

static bool write(void *context, uint16_t x, uint16_t y, uint16_t width, uint16_t height,
                  const display_color_t *pixels)
{
    display_rect_t rect = {x, y, width, height};
    canvas_t *canvas = context;
    assert(display_contains((display_size_t){MOCK_W, MOCK_H}, rect));
    if (canvas->fail)
        return false;
    ++canvas->writes;
    for (size_t row = y; row < (size_t)y + height; ++row)
        for (size_t col = x; col < (size_t)x + width; ++col)
            canvas->pixels[row][col] = *pixels++;
    return true;
}

static display_t screen(canvas_t *canvas)
{
    return (display_t){canvas, {MOCK_W, MOCK_H}, write};
}
