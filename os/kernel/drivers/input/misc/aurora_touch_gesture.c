// SPDX-License-Identifier: GPL-2.0
#include "aurora_touch_gesture.h"

static s32 iabs(s32 v) { return v < 0 ? -v : v; }

void aurora_gesture_init(struct aurora_gesture_state *st, const struct aurora_gesture_cfg *cfg)
{
	struct aurora_gesture_cfg def = { .tap_max_ms = 250, .long_press_ms = 600, .slop_um = 2500, .step_um = 9000 };
	struct aurora_gesture_state zero = { 0 };

	*st = zero;
	st->cfg = cfg ? *cfg : def;
}

int aurora_gesture_feed(struct aurora_gesture_state *st, u32 t, int fingers, s32 x, enum aurora_gesture *out)
{
	int n = 0;

	if (fingers > 0 && !st->down) {                 /* touch down */
		st->down = true;
		st->long_fired = false;
		st->t_down = t;
		st->x_down = st->x_anchor = x;
		st->steps = 0;
		st->max_fingers = fingers;
		st->max_travel = 0;
		return 0;
	}

	if (fingers > 0) {                              /* still touching */
		s32 d;

		if (fingers > st->max_fingers)
			st->max_fingers = fingers;
		if (iabs(x - st->x_down) > st->max_travel)
			st->max_travel = iabs(x - st->x_down);
		if (st->long_fired || st->max_fingers > 1)
			return 0;
		/* Scroll: one step per step_um of travel, so a long swipe moves through a list. */
		d = x - st->x_anchor;
		while (iabs(d) >= st->cfg.step_um && n < 4) {
			out[n++] = d > 0 ? AG_NEXT : AG_PREV;
			st->x_anchor += d > 0 ? st->cfg.step_um : -st->cfg.step_um;
			st->steps++;
			d = x - st->x_anchor;
		}
		if (!st->steps && st->max_travel <= st->cfg.slop_um && t - st->t_down >= st->cfg.long_press_ms) {
			st->long_fired = true;
			out[n++] = AG_ASSIST;
		}
		return n;
	}

	if (!st->down)                                  /* lift with no touch: ignore */
		return 0;
	st->down = false;
	if (st->long_fired || st->steps)
		return 0;
	if (st->max_fingers > 1 && t - st->t_down <= 2 * st->cfg.tap_max_ms)
		out[n++] = AG_BACK;
	else if (st->max_travel > st->cfg.slop_um && st->max_fingers == 1)
		/* A short flick that didn't reach a full step still counts as one. */
		out[n++] = (x - st->x_down) > 0 ? AG_NEXT : AG_PREV;
	else if (t - st->t_down <= st->cfg.tap_max_ms)
		out[n++] = AG_SELECT;
	return n;
}
