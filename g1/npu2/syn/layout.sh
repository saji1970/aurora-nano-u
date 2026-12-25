#!/usr/bin/env bash
# Trial layout with OpenROAD-flow-scripts, inside its Docker image. Usage:
#   docker run ... -e IHP_PDK=... openroad/orfs <repo>/g1/npu2/syn/layout.sh [make target, default: finish]
set -euo pipefail
export NPU2="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$NPU2/build/layout"
cd /OpenROAD-flow-scripts/flow
make DESIGN_CONFIG="$NPU2/syn/layout/config.mk" WORK_HOME="$NPU2/build/layout" NUM_CORES="${CORES:-3}" "${1:-finish}"
