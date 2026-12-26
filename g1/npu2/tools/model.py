"""How fast could the NPU2 get? A clock model of the engine, checked against the
RTL simulation, then used for other sizes, RAM speeds and networks.

  model.py           compare with the simulation (needs `make sim`) and print the tables
"""
import pathlib, subprocess, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from compile import compile_net

def layer_clocks(st, bpc, inputs=8, outputs=8, rq=2):
    """st: a layer from compile.py; bpc: RAM bytes per clock; engine of inputs x
    outputs multipliers (8 x 8 is the real one)."""
    ho, wo, co = st.shape; tiles = -(-co // outputs); dw = st.name in ("DEPTHWISE_CONV_2D", "AVERAGE_POOL_2D")
    pos = ho * wo; k2 = st.k * st.k
    ent = k2 if dw else k2 * -(-(st.macs // (pos * co * k2)) // inputs)
    scale = outputs / rq                                     # clocks to scale the results of one position
    compute = pos * max(ent, scale); fetch = st.bytes / (st.shape[2] / co) / tiles / bpc
    # two weight buffers: fetching runs beside computing
    return fetch + (tiles - 1) * max(compute, fetch) + compute + 40

def picture_clocks(net, bpc, **k): return net.stages[0].load_bytes / bpc + sum(layer_clocks(s, bpc, **k) for s in net.stages) + 60 * net.commands

if __name__ == "__main__":
    from check import model, B
    net = compile_net(model()); (B / "m.bin").write_bytes(net.image); (B / "m.in").write_bytes(bytes(net.in_bytes))
    def rtl(bpc, exe="npu2sim"):
        r = subprocess.run([str(B / exe), B / "m.bin", "0", hex(net.in_addr), str(net.in_bytes), B / "m.in", hex(net.out_addr), str(net.out_bytes), B / "m.out", str(bpc), "16"], capture_output=True, text=True).stdout
        return int(r.split(":")[1].split()[0])
    print("RAM bytes per clock   RTL clocks   model   difference")
    for b in (0.5, 1, 2, 4, 8):
        a, m = rtl(b), picture_clocks(net, b); print(f"{b:>10}  {a:>14}  {m:>9.0f}  {m / a - 1:>8.1%}")
    print("board's RAM chips:", rtl(2, "npu2sim-hyper"))
    print("\nclocks for one picture, by engine size (rows) and RAM bytes per clock (columns)")
    print(" multipliers" + "".join(f"{b:>10}" for b in (2, 4, 8, 16, 32)))
    for i, o, rq in ((8, 1, 1), (8, 8, 2), (16, 16, 4), (32, 32, 8), (32, 64, 16)):
        print(f"{i * o:>12}" + "".join(f"{picture_clocks(net, b, inputs=i, outputs=o, rq=rq):>10.0f}" for b in (2, 4, 8, 16, 32)))
