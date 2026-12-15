# Aurora proof-of-concept glasses frame (3D printed)

A printable frame for the route B proof of concept ([build plan](../../docs/build-plan.md), [build package](../../docs/glasses-build-package.md)). It holds the parts that ride on the head. The Thundercomm C8550 kit and the power bank stay in the belt pack.

![Front three-quarter view](renders/frame-front34.png)

| Part it holds | Where | Size used in the model |
| --- | --- | --- |
| Dual 0.49 in micro-OLED birdbath optics (BOM B4, Tindie) | optics bay in the front, one pocket per eye, 63 mm between centres | **42 × 36 × 22 mm per eye (estimate, see below)** |
| IMX577 12 MP RGB camera (kit module, on a flex extension) | wearer's right front corner, 7 mm lens hole | 8.5 × 8.5 mm board in a 10 × 10 mm pocket |
| Hardware privacy LED | under the RGB camera, 3.1 mm hole for a 3 mm LED or light pipe | |
| OV9282 tracking camera (kit module) | wearer's left front corner, 6 mm lens hole | 10 × 10 mm pocket |
| Aurora I/O carrier (hardware/io-carrier) | right arm, upright against the outer wall | 55 × 16 × 0.8 mm |
| Temple touchpad flex (55 × 12 mm) | right arm, glued inside a **1.0 mm outer wall**: you touch the plastic and the capacitive sensor reads through it | 55 × 12 × 0.3 mm |
| Aurora-Nano-U daughter board (hardware/nano-u-daughter, PR 20) | left arm | 36 × 13 × 0.8 mm |
| Two 501045 LiPo cells with protection | one in each ear piece, behind the ear, which also balances the heavy front | 45 × 10 × 5.2 mm |
| Cable bundle to the belt pack | 16 × 3.6 mm slot under each arm, just behind the boards | |

![What goes where](renders/frame-xray.png)

## Parts

Ten printed parts. `out/` has each one as STL, STEP and 3MF, laid flat for printing, plus `aurora_poc_frame_assembly.step` with everything in place (bought parts in blue as reference blocks).

| File | What it is | Volume | Size in the worn position (mm) |
| --- | --- | --- | --- |
| `front` | hollow visor shell: optics bay, see-through windows, camera pockets, hinge knuckles | 29.3 cm³ | 152 × 32 × 46 |
| `back_cover` | face-side plate: eye windows, nose pads, cable notches; 5 screws | 6.8 cm³ | 135 × 8 × 46 |
| `temple_right` | right arm: board bay, touchpad wall, cable slot, ear piece | 5.6 cm³ | 8 × 161 × 34 |
| `temple_left` | left arm, the same shape | 5.9 cm³ | 8 × 161 × 34 |
| `lid_right_arm`, `lid_left_arm` | 1.2 mm face-side lids of the arms, 3 screws each, with a notch where the flexes come in | 2.0 cm³ each | 1.2 × 99 × 19 |
| `lid_right_ear`, `lid_left_ear` | lids of the cell bays, 2 screws each | 0.75 cm³ each | 1.2 × 52 × 30 |

All ten come to 53.7 cm³. That is about 62 g in resin or 54 g in nylon.

![Exploded view](renders/frame-exploded.png)

## Screws (the only hardware)

| Qty | Screw | Where |
| --- | --- | --- |
| 2 | M1.4 × 14 pan or flat head | hinge pins. Clearance through the top and middle knuckles, self-taps into the bottom knuckle. A 1.4 mm steel pin with a drop of glue also works |
| 5 | M1.4 × 6 self-tapping (PT/ST1.4) | back cover to front |
| 10 | M1.4 × 4 self-tapping | arm lids (3 each) and ear lids (2 each) |

An assorted M1.4 eyeglass and laptop screw kit costs about $5 to $8 on AliExpress or Amazon and covers all of these. The holes are 1.15 mm for tapping and 1.6 mm for clearance. If a printed hole comes out tight, run an M1.4 screw in and out once before assembly.

## Ordering at JLC3DP

1. Go to jlc3dp.com, choose **3D Printing**, and upload the 10 STL files from `out/` (or the STEP files; both work).
2. Pick a material:
   - **Cheapest, good detail: 8001 Resin (SLA, translucent) or Black Resin.** The 1.0 to 1.3 mm walls and 1.15 mm holes print well. Resin is a little brittle, so do not overtighten the screws. Matte black resin looks best for photos.
   - **Tougher: PA12-HP Nylon (MJF), grey or dyed black.** It survives drops and repeated screwing better. JLC3DP lists 1.0 mm as the minimum MJF wall, and our thinnest walls (the 1.0 mm touchpad wall and 1.2 mm lids) are right at that, so the touchpad area may come out slightly rough. It costs roughly twice as much as resin.
3. Leave orientation and supports to JLC3DP. Ask for no supports on the outer front face if the option is offered.
4. Quantity: one set to start. A second front is cheap, and worth adding once you have measured the optics.
5. Finish: standard (sanded) is fine. Painting costs more and adds thickness to the fits.

