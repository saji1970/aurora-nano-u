#!/bin/bash
# run_boom.sh ELF NAME LAT BPC PIPE: a job on the Chipyard chip. RAM like rev 1's: 14 2 0, like LPDDR: 100 8 1 (see ../slow-memory.patch)
F=$(realpath "$1"); L=$(dirname "$F")/boom-$2.log; source ${CYENV:-/work/env.sh}; cd ${CHIPYARD:-/work/chipyard}/sims/verilator
AURORA_MEM_LAT=$3 AURORA_MEM_BPC=$4 AURORA_MEM_PIPE=$5 stdbuf -oL ./simulator-chipyard.harness-AuroraBoomGlassesConfig +permissive +max-cycles=200000000 +loadmem=$F +permissive-off $F < /dev/null > $L 2>&1; echo "exit $?" >> $L
