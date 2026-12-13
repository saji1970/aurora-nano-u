// Host unit test for the temple-touchpad gesture recogniser:  make -C os/kernel/test
#include <stdio.h>
#include <string.h>
#include "../drivers/input/misc/aurora_touch_gesture.h"

static int fails;
#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); fails++; } else printf("ok   %s\n", msg); } while (0)

/* Plays a touch: list of (t, fingers, x) and collects gestures. */
static int play(const int (*ev)[3], int n, enum aurora_gesture *got)
{
	struct aurora_gesture_state st;
	enum aurora_gesture buf[4];
	int total = 0;

	aurora_gesture_init(&st, NULL);
	for (int i = 0; i < n; i++) {
		int k = aurora_gesture_feed(&st, ev[i][0], ev[i][1], ev[i][2], buf);
		for (int j = 0; j < k; j++) got[total++] = buf[j];
	}
	return total;
}

int main(void)
{
	enum aurora_gesture g[16];
	int n;

	const int tap[][3] = { {0, 1, 20000}, {60, 1, 20400}, {120, 0, 20400} };
	n = play(tap, 3, g);
	EXPECT(n == 1 && g[0] == AG_SELECT, "short tap selects");

	const int flick[][3] = { {0, 1, 10000}, {40, 1, 14000}, {80, 0, 16000} };
	n = play(flick, 3, g);
	EXPECT(n == 1 && g[0] == AG_NEXT, "short flick backwards = next");

	const int scroll[][3] = { {0, 1, 40000}, {50, 1, 35000}, {100, 1, 30000}, {150, 1, 20000}, {200, 1, 12000}, {250, 0, 12000} };
	n = play(scroll, 6, g);
	EXPECT(n == 3 && g[0] == AG_PREV && g[1] == AG_PREV && g[2] == AG_PREV, "28 mm swipe forward = 3 scroll steps back");

	const int hold[][3] = { {0, 1, 20000}, {300, 1, 20500}, {650, 1, 21000}, {900, 1, 21000}, {1200, 0, 21000} };
	n = play(hold, 5, g);
	EXPECT(n == 1 && g[0] == AG_ASSIST, "long press opens the assistant, once");

	const int two[][3] = { {0, 1, 20000}, {30, 2, 20000}, {200, 0, 20000} };
	n = play(two, 3, g);
	EXPECT(n == 1 && g[0] == AG_BACK, "two-finger tap = back");

	const int rest[][3] = { {0, 1, 20000}, {400, 1, 20200}, {500, 0, 20200} };
	n = play(rest, 3, g);
	EXPECT(n == 0, "resting finger lifted at 500 ms does nothing");

	printf(fails ? "%d FAILED\n" : "all passed\n", fails);
	return fails != 0;
}
