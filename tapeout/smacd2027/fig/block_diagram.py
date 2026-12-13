"""Block diagram of Aurora-Nano-U for the SMACD 2027 paper (writes block_diagram.pdf)."""
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

fig, ax = plt.subplots(figsize=(3.45, 1.85))
ax.set_xlim(0, 100); ax.set_ylim(0, 54); ax.axis("off")

def box(x, y, w, h, text, fc="#eef2f7", ec="#33415c", fs=4.7, bold=False):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.4,rounding_size=1.2",
                                fc=fc, ec=ec, lw=0.7))
    ax.text(x + w / 2, y + h / 2, text, ha="center", va="center", fontsize=fs,
            fontweight="bold" if bold else "normal", color="#1b2430")

def arrow(x0, y0, x1, y1):
    ax.annotate("", xy=(x1, y1), xytext=(x0, y0),
                arrowprops=dict(arrowstyle="-|>", lw=0.6, color="#33415c", mutation_scale=6))

# chip outline (pad ring)
ax.add_patch(FancyBboxPatch((1, 1), 98, 52, boxstyle="round,pad=0,rounding_size=2",
                            fc="none", ec="#7a869a", lw=0.8, ls=(0, (3, 2))))
ax.text(3, 50.2, "16 IHP sg13g2_io pads, 2.0 x 2.0 mm", fontsize=4.6, color="#4a5568", va="center")

box(9, 30, 15, 14, "SPI slave\nmode 0")
box(28, 30, 22, 14, "registers\nCTRL, ROWS,\nCHUNKS, SHIFT,\nSTATUS, ID")
box(7, 6, 24, 18, "weight memory\n1 KB (128 x 64 b)\nINT8 or INT4\nflip-flops")
box(36, 12, 16, 12, "activations\n64 x INT8")
box(57, 6, 23, 38, "matrix-vector\nengine\n\n8 MAC / clock\n3-stage pipeline\n32-bit acc.", fc="#e3f1e8", ec="#2f6b45", bold=False)
box(84, 22, 13, 22, "shift\n+ ReLU\n+ sat.\nto INT8", fc="#fdf0e1", ec="#9a5b13")
box(84, 6, 13, 13, "results\n32 x INT8\n32 x INT32", fs=4.4)

arrow(24, 37, 28, 37)
arrow(39, 30, 39, 24)
arrow(18, 30, 18, 24)
arrow(31, 8.5, 57, 8.5)
arrow(52, 18, 57, 18)
arrow(50, 37, 57, 37)
arrow(80, 33, 84, 33)
arrow(90.5, 22, 90.5, 19)
ax.text(2.2, 37, "sck\ncs_n\nmosi\nmiso", fontsize=3.9, va="center", color="#4a5568")
ax.text(58, 47.2, "busy, irq_done", fontsize=4.3, color="#4a5568")
fig.savefig("block_diagram.pdf", bbox_inches="tight", pad_inches=0.01)
fig.savefig("block_diagram.png", dpi=200, bbox_inches="tight", pad_inches=0.01)
