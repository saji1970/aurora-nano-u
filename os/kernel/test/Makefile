test: gesture_test
	./gesture_test
gesture_test: gesture_test.c ../drivers/input/misc/aurora_touch_gesture.c ../drivers/input/misc/aurora_touch_gesture.h
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $@ gesture_test.c ../drivers/input/misc/aurora_touch_gesture.c
clean:
	rm -f gesture_test
.PHONY: test clean
