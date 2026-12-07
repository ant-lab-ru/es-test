#include "canvas-model.h"
#include "display-geometry.h"

int main(void)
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
