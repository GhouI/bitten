/* A window for x11_moves.py: each line read is a place to move it to, or
 * "follow" to take the next one the display tells of, as AppKit does. */
#include <stdio.h>
#include <string.h>
#include <unistd.h>
struct event {
    uint32_t type, window;
    double x, y, dx, dy;
    uint32_t button, modifiers, key_code;
    int32_t width, height;
    char characters[16];
};
int bitten_display_present(uint32_t window, const void *pixels, size_t w, size_t h, size_t row_bytes, uint32_t info, double x, double y,
                           const char *title);
void bitten_display_move(uint32_t window, double x, double y);
int bitten_display_next_event(void *event);
enum { WIDTH = 60, HEIGHT = 40, BGRA = 2 | 2 << 12, MOVED = 10 };

int main(void) {
    static unsigned char pixels[WIDTH * HEIGHT * 4];
    memset(pixels, 255, sizeof pixels);
    if (bitten_display_present(1, pixels, WIDTH, HEIGHT, WIDTH * 4, BGRA, 40, 50, "moves")) return 3;
    puts("shown");
    fflush(stdout);
    char line[64];
    while (fgets(line, sizeof line, stdin)) {
        int x = 0, y = 0;
        if (sscanf(line, "%d %d", &x, &y) == 2) bitten_display_move(1, x, y);
        else
            for (union { struct event e; char room[1024]; } u;; usleep(1000))
                if (bitten_display_next_event(&u) && u.e.type == MOVED) {
                    bitten_display_move(1, x = (int)u.e.x, y = (int)u.e.y);
                    break;
                }
        printf("%d %d\n", x, y);
        fflush(stdout);
    }
    return 0;
}
