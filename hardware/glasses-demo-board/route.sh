#!/bin/sh
# Route with Freerouting in Docker (offline), then import. Usage: ./route.sh [passes]
P=kicad/aurora_demo_board
T=$(mktemp -d) && chmod 777 "$T" && cp $P.dsn "$T/a.dsn"
docker run --rm --network none -v "$T:/w" --entrypoint java ghcr.io/freerouting/freerouting:nightly \
  -jar /app/freerouting-executable.jar -de /w/a.dsn -do /w/a.ses -mp "${1:-60}" \
  --router.optimizer.enabled=false --gui.enabled=false --user_data_path=/w
cp "$T/a.ses" $P.ses && ./run.sh python3 build.py import
