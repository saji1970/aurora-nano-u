#!/bin/sh
# Renders the self-contained POC (QCS6490 in the left arm): ../renders/poc-standalone-right.png and -left.png.
# Needs `npm i three` here and the STLs from `FRAME_VARIANT=standalone python3 ../frame.py ../out_standalone`.
set -e
cd "$(dirname "$0")"
python3 ../../../docs/poc/make_textures.py tex
enc() { node -e 'console.log(encodeURIComponent(process.argv[1]))' "$1"; }
R='[["plain","Plain lens, right eye",-40,-150],["ref_cameras","IMX577 camera (right bay)",-250,120],["ref_board_r","<b>I/O carrier</b> (our PCB) behind the touchpad",0,-70],["ref_touchpad","<b>Temple touchpad</b> (our flex)",-40,10],["ref_board_l","<b>Aurora-Nano-U board</b> (our chip)",0,60],["ref_cell_r","501045 cell",-20,50]]'
L='[["ref_som","<b>Qualcomm QCS6490 SoM</b> (Lantronix)",0,-40],["ref_compute","<b>Aurora compute carrier</b> (our PCB, to design)",0,70],["ref_arm_cell","Battery, 3.8 V",0,-60],["ref_cell_l","501045 cell",20,40],["birdbath","<b>1080p micro-OLED + birdbath optic</b> (left eye)",0,-20]]'
node shot.js ../out_standalone ../renders/poc-standalone-right.png "page=poc.html&variant=standalone&view=right&dpr=2&labels=$(enc "$R")" > /dev/null
node shot.js ../out_standalone ../renders/poc-standalone-left.png "page=poc.html&variant=standalone&view=left&dpr=2&labels=$(enc "$L")" > /dev/null
echo ../renders/poc-standalone-right.png ../renders/poc-standalone-left.png
