"""Battery life estimate. Watts at the battery; the sources are in README.md. G = our guess, D = from a datasheet."""
CELLS = {"right arm 501640 (D)": 280, "left ear 501045 (G)": 180, "right ear 501045 (G)": 180}   # mAh
USABLE = 0.90                       # converter losses
wh = sum(CELLS.values()) * 3.7 / 1000 * USABLE
CHIP = 0.40                         # G: 130 nm chip at 50-60 MHz; nothing has been measured
RAM = 2 * 0.028 * 1.8               # D: S80KS5123 typical read current
DISPLAY = 0.06 + 0.03               # D: JBD typical 60 mW + G: bridge
IDLE = 0.0045 * 3.8                 # D: EG800Q idle, PF=64
SEND = 0.50 * 3.8                   # D: 0.44-0.56 A per band at full transmit power, sister module EG800Z-EU
CAMERA = 0.14 * 2.8                 # D: OV5640 active
REST = 0.05                         # G: gyro, touchpad, mics, regulators
USES = {
    "Display on, connected, camera off": CHIP + RAM + DISPLAY + IDLE + REST,
    "Display and camera on, not sending": CHIP + RAM + DISPLAY + IDLE + REST + CAMERA,
    "Live video over LTE, weak signal (worst case)": CHIP + RAM + DISPLAY + SEND + REST + CAMERA,
}
if __name__ == "__main__":
    print("%d mAh, %.1f Wh usable" % (sum(CELLS.values()), wh))
    for k, w in USES.items():
        print("%-48s %.1f W  %3.0f min  %.0f mA" % (k, w, wh / w * 60, w / USABLE / 3.7 * 1000))
