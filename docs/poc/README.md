# Aurora glasses POC: self-contained design and cost

[`aurora-poc-design-and-cost.pdf`](aurora-poc-design-and-cost.pdf) is the proof-of-concept design: a pair of glasses that works on its own,
with no phone and no belt pack. A Qualcomm QCS6490 module (Lantronix Open-Q 6490CS) on our new Aurora compute carrier sits in the
left arm with the battery; the right arm holds our I/O carrier, temple touchpad and Aurora-Nano-U board (with our IHP__TPU4572 chip)
and the waveguide display's HDMI board. The PDF has the system diagram, the connector map, renders of both sides, our boards and chip,
an honest speed/battery/heat comparison, the priced BOM (about $3,500–4,700 with the dev kit), the build plan, and the KiCad
schematics of our three existing boards.

## Rebuilding

From the repository root (needs CadQuery, Pillow, pypdf, Node with Playwright, and `npm i three` in `hardware/glasses-frame/render`):

```bash
cd hardware/glasses-frame && FRAME_VARIANT=standalone python3 frame.py out_standalone && cd -   # taller arms, fit-checked
hardware/glasses-frame/render/render_standalone.sh   # renders/poc-standalone-right.png and -left.png
python3 docs/poc/make_drawings.py                    # img/system.svg, img/hookup.svg
python3 docs/poc/make_pdf.py                         # aurora-poc-design-and-cost.pdf
```

`img/poc-standalone-*.png` are the renders cropped to the glasses. Prices checked 15 Dec 2026 on Lantronix's store (dev kit $2,050,
SoM $362.93 for 4 GB); the rest are estimates. The module's pin map comes from Lantronix's Tech Portal, so the compute carrier's
SoM pin numbers are not drawn yet; the connector map names the SoM function for each signal.
