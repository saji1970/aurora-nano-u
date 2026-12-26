#!/bin/bash
# run.sh CONFIG ELF NAME LAT BPC PIPE
cd /work/chipyard/sims/verilator; export LD_LIBRARY_PATH=/work/env/riscv-tools/lib:/work/env/lib
AURORA_MEM_LAT=$4 AURORA_MEM_BPC=$5 AURORA_MEM_PIPE=$6 ./simulator-chipyard.harness-Aurora$1Config +permissive +max-cycles=200000000 +loadmem=/work/bench/$2 +permissive-off /work/bench/$2 </dev/null > /work/log/run-$1-$3.txt 2>&1; echo "exit $?" >> /work/log/run-$1-$3.txt
