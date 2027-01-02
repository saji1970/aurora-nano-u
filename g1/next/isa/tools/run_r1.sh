#!/bin/bash
# run_r1.sh SIM NAME: build/NAME.bin on a simulator of rev 1 (pin-level RAM chips unless SIM is a -fast one)
H=$(cd "$(dirname "$0")/.." && pwd); S=$(realpath "$1"); cd "$H/../../rev1/build"; B=$H/build
"$S" --strap 2 --no-usb --no-modem --load 0x80000000 "$B/$2.bin" --load 0x87FFE000 "$B/$2.sig" --load 0x82000000 "$B/data.bin" --load 0x820FF000 "$B/net.len" \
  --load 0x82100000 ../lang/lang.net --load 0x82500000 "$B/lang8.net" --max-cycles ${MAX:-400000000} > "$B/$2.log" 2>&1; tr -d '\r' < "$B/$2.log"
