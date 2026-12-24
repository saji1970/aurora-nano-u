#!/usr/bin/env bash
# Fetch the USB 1.1 host controller: Verilog generated from SpinalHDL's OHCI
# core (MIT licence), as packaged by the LiteX project, at a fixed commit.
# Usage: fetch_usb.sh DIR
set -euo pipefail
DIR="${1:?usage: fetch_usb.sh DIR}"
COMMIT=17c1d3d6548ea267e19aec3cb6d2e64335a1bb2a
[ -f "$DIR/.aurora-$COMMIT" ] && exit 0
mkdir -p "$DIR"
git -C "$DIR" init -q
git -C "$DIR" fetch -q --depth 1 https://github.com/litex-hub/pythondata-misc-usb_ohci.git "$COMMIT"
git -C "$DIR" checkout -q FETCH_HEAD
touch "$DIR/.aurora-$COMMIT"
