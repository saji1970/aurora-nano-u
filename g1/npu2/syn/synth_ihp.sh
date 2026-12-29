#!/usr/bin/env bash
# Size of the NPU2 in IHP SG13G2 (130 nm): Yosys, logic cells and SRAM macros, no
# layout. Needs the IHP PDK and Yosys with the slang front end:
#   docker run --rm -v <repo>:<repo> -v <pdk>:<pdk> -e IHP_PDK=<pdk> openroad/orfs <repo>/g1/npu2/syn/synth_ihp.sh
# DEFINES="+define+..." and RQ, OUT change the variant.
set -euo pipefail
cd "$(dirname "$0")/.."; OUT=${OUT:-build/syn}; RQ=${RQ:-2}; mkdir -p "$OUT"
Y=$(command -v yosys || echo /OpenROAD-flow-scripts/tools/install/yosys/bin/yosys)
L=$IHP_PDK/ihp-sg13g2/libs.ref; STD=$L/sg13g2_stdcell/lib/sg13g2_stdcell_slow_1p08V_125C.lib
R11=$L/sg13g2_sram/lib/RM_IHPSG13_1P_2048x64_c2_bm_bist_slow_1p08V_125C.lib; R6=$L/sg13g2_sram/lib/RM_IHPSG13_1P_64x64_c2_bm_bist_slow_1p08V_125C.lib
cat > "$OUT/synth.ys" <<Y
read_liberty -lib -ignore_miss_dir $STD
read_liberty -lib -ignore_miss_dir $R11
read_liberty -lib -ignore_miss_dir $R6
read_slang --top g1_npu2 -G RQ=$RQ -DIHP_SRAM -DSYNTHESIS --ignore-initial --allow-use-before-declare ../rev1/rtl/g1r1_selftest.sv rtl/g1_npu2_sram.sv rtl/g1_npu2.sv
hierarchy -top g1_npu2
synth -top g1_npu2 -flatten -run begin:fine
synth -top g1_npu2 -noabc -run fine:check
dfflibmap -liberty $STD
abc -liberty $STD -D 15000 -script "+strash;dch;map,{D};topo;buffer,-N,16;upsize,{D};dnsize,{D};stime,-p" -dont_use sg13g2_lgcp_1 -dont_use sg13g2_sighold -dont_use sg13g2_slgcp_1 -dont_use sg13g2_dfrbp_2
setundef -zero
hilomap -hicell sg13g2_tiehi L_HI -locell sg13g2_tielo L_LO
opt_clean -purge
write_verilog -noattr -noexpr -nohex -nodec $OUT/npu2.v
tee -o $OUT/area.txt stat -liberty $STD -liberty $R11 -liberty $R6
Y
"$Y" -m slang -q -l "$OUT/synth.log" "$OUT/synth.ys"
tail -60 "$OUT/area.txt"
