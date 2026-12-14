# Aurora temple touchpad -> USB mouse, on a Raspberry Pi Pico (CircuitPython).
#
# Bench bridge for the proof of concept: the Pico reads the touchpad flex's
# IQS7211E over I2C and shows up as an ordinary USB mouse, so it works on the
# QCS8550 dev kit (Android or Linux), a phone over USB-C OTG, or a PC, with no
# kernel driver. The same chip set-up and gestures as the Aurora OS driver
# (os/kernel/drivers/input/misc/aurora_temple_touch.c), ported to Python.
#
# Set-up:
#   1. Install CircuitPython 9 on the Pico (circuitpython.org/board/raspberry_pi_pico).
#   2. Copy adafruit_hid/ from the CircuitPython library bundle into CIRCUITPY/lib/.
#   3. Copy this file to CIRCUITPY/code.py.
# Wiring (touchpad J1 -> Pico):
#   J1.1 GND -> GND (pin 38)      J1.2 VDD -> 3V3(OUT) (pin 36)
#   J1.3 SDA -> GP4 (pin 6)       J1.4 SCL -> GP5 (pin 7)
#   J1.5 RDY -> GP6 (pin 9)       J1.6 GND -> any GND
# The flex has its own 4.7 k pull-ups on SDA, SCL and RDY.
#
# Gestures: slide = move, tap = click, tap then slide = drag, two-finger
# tap = right click, two-finger slide = scroll, long press = right click.

import time
import board
import busio
import digitalio
import usb_hid
from adafruit_hid.mouse import Mouse

ADDR = 0x56
PROD_NUM = 1112
RX = (2, 3, 4)                                # keep in step with design.py and aurora_iqs7211e.h
TX = (5, 6, 7, 8, 9, 10, 11, 12, 1)
X_RES, Y_RES = 2200, 360                      # 40 counts per mm
SPEED = 1.0                                   # cursor pixels per count
SWAP_XY, INVERT_X, INVERT_Y = False, False, False

TAP_MS, DRAG_GAP_MS, LONG_MS = 200, 250, 700
SLOP, SCROLL_STEP = 100, 240

i2c = busio.I2C(board.GP5, board.GP4, frequency=400_000)
rdy = digitalio.DigitalInOut(board.GP6)
rdy.direction = digitalio.Direction.INPUT
mouse = Mouse(usb_hid.devices)


def ms():
    return time.monotonic_ns() // 1_000_000


def wait_rdy(timeout_ms=200):
    end = ms() + timeout_ms
    while rdy.value and ms() < end:           # RDY low = window open
        pass


def read(reg, n_words):
    buf = bytearray(2 * n_words)
    for _ in range(5):
        wait_rdy()
        while not i2c.try_lock():
            pass
        try:
            i2c.writeto_then_readfrom(ADDR, bytes([reg]), buf)
        finally:
            i2c.unlock()
        if buf[0] != 0xEE or buf[1] != 0xEE:
            break
    return [buf[2 * i] | buf[2 * i + 1] << 8 for i in range(n_words)]


def write(reg, data):
    wait_rdy()
    while not i2c.try_lock():
        pass
    try:
        i2c.writeto(ADDR, bytes([reg]) + bytes(data))
    finally:
        i2c.unlock()


def words(*vals):
    out = bytearray()
    for v in vals:
        out += bytes([v & 0xFF, v >> 8])
    return out


def build_cycles():
    """Rx/Tx map and cycle allocation; same rules as iqs7211e_build_cycles()."""
    pin_map = bytearray(13)
    for i, p in enumerate(RX + TX):
        pin_map[i] = p
    cyc = [[0x05, 0xFF, 0xFF] for _ in range(21)]
    start = 0
    for i in range(len(TX)):
        stop = start
        for j, r in enumerate(RX):
            slot = 1 if r < 4 else 2
            k = start
            while cyc[k][slot] != 0xFF:
                k += 1
            cyc[k][slot] = i * len(RX) + j
            stop = max(stop, k)
        start = stop + 1
    flat = bytearray(b for c in cyc for b in c)
    return pin_map, flat[:30], flat[30:]


