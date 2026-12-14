// SPDX-License-Identifier: GPL-2.0
#include "aurora_touch_pointer.h"

static s32 pabs(s32 v) { return v < 0 ? -v : v; }

void aurora_pointer_init(struct aurora_pointer_state *st, const struct aurora_pointer_cfg *cfg)
{
	struct aurora_pointer_cfg def = {
		.tap_max_ms = 200, .drag_gap_ms = 250, .long_press_ms = 700,
		.slop = 100, .gain_256 = 256, .scroll_step = 240,
	};
	struct aurora_pointer_state zero = { 0 };

	*st = zero;
	st->cfg = cfg ? *cfg : def;
}

/* Scale controller counts to pixels, keeping the remainder for next time. */
static s32 scale(s32 counts, s32 gain_256, s32 *frac)
{
	s32 v = counts * gain_256 + *frac;
	s32 px = v / 256;

	*frac = v - px * 256;
	return px;
}

void aurora_pointer_feed(struct aurora_pointer_state *st, u32 t, int fingers,
			 s32 x, s32 y, s32 rel_x, s32 rel_y, struct aurora_pointer_out *out)
{
	struct aurora_pointer_out zero = { 0 };

	*out = zero;

	if (fingers > 0 && !st->down) {                         /* touch down */
		st->down = true;
		st->long_fired = false;
		st->scrolled = false;
		st->t_down = t;
		st->max_fingers = fingers;
		st->travel = 0;
		st->frac_x = st->frac_y = 0;
		st->scroll_x = st->scroll_y = 0;
		st->last_x = x;
		st->last_y = y;
		/* A touch right after a tap grabs the button: drag. */
		if (st->last_was_tap && t - st->t_last_tap <= st->cfg.drag_gap_ms && fingers == 1) {
			st->dragging = true;
			out->left = 1;
		}
		st->last_was_tap = false;
		return;
	}

	if (fingers > 0) {                                      /* still touching */
		if (fingers > st->max_fingers)
			st->max_fingers = fingers;
		st->travel += pabs(rel_x) + pabs(rel_y);

		if (fingers >= 2) {
			/* Two fingers: scroll from finger 1's absolute movement. */
			st->scroll_x += x - st->last_x;
			st->scroll_y += y - st->last_y;
			st->last_x = x;
			st->last_y = y;
			while (pabs(st->scroll_x) >= st->cfg.scroll_step) {
				s32 s = st->scroll_x > 0 ? 1 : -1;

				out->wheel -= s;    /* finger towards the back = scroll down */
				st->scroll_x -= s * st->cfg.scroll_step;
				st->scrolled = true;
			}
			while (pabs(st->scroll_y) >= st->cfg.scroll_step) {
				s32 s = st->scroll_y > 0 ? 1 : -1;

				out->hwheel += s;
				st->scroll_y -= s * st->cfg.scroll_step;
				st->scrolled = true;
			}
			return;
		}
		st->last_x = x;
		st->last_y = y;
		if (st->max_fingers > 1)        /* one of two fingers lifted: wait for the other */
			return;
		if (!st->dragging && !st->long_fired && st->travel <= st->cfg.slop &&
		    t - st->t_down >= st->cfg.long_press_ms) {
			st->long_fired = true;
			out->assist = true;
			return;
		}
		if (st->long_fired)
			return;
		out->dx = scale(rel_x, st->cfg.gain_256, &st->frac_x);
		out->dy = scale(rel_y, st->cfg.gain_256, &st->frac_y);
		return;
	}

	if (!st->down)                                          /* lift with no touch */
		return;
	st->down = false;
	if (st->dragging) {
		st->dragging = false;
		out->left = -1;
		return;
	}
	if (st->long_fired || st->scrolled)
		return;
	if (st->max_fingers >= 2) {
		if (t - st->t_down <= 2 * st->cfg.tap_max_ms && st->travel <= 2 * st->cfg.slop)
			out->right_click = true;
		return;
	}
	if (t - st->t_down <= st->cfg.tap_max_ms && st->travel <= st->cfg.slop) {
		out->left = 2;
		st->last_was_tap = true;
		st->t_last_tap = t;
	}
}
