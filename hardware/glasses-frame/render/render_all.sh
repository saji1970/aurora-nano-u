#!/bin/sh
# Renders the PNGs in ../renders from the STLs in ../out. Needs node + playwright (and `npm i three` here).
set -e
cd "$(dirname "$0")"
O=../out; R=../renders; mkdir -p $R
L='[["assembled/ref_optics","Birdbath optics, both eyes"],["assembled/ref_cameras","Cameras"],["assembled/ref_board_r","I/O carrier + touchpad"],["assembled/ref_board_l","Aurora-Nano-U board"],["assembled/ref_cell_r","501045 cell"],["assembled/ref_cell_l","501045 cell"]]'
enc() { node -e 'console.log(encodeURIComponent(process.argv[1]))' "$1"; }
shot() { node shot.js $O $R/$1.png "$2&dpr=2" > /dev/null; echo "$R/$1.png"; }
shot frame-front34 "view=front34&title=$(enc 'Aurora POC glasses frame')&sub=$(enc '3D-printed front for the dual birdbath optics, RGB camera and privacy LED at right, tracking camera at left')"
shot frame-rear34 "view=rear34&title=$(enc 'Face side')&sub=$(enc 'Back cover with eye windows and nose pads; arm lids screw on from the inside')"
shot frame-xray "view=xray&title=$(enc 'What goes where')&sub=$(enc 'Shells drawn see-through')&labels=$(enc "$L")"
shot frame-exploded "view=exploded&title=$(enc 'Exploded view')&sub=$(enc '10 printed parts, 17 M1.4 screws')"
shot frame-side "view=side&title=$(enc 'Arms, side view')&sub=$(enc 'Board and touchpad in the arm, cell in the ear piece, cable exit under the arm')"
shot frame-front "view=front&title=$(enc 'Front view')&sub=$(enc '152 mm wide, 46 mm tall')"