def reset_and_setup():
    # RDY is also the chip's reset input: hold it low, then let go.
    rdy.switch_to_output(value=False)
    time.sleep(0.15)
    rdy.switch_to_input()
    time.sleep(0.01)
    prod = read(0x00, 1)[0]
    if prod != PROD_NUM:
        raise RuntimeError("no IQS7211E at 0x56 (product number %d); check wiring" % prod)
    cfg = read(0x34, 1)[0] & ~(0x0010 | 0x0040 | 0x7F00)
    write(0x33, words(0x0080, cfg))                       # ack reset, events off while configuring
    tp = read(0x41, 1)[0]
    write(0x41, words((len(RX) << 8) | (tp & 0xFF), (2 << 8) | len(TX), X_RES, Y_RES))
    pin_map, cyc_a, cyc_b = build_cycles()
    write(0x56, pin_map)
    write(0x5D, cyc_a)
    write(0x6C, cyc_b)
    write(0x4B, words(0))                                  # on-chip gestures off
    write(0x33, words(0x0020, cfg | 0x0100 | 0x0400 | 0x0800))  # re-calibrate; event mode
    print("IQS7211E ready")


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


reset_and_setup()

down = dragging = long_fired = scrolled = last_was_tap = False
t_down = t_last_tap = 0
max_fingers = travel = 0
frac_x = frac_y = 0.0
scroll_x = scroll_y = 0
last_x = last_y = 0

while True:
    if rdy.value:                                          # nothing new
        continue
    r = read(0x0A, 14)
    if r[5] & 0x0080:                                      # chip reset itself
        reset_and_setup()
        continue
    rx, ry = s16(r[0]), s16(r[1])
    x, y = r[6], r[7]
    fingers = (r[8] != 0) + (r[12] != 0)
    if x == 0xFFFF:
        x = y = 0
    if SWAP_XY:
        x, y, rx, ry = y, x, ry, rx
    if INVERT_X:
        x, rx = X_RES - x, -rx
    if INVERT_Y:
        y, ry = Y_RES - y, -ry
    now = ms()

    if fingers and not down:                               # touch down
        down, long_fired, scrolled = True, False, False
        t_down, max_fingers, travel = now, fingers, 0
        frac_x = frac_y = 0.0
        scroll_x = scroll_y = 0
        last_x, last_y = x, y
        if last_was_tap and now - t_last_tap <= DRAG_GAP_MS and fingers == 1:
            dragging = True
            mouse.press(Mouse.LEFT_BUTTON)
        last_was_tap = False
    elif fingers:                                          # still touching
        max_fingers = max(max_fingers, fingers)
        travel += abs(rx) + abs(ry)
        if fingers >= 2:
            scroll_x += x - last_x
            scroll_y += y - last_y
            last_x, last_y = x, y
            wheel = 0
            while abs(scroll_x) >= SCROLL_STEP:
                s = 1 if scroll_x > 0 else -1
                wheel -= s
                scroll_x -= s * SCROLL_STEP
                scrolled = True
            if wheel:
                mouse.move(wheel=wheel)
            continue
        last_x, last_y = x, y
        if max_fingers > 1:
            continue
        if not dragging and not long_fired and travel <= SLOP and now - t_down >= LONG_MS:
            long_fired = True
            mouse.click(Mouse.RIGHT_BUTTON)
            continue
        if long_fired:
            continue
        fx, fy = rx * SPEED + frac_x, ry * SPEED + frac_y
        dx, dy = int(fx), int(fy)
        frac_x, frac_y = fx - dx, fy - dy
        if dx or dy:
            mouse.move(x=max(-127, min(127, dx)), y=max(-127, min(127, dy)))
    elif down:                                             # all fingers lifted
        down = False
        if dragging:
            dragging = False
            mouse.release(Mouse.LEFT_BUTTON)
        elif long_fired or scrolled:
            pass
        elif max_fingers >= 2:
            if now - t_down <= 2 * TAP_MS and travel <= 2 * SLOP:
                mouse.click(Mouse.RIGHT_BUTTON)
        elif now - t_down <= TAP_MS and travel <= SLOP:
            mouse.click(Mouse.LEFT_BUTTON)
            last_was_tap, t_last_tap = True, now
