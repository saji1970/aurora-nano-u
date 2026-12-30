#!/bin/sh
# Run a command in the KiCad 10 Docker image with this folder mounted
# (for Linux machines without KiCad). The parent is mounted too, because
# makelib.py reads the daughter board's symbol.
# Set MODELS to a folder of KiCad 3D models for renders with parts on them.
# Set KICAD_CFG to a folder holding 10.0/sym-lib-table and 10.0/fp-lib-table
# (copies of KiCad's templates) so ERC/DRC can find the stock libraries.
CFG=""
[ -n "$KICAD_CFG" ] && CFG="-v $KICAD_CFG:/tmp/.config/kicad"
[ -n "$MODELS" ] && CFG="$CFG -v $MODELS:/m3d -e KICAD10_3DMODEL_DIR=/m3d"
UP="$(dirname "$PWD")"
exec docker run --rm -e DRILL="${DRILL:-0.1}" -e LAYERS="${LAYERS:-10}" -u "$(id -u)" -e ORDER -e HOME=/tmp $CFG -v "$UP:$UP" -w "$PWD" kicad/kicad:10.0 "$@"
