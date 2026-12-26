#!/usr/bin/env bash
# After changing files in build/chip/g1/rev1: write the differences from rev 1
# back to chip/rev1.patch. New files belong in chip/new and are not written back.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; cd "$HERE/../.."
git ls-files rev1 | while read -r f; do
  diff -u --label "a/${f#rev1/}" --label "b/${f#rev1/}" "$f" "npu2/build/chip/g1/$f" || [ $? = 1 ]
done > "$HERE/rev1.patch"
grep -c '^@@' "$HERE/rev1.patch"
