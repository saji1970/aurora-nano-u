#!/bin/bash
# build_chip.sh OUT [fast]: rev 1's simulator with the glasses instructions added to its CVA6. Rev 1's own
# files are only read: the changed processor wrapper and configuration are written to OUT. "fast" uses the
# quick stand-in for the RAM chips. Needs `make sim` (or sim-fast) in g1/rev1 once, for CVA6 and the boot ROM.
set -euo pipefail
H=$(cd "$(dirname "$0")/.." && pwd); R=$H/../../rev1; mkdir -p "$1"; O=$(cd "$1" && pwd); cd "$R"
sed -e 's/CvxifEn: bit.(0)/CvxifEn: bit'"'"'(1)/; s/ZKN: bit.(0)/ZKN: bit'"'"'(1)/' rtl/g1r1_cva6_config_pkg.sv > "$O/g1r1_cva6_config_pkg.sv"
python3 - rtl/g1r1_cpu.sv "$O/g1r1_cpu.sv" <<'P'
import sys
s = open(sys.argv[1]).read()
def once(a, b):
    global s
    assert s.count(a) == 1, a
    s = s.replace(a, b)
once(".cvxif_req_o   (),", ".cvxif_req_o   (x_req),"); once(".cvxif_resp_i  ('0),", ".cvxif_resp_i  (x_resp),")
once("    noc_req_t  req;\n", """    // the glasses instructions, g1/next/isa
    localparam type readregflags_t = `READREGFLAGS_T(Cfg);
    localparam type writeregflags_t = `WRITEREGFLAGS_T(Cfg);
    localparam type id_t = `ID_T(Cfg);
    localparam type hartid_t = `HARTID_T(Cfg);
    localparam type x_compressed_req_t = `X_COMPRESSED_REQ_T(Cfg, hartid_t);
    localparam type x_compressed_resp_t = `X_COMPRESSED_RESP_T(Cfg);
    localparam type x_issue_req_t = `X_ISSUE_REQ_T(Cfg, hartid_t, id_t);
    localparam type x_issue_resp_t = `X_ISSUE_RESP_T(Cfg, writeregflags_t, readregflags_t);
    localparam type x_register_t = `X_REGISTER_T(Cfg, hartid_t, id_t, readregflags_t);
    localparam type x_commit_t = `X_COMMIT_T(Cfg, hartid_t, id_t);
    localparam type x_result_t = `X_RESULT_T(Cfg, hartid_t, id_t, writeregflags_t);
    localparam type cvxif_req_t = `CVXIF_REQ_T(Cfg, x_compressed_req_t, x_issue_req_t, x_register_t, x_commit_t);
    localparam type cvxif_resp_t = `CVXIF_RESP_T(Cfg, x_compressed_resp_t, x_issue_resp_t, x_result_t);
    cvxif_req_t  x_req;
    cvxif_resp_t x_resp;
    g1x_cvxif #(.req_t(cvxif_req_t), .resp_t(cvxif_resp_t), .id_t(id_t)) u_glasses (.clk, .rst_n, .req_i(x_req), .resp_o(x_resp));

    noc_req_t  req;
""")
open(sys.argv[2], "w").write(s)
P
sed "s#^.*rtl/g1r1_cva6_config_pkg.sv#$O/g1r1_cva6_config_pkg.sv#" build/cva6.f > "$O/cva6.f"
grep -q "$O/g1r1_cva6" "$O/cva6.f"
V=""; [ "${2:-}" = fast ] && V="-GHYPERRAM=0 -CFLAGS -DFAST_RAM"
RTL=$(make -s print-rtl | sed "s#rtl/g1r1_cpu.sv#$O/g1r1_cpu.sv#")
verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK \
  --top-module g1r1_sim_top --Mdir "$O/obj${2:-}" -o "$O/isasim${2:+-$2}" $V -CFLAGS -march=native -CFLAGS "$(pkg-config --cflags slirp)" -LDFLAGS "$(pkg-config --libs slirp)" \
  --compiler clang -MAKEFLAGS "CXX=clang++ LINK=clang++ OPT_FAST=-O3 OPT_SLOW=-O1" \
  build/cva6/verilator_config.vlt -f "$O/cva6.f" "$H/rtl/g1x_ops.sv" "$H/rtl/g1x_cvxif.sv" $RTL sim/g1r1_mem_dpi.sv sim/g1r1_sim_top.sv "$PWD/sim/g1r1_tb.cpp" > "$O/build${2:-}.log" 2>&1 || { grep -E 'rror' "$O/build${2:-}.log" | head; exit 1; }
echo "built $O/isasim${2:+-$2}"
