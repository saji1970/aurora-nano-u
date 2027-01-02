#!/usr/bin/env bash
# Fetch the CPU core: upstream CVA6 (OpenHW Group, Solderpad 2.0 / Apache-2.0),
# its FPU and its cache, at fixed commits. Usage: fetch_cva6.sh DIR
set -euo pipefail
DIR="${1:?usage: fetch_cva6.sh DIR}"
CVA6_COMMIT=bc70d82da186048a64b95060fb22f388895a2909
[ -f "$DIR/.aurora-$CVA6_COMMIT-7" ] && exit 0
DIR="$(mkdir -p "$DIR" && cd "$DIR" && pwd)"
git -C "$DIR" init -q
git -C "$DIR" fetch -q --depth 1 https://github.com/openhwgroup/cva6.git "$CVA6_COMMIT"
git -C "$DIR" checkout -q -f FETCH_HEAD      # also undoes the changes below of an earlier run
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
# An instruction address that misses the instruction TLB goes to the shared TLB one clock later. In the same clock, the path from the
# data cache through the next instruction address and both TLBs is too long. The address space and the mode are still those of the
# clock in which the shared TLB is read. A fault at the end of a walk only counts for the page that was walked (the walk may have started for an address that is no longer wanted).
# The answer of an atomic instruction also passes a register: it told the commit stage in the clock of the cache's hit to go on and to
# flush the fetch unit, and was the slowest path of the chip. The commit stage and the buffer of that instruction wait for it anyway
python3 - "$DIR/core" <<'P'
import sys
name = sys.argv[1] + "/cva6_mmu/cva6_mmu.sv"
s = open(name).read()
def put(a, b):
    global s
    assert s.count(a) == 1, a
    s = s.replace(a, b)
if "itlb_miss_q" not in s:
    put("  assign new_ptw_req =",
        "  logic itlb_miss_q;\n"
        "  always_ff @(posedge clk_i or negedge rst_ni)\n"
        "    if (!rst_ni) itlb_miss_q <= 1'b0;\n"
        "    else itlb_miss_q <= itlb_lu_access && !itlb_lu_hit;\n"
        "  assign new_ptw_req =")
    put("walking_instr && !new_fetch_req && !aborted_ptw_req)",
        "walking_instr && !new_fetch_req && !aborted_ptw_req &&\n          update_vaddr[CVA6Cfg.VLEN-1:12] == fetch_vaddr_prev[CVA6Cfg.VLEN-1:12])")
    put("      .itlb_access_i(itlb_lu_access),\n      .itlb_hit_i   (itlb_lu_hit),\n      .itlb_vaddr_i (fetch_areq_i.fetch_vaddr),\n",
        "      .itlb_access_i(itlb_miss_q),\n      .itlb_hit_i   (1'b0),\n      .itlb_vaddr_i (fetch_vaddr_prev),\n")
    open(name, "w").write(s)
name = sys.argv[1] + "/cache_subsystem/cva6_hpdcache_if_adapter.sv"
s = open(name).read()
if "amo_valid_q" not in s:
    put("      assign ypb_amo_rsp_o.rvalid = ypb_amo_valid;\n",
        "      logic amo_valid_q;\n      logic [CVA6Cfg.XLEN-1:0] amo_rdata_q;\n"
        "      always_ff @(posedge clk_i or negedge rst_ni)\n"
        "        if (!rst_ni) amo_valid_q <= 1'b0;\n"
        "        else amo_valid_q <= ypb_amo_valid;\n"
        "      always_ff @(posedge clk_i) if (ypb_amo_valid) amo_rdata_q <= hpdcache_rsp_i.rdata;\n"
        "      assign ypb_amo_rsp_o.rvalid = amo_valid_q;\n")
    put("      assign ypb_amo_rsp_o.rdata = hpdcache_rsp_i.rdata;\n", "      assign ypb_amo_rsp_o.rdata = amo_rdata_q;\n")
    open(name, "w").write(s)
P
touch "$DIR/.aurora-$CVA6_COMMIT-7"
