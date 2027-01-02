"""The person detector (or another network) placed in the eye's own memory.
place(path) -> bytes to load, LOCK register, word address of the scores, words needed. extra: free bytes to leave behind the image"""
import json, pathlib, struct, sys
NPU2 = pathlib.Path(__file__).resolve().parents[3] / "npu2"; sys.path.insert(0, str(NPU2 / "tools"))
from compile import compile_net
NET = NPU2 / "nets" / "person_320x240.tflite"
WINDOW = 1 << 20                                        # here the engine finds the camera's rows

def place(path=NET, threshold=None, extra=0):
    n = compile_net(str(path)); image = bytearray(n.image); cut = n.out_addr - n.in_addr - extra
    for i in range(n.commands):
        w = struct.unpack_from("<8Q", image, 64 * i); op = w[0] & 15; a = w[4]
        if op == 0: continue
        if n.in_addr <= a < n.in_addr + n.in_bytes: assert op == 1; a = WINDOW + a - n.in_addr
        elif a >= n.out_addr: a -= cut
        struct.pack_into("<Q", image, 64 * i + 32, a)
    image += bytes(-len(image) % 8); out = (n.out_addr - cut) // 8
    if threshold is None: threshold = json.loads(pathlib.Path(path).with_suffix(".json").read_text())["threshold"]
    return bytes(image), (threshold & 255) << 24 | out, out, (n.end - cut) // 8, n
