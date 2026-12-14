#!/bin/sh
# Run a command in the KiCad 10 Docker image with this folder mounted
# (for Linux machines without KiCad). Set KICAD_CFG to a folder holding
# 10.0/sym-lib-table and 10.0/fp-lib-table (copies of KiCad's templates)
# so ERC/DRC can find the stock libraries.
CFG=""
[ -n "$KICAD_CFG" ] && CFG="-v $KICAD_CFG:/tmp/.config/kicad"
exec docker run --rm -u "$(id -u)" -e HOME=/tmp $CFG -v "$PWD:$PWD" -w "$PWD" kicad/kicad:10.0 "$@"
