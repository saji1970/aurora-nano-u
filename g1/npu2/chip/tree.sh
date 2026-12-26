#!/usr/bin/env bash
# A working copy of rev 1 with the NPU2 inside: build/chip/g1/rev1.
# rev 1 itself is never changed. The copy is the committed rev 1 plus chip/new
# (new files) plus chip/rev1.patch (changes to existing files).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; NPU2="$(dirname "$HERE")"; G1="$(dirname "$NPU2")"; ROOT="$(dirname "$G1")"
T="$NPU2/build/chip"; R="$T/g1/rev1"
mkdir -p "$R" "$T/rtl"
S="$(mktemp -d)"; trap 'rm -rf "$S"' EXIT
git -C "$ROOT" ls-files -z g1/rev1 | (cd "$ROOT" && tar c --null -T -) | tar x -C "$S"
patch -s -p1 -d "$S/g1/rev1" < "$HERE/rev1.patch"
cp -r "$HERE/new/." "$S/g1/rev1/"
cp "$NPU2"/rtl/*.sv "$S/g1/rev1/rtl/"
rsync -rlpc --delete --exclude /build "$S/g1/rev1/" "$R/"     # unchanged files keep their time, so make stays quick
for d in rtl scripts; do ln -sfn "$G1/$d" "$T/g1/$d"; done
ln -sfn "$ROOT/rtl/an_mv_engine.v" "$T/rtl/an_mv_engine.v"
