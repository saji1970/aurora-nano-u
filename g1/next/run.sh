#!/bin/bash
# run.sh CONFIG ELF NAME LAT BPC PIPE
F=$2; [ -f "$F" ] || F=/work/bench/$2
cd /work/chipyard/sims/verilator; export LD_LIBRARY_PATH=/work/env/riscv-tools/lib:/work/env/lib
AURORA_MEM_LAT=$4 AURORA_MEM_BPC=$5 AURORA_MEM_PIPE=$6 stdbuf -oL ./simulator-chipyard.harness-Aurora$1Config +permissive +verbose +verilator+error+limit+20 +max-cycles=200000000 +loadmem=$F +permissive-off $F </dev/null > /work/log/run-$1-$3.txt 2>&1; echo "exit $?" >> /work/log/run-$1-$3.txt
