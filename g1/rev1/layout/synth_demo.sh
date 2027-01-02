#!/usr/bin/env bash
# layout/synth_demo.sh: synthesis of ONE small block of the chip (rtl/g1r1_reset.sv), to learn from.
# Same tools and same settings as the whole chip, but seconds instead of half an hour. Needs only Docker.
# Results in build/synth_demo. Explained in docs/synthesis.md.
set -euo pipefail
cd "$(dirname "$0")/.."
O=$PWD/build/synth_demo; mkdir -p "$O/src" "$O/out"
cp rtl/g1r1_reset.sv "$O/src/"
echo 'create_clock -name clk -period 20.833 [get_ports clk]' > "$O/src/demo.sdc"
cat > "$O/src/config.mk" <<'M'
export PLATFORM         = ihp-sg13g2
export DESIGN_NAME      = g1r1_reset
export DESIGN_NICKNAME  = demo
export VERILOG_FILES    = /src/g1r1_reset.sv
export SDC_FILE         = /src/demo.sdc
export CORE_UTILIZATION = 49
# from here on as in layout/config.mk
export SYNTH_HDL_FRONTEND = slang
export SYNTH_HIERARCHICAL = 1
export INFER_CLKGATES   = 1
export INFER_CLKGATES_MIN_NET_SIZE = 8
export POS_CLKGATE_AND_PORTS = sg13g2_lgcp_1 GATE:CLK:GCLK
export LEC_CHECK        = 0
M
# The same work in four slow steps, counting the parts after each
cat > "$O/src/steps.ys" <<'Y'
read_slang -D SYNTHESIS --top g1r1_reset /src/g1r1_reset.sv
hierarchy -check -top g1r1_reset
proc; opt
tee -a /out/steps.txt log "##### 1. read and understood"
tee -a /out/steps.txt stat
synth -flatten -run coarse:fine
tee -a /out/steps.txt log "##### 2. simplified, still whole numbers"
tee -a /out/steps.txt stat
synth -run fine: -noabc; opt -purge
tee -a /out/steps.txt log "##### 3. broken into single bits"
tee -a /out/steps.txt stat
dfflibmap -liberty LIB; abc -liberty LIB; opt_clean -purge
tee -a /out/steps.txt log "##### 4. IHP's parts"
tee -a /out/steps.txt stat -liberty LIB
Y
docker run --rm -v "$O/src:/src:ro" -v "$O/out:/out" -w /OpenROAD-flow-scripts/flow openroad/orfs bash -c '
  set -e; source ../env.sh > /dev/null 2>&1; trap "chmod -R a+rwX /out" EXIT
  rm -rf /out/*
  make DESIGN_CONFIG=/src/config.mk WORK_HOME=/out synth > /out/flow.log 2>&1 || { tail -n 20 /out/flow.log; exit 1; }
  L=$PWD/platforms/ihp-sg13g2/lib/sg13g2_stdcell_typ_1p20V_25C.lib
  sed "s|LIB|$L|g" /src/steps.ys > /tmp/steps.ys; yosys -q -m slang /tmp/steps.ys > /out/steps.log 2>&1 || { tail -n 20 /out/steps.log; exit 1; }
  cp /out/results/ihp-sg13g2/demo/base/1_2_yosys.v /out/netlist.v
  cp /out/reports/ihp-sg13g2/demo/base/synth_stat.txt /out/parts.txt
  cp /out/logs/ihp-sg13g2/demo/base/1_2_yosys.log /out/yosys.log
  yosys -V | tee /out/version.txt'
grep -E 'sg13g2_|Chip area| cells$' "$O/out/parts.txt"
echo "In $O/out: steps.txt (parts after each step), yosys.log, parts.txt, netlist.v (the finished list of parts and wires)"
