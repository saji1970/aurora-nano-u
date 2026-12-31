#!/usr/bin/env bash
# Fetch the CPU core: upstream CVA6 (OpenHW Group, Solderpad 2.0 / Apache-2.0),
# its FPU and its cache, at fixed commits. Usage: fetch_cva6.sh DIR
set -euo pipefail
DIR="${1:?usage: fetch_cva6.sh DIR}"
CVA6_COMMIT=bc70d82da186048a64b95060fb22f388895a2909
[ -f "$DIR/.aurora-$CVA6_COMMIT-4" ] && exit 0
DIR="$(mkdir -p "$DIR" && cd "$DIR" && pwd)"
git -C "$DIR" init -q
git -C "$DIR" fetch -q --depth 1 https://github.com/openhwgroup/cva6.git "$CVA6_COMMIT"
git -C "$DIR" checkout -q -f FETCH_HEAD
# the submodule commits are recorded in the CVA6 commit itself
git -C "$DIR" submodule update -q --init --depth 1 core/cvfpu core/cache_subsystem/hpdcache corev_apu/riscv-dbg
git -C "$DIR/core/cvfpu" submodule update -q --init --depth 1 --recursive
# upstream keeps this cache fix as a patch next to the submodule
git -C "$DIR/core/cache_subsystem/hpdcache" checkout -q .     # when run again over an older copy
git -C "$DIR/core/cache_subsystem/hpdcache" apply "$DIR/verif/patches/hpdcache-bufferable-attribute.patch"
# its simulation-only log of every instruction fills the disk on a Linux boot
sed -i '/mock tracer for Verilator/{n;s/`else/`elsif AURORA_CVA6_TRACE/}' "$DIR/core/cva6_pipeline.sv"
grep -q AURORA_CVA6_TRACE "$DIR/core/cva6_pipeline.sv"
# the events of the performance counters pass a register: they came straight from the data cache and
# were the slowest path of the chip. A counter is one clock behind now
P="$DIR/core/perf_counters.sv"
sed -i -e 's/if ((events\[i\]) == 1 \&\& /if ((events_q[i]) == 1 \&\& /' \
  -e 's/^  always_comb begin : generic_counter/  logic [MHPMCounterNum:1] events_q;\n  always_ff @(posedge clk_i or negedge rst_ni)\n    if (!rst_ni) events_q <= '"'0"';\n    else for (int unsigned i = 1; i <= MHPMCounterNum; i++) events_q[i] <= events[i];\n\n&/' "$P"
[ "$(grep -c events_q "$P")" = 4 ]
touch "$DIR/.aurora-$CVA6_COMMIT-4"
