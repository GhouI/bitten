/* CGEvents, shared by events.c (the objects) and eventtap.c (where they come
 * from and go to). */
#ifndef BITTEN_CGEVENT_H
#define BITTEN_CGEVENT_H
#include "cg.h"

enum {
    CG_LEFT_DOWN = 1, CG_LEFT_UP, CG_RIGHT_DOWN, CG_RIGHT_UP, CG_MOVED, CG_LEFT_DRAGGED, CG_RIGHT_DRAGGED,
    CG_KEY_DOWN = 10, CG_KEY_UP, CG_FLAGS_CHANGED, CG_SCROLL = 22, CG_OTHER_DOWN = 25, CG_OTHER_UP, CG_OTHER_DRAGGED,
};
enum {                                                /* CGEventField */
    CG_FIELD_CLICKS = 1, CG_FIELD_BUTTON = 3, CG_FIELD_KEYCODE = 9, CG_FIELD_LINES = 11, CG_FIELD_TARGET_PID = 40,
    CG_FIELD_SOURCE_PID = 41, CG_FIELD_CONTINUOUS = 88, CG_FIELD_WINDOW = 91, CG_FIELD_FIXED = 93, CG_FIELD_POINTS = 96,
};
struct cg_event {
    struct cf_object base;
    uint32_t type;
    uint64_t flags, timestamp;
    CGPoint location;                                 /* on the screen, from its top left */
    int64_t integers[256];
    double doubles[256];
    uint16_t text[20];
    uint32_t text_length;
};
struct cg_event *cg_event_new(void);
void cg_event_set(struct cg_event *e, uint32_t field, int64_t v);

/* What has been typed and clicked so far, as event sources report it. */
struct cg_input {
    CGPoint pointer;
    uint64_t flags;
    uint32_t buttons;                                 /* bit 0 left, 1 right, 2 the middle one */
    bool keys[128];
    uint32_t counts[32], total;
    double times[32], last;                           /* seconds, of the clock below */
};
struct cg_input cg_input_state(void);
double cg_input_clock(void);
#endif
