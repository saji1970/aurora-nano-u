"""Detailed-routing conflicts per TritonRoute iteration, with and without placement
blockages under the Metal2 straps (writes drc_iterations.pdf). Data from the flow logs."""
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

no_blk = [38345, 24754, 22986, 2056, 79, 4, 3, 3, 0, 3889, 1020, 778, 116, 64, 64, 64, 64]
blk = [39913, 24665, 22527, 2164, 88, 23, 22, 22, 0, 3319, 755, 626, 11, 0, 556, 142, 91, 0]
fig, ax = plt.subplots(figsize=(3.45, 1.55))
ax.semilogy(range(1, len(no_blk) + 1), [max(v, 0.8) for v in no_blk], "o-", ms=2.2, lw=0.8,
            color="#b5523b", label="straps, no blockages (stopped)")
ax.semilogy(range(1, len(blk) + 1), [max(v, 0.8) for v in blk], "s-", ms=2.2, lw=0.8,
            color="#2f6b45", label="blockages from drawn straps")
ax.set_xlabel("detailed-routing iteration (antenna-repair reroutes after 9)", fontsize=5.6)
ax.set_ylabel("conflicts", fontsize=5.6)
ax.tick_params(labelsize=5.2)
ax.set_xticks([1, 5, 9, 13, 17])
ax.set_yticks([1, 10, 100, 1000, 10000]); ax.set_yticklabels(["0", "10", "100", "1k", "10k"])
ax.annotate("64 pins under\nMetal2 straps", xy=(16, 64), xytext=(12.2, 900), fontsize=5,
            arrowprops=dict(arrowstyle="-", lw=0.5))
ax.legend(fontsize=5, frameon=False, loc="upper right")
ax.grid(alpha=0.25, lw=0.4)
fig.savefig("drc_iterations.pdf", bbox_inches="tight", pad_inches=0.01)
fig.savefig("drc_iterations.png", dpi=200, bbox_inches="tight", pad_inches=0.01)
