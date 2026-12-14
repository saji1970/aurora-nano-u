/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Mouse mode for the Aurora temple touchpad: turns trackpad reports into
 * pointer movement, clicks and scroll, like a laptop touchpad.
 *
 *   one finger moving        -> cursor moves (relative, like a mouse)
 *   one-finger tap           -> left click
 *   tap, then touch and drag -> drag with the left button held
 *   two-finger tap           -> right click (Android: Back)
 *   two fingers moving       -> scroll; along the temple = vertical wheel,
 *                               across it = horizontal wheel
 *   long press, no movement  -> assistant
 *
 * Pure C with no kernel dependencies, so the same file is built into the
 * driver and into a host unit test (os/kernel/test). Positions and movement
 * are in controller counts (40 per mm on the Aurora pad), times in ms.
 */
#ifndef AURORA_TOUCH_POINTER_H
#define AURORA_TOUCH_POINTER_H

#ifdef __KERNEL__
#include <linux/types.h>
#else
#include <stdint.h>
#include <stdbool.h>
typedef int32_t s32;
typedef uint32_t u32;
#endif

struct aurora_pointer_cfg {
	u32 tap_max_ms;       /* default 200 */
	u32 drag_gap_ms;      /* tap-then-touch within this starts a drag, default 250 */
	u32 long_press_ms;    /* default 700 */
	s32 slop;             /* travel still counted as a tap, default 100 (2.5 mm) */
	s32 gain_256;         /* cursor pixels per count x 256, default 256 */
	s32 scroll_step;      /* two-finger travel per wheel click, default 240 (6 mm) */
};

struct aurora_pointer_state {
	struct aurora_pointer_cfg cfg;
	bool down;
	bool dragging;
	bool long_fired;
	bool scrolled;
	u32 t_down;
	u32 t_last_tap;       /* time of the last tap's lift, 0 = none */
	bool last_was_tap;
	int max_fingers;
	s32 travel;           /* |dx| + |dy| summed during this touch */
	s32 frac_x, frac_y;   /* sub-pixel remainders x 256 */
	s32 scroll_x, scroll_y;
	s32 last_x, last_y;   /* finger 1 absolute, for two-finger scroll */
};

/* What one report turns into; the driver sends it as input events. */
struct aurora_pointer_out {
	s32 dx, dy;           /* cursor movement, pixels */
	s32 wheel, hwheel;    /* scroll clicks */
	int left;             /* 0 no change, 1 press, -1 release, 2 click (press + release) */
	bool right_click;
	bool assist;
};

void aurora_pointer_init(struct aurora_pointer_state *st, const struct aurora_pointer_cfg *cfg);

/*
 * Feed one report. fingers = 0 means all fingers lifted. rel_x/rel_y is the
 * movement the controller reports since its last report; x/y is finger 1's
 * absolute position (used for two-finger scroll).
 */
void aurora_pointer_feed(struct aurora_pointer_state *st, u32 t_ms, int fingers,
			 s32 x, s32 y, s32 rel_x, s32 rel_y, struct aurora_pointer_out *out);

#endif
