/* TASK_DYLD_INFO: the image list crash reporters read, and dyld's header. */
#include "darwin.h"
extern unsigned mach_task_self_;
int task_info(unsigned, int, void *, unsigned *);
uint32_t _dyld_image_count(void);
const void *_dyld_get_image_header(uint32_t);
#pragma pack(push, 4)
struct dyld_info { uint64_t address, size; int format; };
#pragma pack(pop)
struct infos {
    uint32_t version, count;
    const struct { const uint32_t *header; const char *path; unsigned long modified; } *images;
    void *changed;
    unsigned char detached, initialized;
    const uint32_t *dyld;
};

int main(void) {
    struct dyld_info info = {0};
    unsigned count = sizeof info / 4;
    CHECK(!task_info(mach_task_self_, 17, &info, &count) && count == 5 && info.format == 1);
    const struct infos *all = (const struct infos *)info.address;
    CHECK(all->version >= 9 && all->count == _dyld_image_count() && all->initialized);
    CHECK(all->images[0].header == _dyld_get_image_header(0) && all->images[0].path[0]);
    CHECK(all->dyld && all->dyld[0] == 0xfeedfacf && all->dyld[3] == 7 && all->dyld[8] == 0x19 && !strcmp((const char *)&all->dyld[10], "__TEXT"));
    count = 4;
    CHECK(task_info(mach_task_self_, 17, &info, &count) == 4);
    puts("dyld info ok");
    return 0;
}
