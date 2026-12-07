#include "canvas-model.h"
#include "display-text.h"

int main(void)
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
