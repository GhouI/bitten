/* The blend modes that mix plain colours, by the formulas of the PDF format:
 * an opaque and a translucent source over an opaque backdrop. */
#include "cgpdf.h"

int main(void) {
    static const struct { int mode; CGFloat s[3]; int want[3]; } cases[] = {
        {3, {.8, .4, .2}, {82, 133, 173}},      /* overlay */
        {6, {.5, .25, .1}, {102, 204, 227}},    /* colour dodge */
        {7, {.9, .5, .25}, {28, 51, 51}},       /* colour burn */
        {8, {.8, .4, .2}, {89, 141, 180}},      /* soft light */
        {9, {.8, .4, .2}, {173, 122, 82}},      /* hard light */
        {10, {.8, .4, .2}, {153, 51, 153}},     /* difference */
        {11, {.8, .4, .2}, {173, 133, 173}},    /* exclusion */
        {12, {.8, .4, .2}, {205, 103, 52}},     /* hue */
        {13, {.5, .5, .5}, {128, 128, 128}},    /* saturation */
        {14, {.8, .4, .2}, {205, 103, 52}},     /* colour */
        {15, {.8, .4, .2}, {50, 152, 203}},     /* luminosity */
    };
    static const int below[3] = {51, 153, 204};
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++)
        for (int half = 0; half < 2; half++) {
            CGContextRef c = white(4, 4);
            CGContextSetRGBFillColor(c, .2, .6, .8, 1);
            CGContextFillRect(c, R(0, 0, 4, 4));
            CGContextSetBlendMode(c, cases[i].mode);
            CGContextSetRGBFillColor(c, cases[i].s[0], cases[i].s[1], cases[i].s[2], half ? .5 : 1);
            CGContextFillRect(c, R(0, 0, 4, 4));
            int w[3];
            for (int k = 0; k < 3; k++) w[k] = half ? (cases[i].want[k] + below[k]) / 2 : cases[i].want[k];
            if (!is(c, 4, 4, 1, 1, w[0], w[1], w[2])) printf("mode %d\n", cases[i].mode), exit(1);
            CHECK(CGBitmapContextGetData(c)[3] == 255);
            CGContextRelease(c);
        }
    puts("blend ok");
    return 0;
}
