D = ../drivers/input/misc
test: gesture_test pointer_test
	./gesture_test
	./pointer_test
gesture_test: gesture_test.c $(D)/aurora_touch_gesture.c $(D)/aurora_touch_gesture.h
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $@ gesture_test.c $(D)/aurora_touch_gesture.c
pointer_test: pointer_test.c $(D)/aurora_touch_pointer.c $(D)/aurora_touch_pointer.h $(D)/aurora_iqs7211e.h
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $@ pointer_test.c $(D)/aurora_touch_pointer.c
clean:
	rm -f gesture_test pointer_test
.PHONY: test clean
