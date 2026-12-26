"""Battery life estimate. Watts at the battery; the sources are in README.md. G = our guess, D = from a datasheet."""
CELLS = {"right arm 501640 (D)": 280, "left ear 501045 (G)": 180, "right ear 501045 (G)": 180}   # mAh
USABLE = 0.90                       # converter losses
wh = sum(CELLS.values()) * 3.7 / 1000 * USABLE
CHIP = 0.25                         # G: the chip's own trial layout gives 0.12 W for the core at 50 MHz (g1/rev1/docs/layout.md, simulation);
                                    # we add as much again for its pads and for the camera and image blocks running all the time
RAM = 2 * 0.028 * 1.8               # D: S80KS5122 typical read current
DISPLAY = 0.20                      # D: Himax front-lit LCoS, 200 mW in all (SUPPLY.md); the JBD projector was 0.06
IDLE = 0.0045 * 3.8                 # D: EG800Q idle, PF=64; the LEXI-R10 is taken to be alike
SEND = 0.54 * 3.8                   # D: Trasna LEXI-R10, 540 mA typical while sending
CAMERA = 0.14 * 2.8                 # D: OV5640 active; the new sensor is not chosen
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
