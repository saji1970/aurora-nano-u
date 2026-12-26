# Aurora G1 chip renders

`chip.html` draws the proposed Aurora G1 glasses SoC from
[g1/docs/aurora-g1-soc-spec.md](../../g1/docs/aurora-g1-soc-spec.md) and
[g1/docs/aurora-g1-platform.md](../../g1/docs/aurora-g1-platform.md) in Three.js (first drawn from
[docs/open-source-chip-options.md](../../docs/open-source-chip-options.md)).
Die totals follow the doc; block placement and areas are illustrative.

| Parameter | Values |
| --- | --- |
| `mode` | `die` (3D floorplan), `variants` (G1, G1-LTE, G1-5G to scale), `package` (exploded package), `platform` (main board with the companion chips) |
| `variant` | for `mode=die`: `g1`, `lte`, `5g` |
| `w`, `h`, `dpr` | size in CSS pixels and pixel ratio (`dpr=2` for print) |

```sh
cd scripts/chip_render
npm install three@0.170.0 playwright && pip install reportlab
npx http-server -p 8765 -s . &
for q in "die-g1:mode=die&variant=g1" "die-g1-lte:mode=die&variant=lte" "die-g1-5g:mode=die&variant=5g" \
         "variants:mode=variants" "package-exploded:mode=package" "platform-board:mode=platform"; do
  node shot.js out/aurora-g1-${q%%:*}.png "${q#*:}&w=2400&h=1500&dpr=2"
done
python3 make_pdf.py out aurora-g1-chip-3d-design.pdf
```
