#!/bin/sh
# Renders ../renders/poc-assembly.png: the POC glasses with our boards (textured from their KiCad renders),
# the waveguide display (size estimated), camera and battery bays. Needs `npm i three` here and the STLs in ../out.
set -e
cd "$(dirname "$0")"
python3 ../../../docs/poc/make_textures.py tex
enc() { node -e 'console.log(encodeURIComponent(process.argv[1]))' "$1"; }
L='[["wg","<b>Waveguide display</b> (right eye)",-40,-150],["eng","Display projector",-90,70],["ref_cameras","Camera bays",0,-40],["ref_board_r","<b>I/O carrier</b> (our PCB) behind the touchpad",0,-60],["ref_touchpad","<b>Temple touchpad</b> (our flex, IQS7211E)",0,70],["ref_cell_r","501045 battery bay",-20,60],["ref_board_l","<b>Aurora-Nano-U board</b> (our chip)",0,-40],["pod","<b>Clip-on pod</b>: display HDMI board, Pico, USB hub",40,-120]]'
node shot.js ../out ../renders/poc-assembly.png "page=poc.html&view=right&dpr=2&labels=$(enc "$L")" > /dev/null
echo ../renders/poc-assembly.png
