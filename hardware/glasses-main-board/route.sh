#!/bin/sh
# Place, route with Freerouting in Docker (offline), close what it left open, finish. Usage: ./route.sh [passes]
# Works on the board described by parts.py and circuit.py in the folder it is run in.
set -e
D="$(cd "$(dirname "$0")" && pwd)"
kicad() { "$D/run.sh" python3 "$D/$@"; }
kicad place.py
rm -f route/closed.txt
kicad route.py export
T=$(mktemp -d) && chmod 777 "$T" && cp route/board.dsn "$T/a.dsn"
docker run --rm --name "${NAME:-glasses-route}" --network none -v "$T:/w" --entrypoint java ghcr.io/freerouting/freerouting:nightly \
  -jar /app/freerouting-executable.jar -de /w/a.dsn -do /w/a.ses -mp "${1:-30}" \
  --router.optimizer.enabled=false --gui.enabled=false --user_data_path=/w > route/log.txt 2>&1
cp "$T/a.ses" route/board.ses
kicad route.py import
g++ -O3 -std=c++17 -o route/close "$D/close.cpp" && ./route/close
kicad route.py finish