**Cost estimate:** about **$15 to $35** for the full set in resin, and about **$30 to $60** in MJF nylon, plus shipping (about $8 to $20 to most countries). These figures are estimates. JLC3DP does not publish per-gram prices, so upload the files for the exact quote; it is instant and free. Small parts such as the lids are usually charged at the per-part minimum.

**Printing at home** also works. Resin printers (Elegoo, Anycubic) handle every part. On an FDM printer, use a 0.4 mm nozzle and 0.12 mm layers, print the front face-down with supports inside the bay, and print the arms on their outer face. Thin walls come out rough on FDM, so set `wall=1.6` and `touch_wall=1.2` first.

## Assembly

1. Fit the optics into the bay from the back with 0.5 to 1 mm foam tape on all sides. Push each eye's combiner up to its see-through window, then run the panel flexes over the top of the optics and out towards the corners.
2. Push the cameras into the corner pockets from the back, lens into the hole, and hold each with a dab of hot glue or Kapton tape. Press the privacy LED or light pipe into its hole under the right camera.
3. Screw the back cover on (5 × M1.4 × 6). Each camera's flex and the panel flex for that eye come out through the tall notch at that side of the cover.
4. Right arm: glue the touchpad flex to the inside of the thin outer wall with thin double-sided tape or a drop of CA, sensor side towards the wall. Then place the I/O carrier upright beside it, components facing the lid.
5. Left arm: place the Aurora-Nano-U board the same way.
6. Put a cell in each ear piece, take its leads through the hole into the arm, and screw on the ear lid (2 × M1.4 × 4).
7. Join each arm to the front with an M1.4 × 14 hinge screw. Run the flexes from the cover notch into the notch at the front of the arm lid, leaving a 15 to 20 mm loop so the hinge can fold.
8. Take the belt-pack cables out through the slot under each arm, tie them to the bar in front of the slot with a small cable tie, and screw on the arm lids (3 × M1.4 × 4 each).

**Folding:** each arm folds to 90° on its own (checked in the model, with no collisions from 0° to 90°). The arms are as tall as the front, though, so with both folded they collide near the far hinge. Treat folding as something for storage rather than a feature. The POC is tethered to the belt pack anyway.

## Before you print: measure these

The seller gives no drawing of the birdbath optics, only the panel (15.68 × 9.09 × 1.6 mm), 10 g per eye, 12 mm eye relief and 39° FOV ([Tindie listing](https://www.tindie.com/products/oled-module/049-micro-oled-display-birdbath-optics-module/)). The 42 × 36 × 22 mm per eye in the model is a typical size for this class of optics, not a measured one. Once the module arrives, measure it with calipers, change these numbers at the top of `frame.py`, and run it again:

| Parameter | Meaning |
| --- | --- |
| `optic_w`, `optic_h`, `optic_d`, `optic_cx` | size of one eye's optics and half the distance between the optical centres |
| `see_w`, `see_h`, `see_z` | the see-through window in front of each combiner |
| `eye_w`, `eye_h` | the eye window in the back cover |
| `cam_pocket`, `rgb_lens_d`, `trk_lens_d` | kit camera module size and lens diameters |
| `cell` | your exact cell size (401045 cells, 4 mm thick, also fit if you set `t_left`/`t_right` to 7) |
| `straight_len` | hinge to ear bend. 106 mm suits most adults; measure from the front of your eye to the top of your ear |

You can also order the back cover and one arm first (about $5 to $10) and check the fit on your head before printing the whole set.

## Rebuilding

```bash
pip install cadquery          # CadQuery 2.8, pure Python
python3 frame.py out          # all parts: STL + STEP + 3MF, assembly STEP, parts.csv (about 15 s)
cd render && npm i three && ./render_all.sh    # PNGs in renders/ (needs node and Playwright)
```

Axes: X runs across the face with +X at the wearer's left, Y runs from the front face (0) back towards the wearer, and Z points up. The model was checked with CadQuery boolean intersections: the boards, cells, touchpad, optics and cameras clear every printed part, the lids clear the arms, and each arm clears the front and the cover from 0° to 90° of fold.

Not done yet: the shapes are functional rather than styled, and no part has been printed. Expect one or two print iterations once the real optics are measured.

## Self-contained variant (Qualcomm in the arm)

`FRAME_VARIANT=standalone python3 frame.py out_standalone` builds the frame for the self-contained POC
([docs/poc](../../docs/poc/README.md)): the left arm grows to 13 × 40 mm for our Aurora compute carrier with the Qualcomm QCS6490
module (47 × 35 mm) and a 3.8 V cell; the right arm grows to 12 × 34 mm for the I/O carrier, touchpad and Aurora-Nano-U board. One birdbath
optic with a 0.49 in 1080p micro-OLED sits in the left bay; the right bay is left for a second eye later. All parts clear the printed parts (CadQuery intersections, 0.00 mm³). Each arm folds
to 80° on its own; at 90° the taller arms touch the back cover. `render/render_standalone.sh` renders both sides.
