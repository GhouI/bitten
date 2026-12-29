#include "darwin.h"
int vk_overlay(void), vk_thrown(void);
void vk_analyze(void);
int usleep(unsigned);
int main(void) {
    int r = vk_overlay();
    if (r) printf("overlay: %d\n", r);
    CHECK(!r);
    vk_analyze();
    for (int i = 0; i < 500 && vk_thrown() < 0; i++) usleep(10000);
    CHECK(vk_thrown() == 1);
    puts("visionkit ok");
    return 0;
}
