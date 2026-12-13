# Cover letters for the SCL route (drafts)

Fill in the parts in square brackets. Attach `aurora-nano-u-tapeout-package.zip` or link the public
repository.

---

## 1. To a faculty member at a C2S Participating Institution

**Subject:** Joint tape-out proposal: open-source AI accelerator test chip for the next ChipIN SCL 180 nm shuttle

Dear Prof. [name],

I am developing Aurora, a smart-glasses platform with an on-device language-model accelerator. I would
like to propose a joint project with your group to fabricate a small test chip of the accelerator,
Aurora-Nano-U, on the next ChipIN multi-project wafer run at SCL Mohali.

The design is complete and verified at register-transfer level and is open source:

* A matrix-vector engine for language-model inference: INT8 and INT4 weights, 8 multiply-accumulates
  per clock, 1 KB of on-chip weights, rounding, ReLU and saturation, controlled over SPI.
* About 38,000 standard cells. On IHP's open 130 nm process it is already placed, routed and
  checked; for SCL 180 nm it fits a 3 × 3 mm die in a 7 × 7 mm QFN-16 package at 40 MHz.
* Verified against a Python golden model (20 tests, 690 results, plus a planted-bug check), with
  gate-level simulation of the synthesized netlist and whole-chip simulation through the pad ring.
* A complete package: SCL-ready chip top with pad ring, timing constraints, a Genus script, pinout,
  bonding table and a silicon test plan with a Raspberry Pi Pico host script.

What I am asking from your group: to request a Silicon Number and submit the design under your C2S
account, and to give a student or engineer access to the SCL design kit to complete the layout (about
4 to 8 weeks). In return I can offer co-authorship on a paper about the chip and its measurements,
test boards and bring-up support, a student project with real silicon, and credit on the die.

I would be glad to talk at your convenience.

Best regards,
Saji Pillai
[phone] · [email] · [repository link]

---

## 2. To the ChipIN Centre (once a partner institute agrees)

**To:** chipin@cdac.in
**Cc:** [ChipIN contacts named in the current announcement], support.c2s@meity.gov.in
**Subject:** Silicon Number request: Aurora-Nano-U, [institute name], MPW [number]

Dear ChipIN team,

On behalf of [institute name] ([C2S project ID]), please find attached the Silicon Number Generation
Form for the design below, for the upcoming SCL 180 nm MPW run.

| Item | Value |
| --- | --- |
| Design | Aurora-Nano-U, digital AI accelerator test chip (SPI-controlled matrix-vector engine) |
| Process | SCL 180 nm, [4M / 6M] |
| Die size | 3 × 3 mm including seal ring |
| Package | chip-on-board QFN, 7 × 7 mm, 16 pins |
| Supplies | 1.8 V core, 3.3 V I/O |
| Third-party IP | none (SCL standard cells and I/O cells only) |
| Principal investigator | [name, department] |
| Industry collaborator | Saji Pillai |

Regards,
[PI name]

---

## 3. DLI summary paragraph (for a later application)

Aurora-Nano-U is a working test chip of the Aurora-Nano neural processor, the on-device AI engine of the
Aurora smart-glasses platform. It proves the matrix engine, INT4/INT8 datapath and host interface in
silicon at SCL 180 nm and IHP 130 nm. The DLI project would take this to a production NPU companion chip
for glasses on a 12 to 22 nm node, as set out in the Aurora business case (docs/open-source-chip-options.md, PR 13).
