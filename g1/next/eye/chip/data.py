"""data.py OUT_DIR PHOTO_WITHOUT PHOTO_WITH: files for eye_boom.c and the pictures for eye_camera.sv"""
import pathlib, struct, sys
import numpy as np
H = pathlib.Path(__file__).resolve().parents[1]; sys.path[:0] = [str(H / "tools"), str(H.parents[1] / "rev1" / "tools")]
from eye_net import place
from person_net import camera, scores
o = pathlib.Path(sys.argv[1]); image, cfg, *_ = place(); cam, seen = zip(*(camera(p) for p in sys.argv[2:4])); s = scores(seen) >= np.int8(cfg >> 24)
assert not s[0].any() and s[1].any()
(o / "eye.bin").write_bytes(image); (o / "cfg.bin").write_bytes(struct.pack("<I", cfg))
(o / "map.bin").write_bytes(np.packbits(np.append(s[1].ravel(), np.zeros(20, bool)), bitorder="little").tobytes())
(o / "last.bin").write_bytes(cam[1].astype("<u2").tobytes())
(o / "pictures.hex").write_text("".join(f"{v:04x}\n" for c in cam for v in c.ravel())); print(s.sum((1, 2)))
