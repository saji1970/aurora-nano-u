# Cover letters for the IHP route (drafts)

Fill in the parts in square brackets.

---

## 1. To IHP: area request for the SG13G2 open MPW run

**To:** ihp@ihp-microelectronics.com (ask them to forward to the open-source MPW team)
**Subject:** Area request, SG13G2 open-source MPW (March 2027): Aurora-Nano-U, 2.0 × 2.0 mm

Dear IHP MPW team,

I would like to register a design for the next SG13G2 open-source MPW run, planned for tape-in in March 2027.

| Item | Value |
| --- | --- |
| Design | Aurora-Nano-U, digital AI accelerator test chip (SPI-controlled matrix-vector engine, INT8/INT4) |
| Technology | SG13G2, digital only (no HBTs or passives beyond the standard cells and I/O library) |
| Die size | 2.0 × 2.0 mm (4.0 mm²) including seal ring |
| Top cell / GDS | aurora_nano_u_chip / aurora_nano_u_chip.gds |
| I/O | 16 pads from sg13g2_io (8 signal, 8 power), 70 µm bond pads |
| Flow | OpenROAD-flow-scripts, KLayout DRC (full deck) and LVS from IHP-Open-PDK |
| License | Apache-2.0, sources public at [repository link] |
| Samples | bare dies, and [N] in QFN-24 if packaging is available |

The design is placed and routed, DRC and LVS results are included, and the files follow the TO_ repository
layout (README, metadata.json, design_data with sources, GDS, logs and reports).

Could you please confirm the price per mm² for this run, whether any area is available at no cost for
research or open-source designs, the registration form and the deadline for the final GDS?

Best regards,
Saji Pillai
[phone] · [email]

---

## 2. To a university partner (if the area should come through a university or Europractice)

**Subject:** Joint tape-out proposal: open-source AI accelerator test chip on IHP SG13G2

Dear Prof. [name],

I am developing Aurora, a smart-glasses platform with an on-device language-model accelerator, and would
like to propose a joint tape-out of a small test chip of it, Aurora-Nano-U, on IHP's SG13G2 open-source MPW.

The design is ready for submission: RTL verified against a Python golden model, synthesized, placed and
routed with OpenROAD on a 2.0 × 2.0 mm die with the IHP pad ring and seal ring, and checked with IHP's
KLayout DRC and LVS decks. A test plan and a Raspberry Pi Pico host script are included. Everything is
open source under Apache-2.0.

What I am asking: to submit it under your group's IHP or Europractice account (university rates and any
free research area apply to academic submitters), and to help with die measurements if you have a probe
station. I would cover the area cost if it is not free [or: share the cost]. In return I can offer
co-authorship on a paper about the chip and its measurements, a student project with real silicon, and
credit on the die.

I would be glad to talk at your convenience.

Best regards,
Saji Pillai
[phone] · [email] · [repository link]
