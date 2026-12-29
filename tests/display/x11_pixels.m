/* Shows the pixels in the file argv[1] (WIDTH x HEIGHT, premultiplied BGRA)
 * in a window with the style argv[2], then those of argv[3], of which only
 * the part argv[4..7] is presented (x11_pixels.py). */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int bitten_display_set_style(uint32_t window, uint32_t flags, int32_t level);
int bitten_display_present(uint32_t window, const void *pixels, size_t w, size_t h, size_t row_bytes, uint32_t info, double x, double y,
                           const char *title);
int bitten_display_present_rect(uint32_t window, const void *pixels, size_t w, size_t h, size_t row_bytes, uint32_t info, double x, double y,
                                const char *title, size_t rx, size_t ry, size_t rw, size_t rh);
enum { WIDTH = 101, HEIGHT = 60, BGRA = 2 | 2 << 12 };

static void load(const char *path, unsigned char *to) {
    FILE *f = fopen(path, "rb");
    if (!f || fread(to, 4, WIDTH * HEIGHT, f) != WIDTH * HEIGHT) exit(2);
    fclose(f);
}

int main(int argc, char **argv) {
    static unsigned char pixels[WIDTH * HEIGHT * 4];
    if (argc != 8) return 2;
    load(argv[1], pixels);
    bitten_display_set_style(1, (uint32_t)atoi(argv[2]), 101);
    if (bitten_display_present(1, pixels, WIDTH, HEIGHT, WIDTH * 4, BGRA, 40, 50, "")) return 3;
    printf("whole\n");
    fflush(stdout);
    getchar();
    load(argv[3], pixels);
    if (bitten_display_present_rect(1, pixels, WIDTH, HEIGHT, WIDTH * 4, BGRA, 40, 50, "", (size_t)atoi(argv[4]), (size_t)atoi(argv[5]),
                                    (size_t)atoi(argv[6]), (size_t)atoi(argv[7]))) return 4;
    printf("part\n");
    fflush(stdout);
    getchar();
    return 0;
}
