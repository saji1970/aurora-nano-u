"""Where things sit in the slim arms (mm). u runs back from the hinge, y down from the inside of the top wall."""
BOARD_U, BOARD_Y = 9.0, 0.3        # the main board in the left arm
WALL_GAP = 0.3                     # air between the tallest part and the outer wall

EAR_TIP_H = 14.0                   # the frame has 8.0 today: too low, the ear battery pokes out at the back (see README)

# name: (u, y, length, height, depth from, depth to); depth 1.2 is the lid, 7.0 the 1.0 mm touch wall
RIGHT = {
    "touchpad, sensing area": (9.0, 5.3, 55.0, 12.0, 6.65, 6.95),
    "battery cell, 280 mAh": (9.0, 0.8, 42.0, 16.0, 1.4, 6.4),
    "speaker": (52.0, 1.5, 11.0, 15.0, 2.0, 5.0),
    "touchpad, controller end": (64.0, 5.3, 16.0, 12.0, 5.3, 6.95),
}
