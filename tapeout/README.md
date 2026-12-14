# Aurora-Nano-U tape-out package

This folder holds everything needed to get the Aurora-Nano-U test chip made: a small, verified piece of
the Aurora-Nano language-model accelerator (a matrix-vector engine with INT8/INT4 weights, 1 KB of
on-chip weights and an SPI host interface). It is the first silicon step on the path in the Aurora
business case, not the full Aurora G1 glasses chip, which needs licensed 5G, GPU and memory-interface
IP and a commercial 6 nm-class process.

There are two routes. Both use the same verified core, the same 16-pad pinout and the same test plan.

| | Route 1: IHP SG13G2, Germany | Route 2: SCL 180 nm, India |
| --- | --- | --- |
| Folder | [`ihp-sg13g2/`](ihp-sg13g2/README.md) | [`scl-180/`](scl-180/README.md) |
| Process | IHP SG13G2 130 nm, open PDK | SCL Mohali 180 nm, PDK under NDA |
| Die | 2.0 × 2.0 mm | 3.0 × 3.0 mm |
| Clock target | 50 MHz | 40 MHz |
| Layout status | placed, routed and checked here with open tools (see the IHP README for results) | ready up to layout; layout needs the SCL PDK |
| Who submits | Saji, as the public repo `IHP__TPU4572` (IHP's Open-Silicon MPW, or the SMACD 2027 challenge) | a C2S partner institute through ChipIN, or a company through DLI |
| Cost | free if it wins the SMACD 2027 challenge; otherwise IHP's open-silicon price, about €1,000–1,500 per mm² (€4k–6k for 4 mm²; EUROPRACTICE lists €2,800 per mm²) | free for C2S institutes |
| Next run | SMACD entries close 19 February 2027; EUROPRACTICE open-source SG13G2 deadline 26 March 2027; about 6 months to dies | next ChipIN call; about 10 months from submission to packaged chips |
| What comes back | bare dies (QFN on request) | packaged chips (QFN-16) |

**Recommendation:** run both. For route 1, publish `ihp-open-silicon/IHP__TPU4572/` as its own public
GitHub repo and enter it in the SMACD 2027 Open-Source Design Challenge (4-page paper, by 19 February
2027; paper draft in `smacd2027/`): the winner is made free on IHP's next open run. IHP's paid
Open-Silicon MPW stays a future option only. IHP's free FMD-QNC shuttles (the ones with the "under 2 mm²" guideline) ended in
September 2025. Start route 2 in parallel by finding a C2S partner institute with the letter in
`scl-180/cover-letters.md`; it costs nothing but needs a partner and the SCL kit for the layout.

A third, cheaper option for a first look at silicon is Tiny Tapeout (shared chips on IHP, GF180 and
SKY130, next IHP submission March 2027). The design would have to shrink to fit a few tiles: the
core's `WAW`, `KW` and `RW` parameters can cut the weight memory from 1 KB to 64 bytes without RTL
changes. It is not packaged here.

## Contents

| Path | What it is |
| --- | --- |
| `ihp-sg13g2/README.md` | route 1: status, results, what to send to IHP and how |
| `ihp-open-silicon/IHP__TPU4572/` | **the submission**: the chip in IHP's Open-Silicon MPW layout (top cell `TPU4572`, `doc/info.json`, datasheet, TRL checklist, release GDS and netlists, sources, verification). Publish it as its own public repo |
| `ihp-sg13g2/submission/aurora_nano_u/` | the same design in the older TO_ layout of IHP's free FMD-QNC runs (top cell `aurora_nano_u_chip`), kept for reference |
| `ihp-sg13g2/pinout.md`, `bonding-plan-qfn24.*` | pads, QFN-24 bonding plan with the layout image |
| `ihp-sg13g2/cover-letters.md` | emails to IHP and to a university partner |
| `scl-180/README.md` | route 2: sizing, steps to a fab-ready GDS, which need the SCL PDK |
| `scl-180/application-guide.md` | ChipIN MPW and DLI scheme: eligibility, rules, dates, files to submit |
| `scl-180/rtl`, `constraints`, `scripts`, `tb` | SCL chip top, 40 MHz SDC, Genus script, chip testbench |
| `scl-180/pinout.md`, `bonding-table.xlsx` | QFN-16 pinout and the Excel bonding table ChipIN asks for |
| `scl-180/cover-letters.md` | emails to a partner institute and to ChipIN |
| `common/test-plan.md` | silicon bring-up and characterisation plan |
| `common/host_test_pico.py` | Raspberry Pi Pico MicroPython host that tests the chip against the golden model |
| `scripts/` | seal ring, sign-off and drawing scripts used to build this package |
