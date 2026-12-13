/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Temple-touchpad gesture recogniser for Aurora glasses.
 *
 * Pure C with no kernel dependencies, so the same file is built into the
 * driver and into a host unit test (os/kernel/test). Positions are in
 * micrometres along the temple (front = 0), times in milliseconds.
 */
#ifndef AURORA_TOUCH_GESTURE_H
#define AURORA_TOUCH_GESTURE_H

#ifdef __KERNEL__
#include <linux/types.h>
#else
#include <stdint.h>
#include <stdbool.h>
typedef int32_t s32;
typedef uint32_t u32;
#endif

enum aurora_gesture {
	AG_NONE = 0,
	AG_NEXT,        /* swipe towards the back of the head, or one scroll step */
	AG_PREV,        /* swipe towards the front */
	AG_SELECT,      /* short tap */
	AG_BACK,        /* two-finger tap */
	AG_ASSIST,      /* long press: talk to Aurora */
};

struct aurora_gesture_cfg {
	u32 tap_max_ms;        /* default 250 */
	u32 long_press_ms;     /* default 600 */
	s32 slop_um;           /* movement still counted as stationary, default 2500 */
	s32 step_um;           /* finger travel per scroll step, default 9000 */
};

struct aurora_gesture_state {
	struct aurora_gesture_cfg cfg;
	bool down;
	bool long_fired;
	u32 t_down;
	s32 x_down;
	s32 x_anchor;          /* position of the last emitted scroll step */
	int steps;             /* scroll steps emitted during this touch */
	int max_fingers;
	s32 max_travel;
};

void aurora_gesture_init(struct aurora_gesture_state *st, const struct aurora_gesture_cfg *cfg);

/*
 * Feed one report from the touch controller. Writes up to 4 gestures to out[]
 * and returns how many. fingers = 0 means the finger(s) lifted.
 */
int aurora_gesture_feed(struct aurora_gesture_state *st, u32 t_ms, int fingers, s32 x_um,
			enum aurora_gesture *out);

#endif
