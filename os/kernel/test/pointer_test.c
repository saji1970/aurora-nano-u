// Host unit tests for mouse mode and the IQS7211E sensor set-up:  make -C os/kernel/test
#include <stdio.h>
#include <string.h>
#include "../drivers/input/misc/aurora_touch_pointer.h"
#include "../drivers/input/misc/aurora_iqs7211e.h"

static int fails;
#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); fails++; } else printf("ok   %s\n", msg); } while (0)

/* One report: t, fingers, x, y, rel_x, rel_y */
struct ev { int t, f, x, y, rx, ry; };

struct sum { int dx, dy, wheel, hwheel, clicks, presses, releases, right, assist; };

static struct sum play(const struct ev *e, int n)
{
	struct aurora_pointer_state st;
	struct aurora_pointer_out o;
	struct sum s = { 0 };

	aurora_pointer_init(&st, NULL);
	for (int i = 0; i < n; i++) {
		aurora_pointer_feed(&st, e[i].t, e[i].f, e[i].x, e[i].y, e[i].rx, e[i].ry, &o);
		s.dx += o.dx; s.dy += o.dy; s.wheel += o.wheel; s.hwheel += o.hwheel;
		s.clicks += o.left == 2; s.presses += o.left == 1; s.releases += o.left == -1;
		s.right += o.right_click; s.assist += o.assist;
	}
	return s;
}

int main(void)
{
	struct sum s;

	const struct ev move[] = { {0, 1, 500, 180, 0, 0}, {10, 1, 540, 180, 40, 0}, {20, 1, 600, 170, 60, -10},
				   {30, 1, 700, 160, 100, -10}, {40, 0, 0, 0, 0, 0} };
	s = play(move, 5);
	EXPECT(s.dx == 200 && s.dy == -20 && s.clicks == 0, "one-finger slide moves the cursor, no click");

	const struct ev tap[] = { {0, 1, 800, 180, 0, 0}, {60, 1, 805, 181, 5, 1}, {120, 0, 0, 0, 0, 0} };
	s = play(tap, 3);
	EXPECT(s.clicks == 1 && s.dx == 5, "short tap = left click");

	const struct ev slow[] = { {0, 1, 800, 180, 0, 0}, {300, 1, 800, 180, 0, 0}, {400, 0, 0, 0, 0, 0} };
	s = play(slow, 3);
	EXPECT(s.clicks == 0 && s.assist == 0, "resting finger lifted at 400 ms does nothing");

	const struct ev hold[] = { {0, 1, 800, 180, 0, 0}, {400, 1, 802, 180, 2, 0}, {750, 1, 802, 180, 0, 0},
				   {900, 1, 802, 180, 0, 0}, {1000, 0, 0, 0, 0, 0} };
	s = play(hold, 5);
	EXPECT(s.assist == 1 && s.clicks == 0, "long press = assistant, once, no click");

	const struct ev two[] = { {0, 1, 800, 180, 0, 0}, {30, 2, 800, 180, 0, 0}, {200, 0, 0, 0, 0, 0} };
	s = play(two, 3);
	EXPECT(s.right == 1 && s.clicks == 0, "two-finger tap = right click (Back)");

	const struct ev scroll[] = { {0, 2, 400, 180, 0, 0}, {20, 2, 600, 180, 200, 0}, {40, 2, 900, 185, 300, 5},
				     {60, 2, 1000, 185, 100, 0}, {80, 0, 0, 0, 0, 0} };
	s = play(scroll, 5);
	EXPECT(s.wheel == -2 && s.dx == 0 && s.right == 0, "two-finger slide of 15 mm = 2 wheel clicks, no cursor");

	const struct ev drag[] = { {0, 1, 800, 180, 0, 0}, {80, 1, 800, 180, 0, 0}, {120, 0, 0, 0, 0, 0},
				   {250, 1, 800, 180, 0, 0}, {300, 1, 900, 180, 100, 0}, {350, 1, 1000, 180, 100, 0},
				   {400, 0, 0, 0, 0, 0} };
	s = play(drag, 7);
	EXPECT(s.clicks == 1 && s.presses == 1 && s.releases == 1 && s.dx == 200, "tap then touch-and-slide = drag");

	/* IQS7211E set-up for the Aurora pad */
	{
		static const u8 rx[] = AURORA_TP_RX_MAP, tx[] = AURORA_TP_TX_MAP;
		u8 map[IQS7211E_NUM_PINS], cyc[IQS7211E_NUM_CYCLES][3];
		int used = iqs7211e_build_cycles(rx, AURORA_TP_NUM_RX, tx, AURORA_TP_NUM_TX, map, cyc);
		int seen[64] = { 0 }, ok = 1;

		EXPECT(used == 18, "3 Rx x 9 Tx fits in 18 of 21 cycles");
		for (int k = 0; k < IQS7211E_NUM_CYCLES; k++) {
			if (cyc[k][0] != 0x05)
				ok = 0;
			for (int sl = 1; sl <= 2; sl++)
				if (cyc[k][sl] != 0xFF)
					seen[cyc[k][sl]]++;
			/* a cycle never mixes two Tx columns */
			if (cyc[k][1] != 0xFF && cyc[k][2] != 0xFF && cyc[k][1] / 3 != cyc[k][2] / 3)
				ok = 0;
		}
		for (int c = 0; c < 27; c++)
			if (seen[c] != 1)
				ok = 0;
		EXPECT(ok, "every channel measured exactly once, one Tx per cycle");
		EXPECT(map[0] == 2 && map[2] == 4 && map[3] == 5 && map[11] == 1 && map[12] == 0,
		       "Rx/Tx map = RX2 RX3 RX4 | TX5..TX12 TX1");
		EXPECT(cyc[0][1] == 0 && cyc[0][2] == 2 && cyc[1][1] == 1 && cyc[1][2] == 0xFF,
		       "column 1: rows 1 and 3 in cycle 0, row 2 in cycle 1");
		const u8 bad_rx[] = { 0, 1, 2, 3, 4 }, bad_tx[] = { 5, 6, 7, 8, 9, 10, 11, 12 };
		EXPECT(iqs7211e_build_cycles(bad_rx, 5, bad_tx, 8, map, cyc) < 0, "a grid needing 32 cycles is refused");
	}

	printf(fails ? "%d FAILED\n" : "all passed\n", fails);
	return fails != 0;
}
