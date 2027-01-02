"""What the processor loads into the eye chip: detector, camera settings, LOCK word; and its fingerprint for the fuses.
build(tiny=False) -> bytes, lock word, fingerprint (32 bytes). tiny: no detector, for tests of everything else."""
import hashlib, pathlib, struct, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "eye" / "tools"))
import eye_net
# Example settings: reset, wait, start. The sensor's real list must come from its maker and be tried on a real sensor.
CAMERA = [(0x24, 0x0103, 0x01), ("wait", 2), (0x24, 0x0101, 0x00), (0x24, 0x0100, 0x01)]
RED, BLUE = 1 / .55, 1 / .65                               # gains that undo the weak red and blue of the test camera

def settings(camera=CAMERA):
    w = [1 << 63 | 1 << 62 | e[1] if e[0] == "wait" else 1 << 63 | e[0] << 24 | e[1] << 8 | e[2] for e in camera]
    return struct.pack(f"<{len(w) + 1}Q", 0, *w[::-1])      # read from the end

def build(tiny=False, every=3, after=3, age=8, red_at=0, threshold=None):
    image, cfg, out, words, net = (bytes(64), 0x34 << 24 | 64, 64, 0, None) if tiny else eye_net.place(threshold=threshold, extra=len(settings()) + 63 & ~63)
    image += settings(); assert len(image) // 8 <= (cfg & 0x1FFFF) and words <= 90112
    lock = cfg | red_at << 17 | round(64 * RED) << 32 | round(64 * BLUE) << 40 | every << 48 | after << 52 | age << 56
    return image, lock, hashlib.sha256(image + struct.pack("<Q", lock)).digest()
