# Aurora glasses POC: design and cost

[`aurora-poc-design-and-cost.pdf`](aurora-poc-design-and-cost.pdf) is the complete proof-of-concept design: what each part does,
the system diagram, the pin-by-pin hookup of our boards, a render of the glasses with every part in place, our board renders and
chip layout, priced BOMs for route A (Raspberry Pi 5, about $620–1,030) and route B (Thundercomm QCS8550 kit, about $2,160–2,640),
the build order, and the KiCad schematics of the I/O carrier, the Aurora-Nano-U daughter board and the temple touchpad.

The POC uses our own boards unchanged: a Raspberry Pi Pico in a clip-on pod bridges the I/O carrier (24-pin J1), the
Aurora-Nano-U board (12-pin J1, SPI) and a BNO085 to USB, and the computer in the belt pack drives the waveguide display over HDMI.

## Rebuilding

From the repository root (needs Python with Pillow and pypdf, Node with Playwright, and `npm i three` in `hardware/glasses-frame/render`):

```bash
python3 docs/poc/make_drawings.py        # img/system.svg, img/hookup.svg
hardware/glasses-frame/render/render_poc.sh   # renders/poc-assembly.png (crop it into docs/poc/img/poc-assembly.png)
python3 docs/poc/make_pdf.py             # aurora-poc-design-and-cost.pdf
```

The frame STLs in `hardware/glasses-frame/out` come from `make` there.

Prices: Raspberry Pi 5 (Engadget, 5 Dec 2026) and the C8550 kit (thundercomm.com) checked on 15 Dec 2026; the rest are estimates.
