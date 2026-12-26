#!/bin/bash
# Logic area and pre-layout speed of G1 RTL blocks, with two freely available cell libraries:
#   asap7  ASAP7, an academic 7 nm-class kit. A guide for N6. It cannot be manufactured.
#   ihp    IHP SG13G2, a real 130 nm process.
# Memories of 1 kbit and up are left out of the area and listed as macros to be compiled.
# Runs inside the OpenROAD flow image: docker run --rm -v <repo>:/w openroad/orfs /w/g1/syn/area.sh TOP LIB
set -e
top=$1; lib=$2; cd /w/g1/build; mkdir -p syn; out=syn/${top}_$lib
P=/OpenROAD-flow-scripts/flow/platforms
export PATH=$PATH:/OpenROAD-flow-scripts/tools/install/yosys/bin
if [ "$lib" = asap7 ]; then
  N=$P/asap7/lib/NLDM/asap7sc7p5t
  ff=$(ls ${N}_SEQ_RVT_SS_nldm_*.lib)
  libs="$ff $(ls ${N}_{AO,OA,SIMPLE,INVBUF}_RVT_SS_nldm_*.lib.gz)"
  printf 'set_driving_cell BUFx2_ASAP7_75t_R\nset_load 3.9 [all_outputs]\n' > $out.constr
  dont="-dont_use *x1p*_ASAP7* -dont_use *xp*_ASAP7* -dont_use SDF* -dont_use ICG*"
else
  ff=$P/ihp-sg13g2/lib/sg13g2_stdcell_slow_1p08V_125C.lib; libs=$ff
  printf 'set_driving_cell sg13g2_buf_4\nset_load 15 [all_outputs]\n' > $out.constr
  dont="-dont_use sg13g2_lgcp_1 -dont_use sg13g2_sighold -dont_use sg13g2_slgcp_1 -dont_use sg13g2_dfrbp_2"
fi
L=""; for l in $libs; do L="$L -liberty $l"; done
cat > $out.ys <<Y
read_verilog -I../rtl/modem ../rtl/core/*.v ../rtl/bus/*.v ../rtl/periph/*.v ../rtl/npu/*.v ../../rtl/an_mv_engine.v ../rtl/gpu/*.v ../rtl/modem/*.v ../rtl/aurora_g1_soc.v
hierarchy -check -top $top
proc; opt; fsm; opt; memory -nomap; opt
select -set big t:\$mem_v2 r:WR_PORTS>=1 %i r:SIZE>=32 %i
memory_map t:\$mem_v2 @big %d
opt; alumacc; share; opt; techmap; opt
dfflibmap $dont -liberty $ff
abc $dont $L -constr $out.constr -script +strash;ifraig;scorr;dch,-f;map,-B,0.9;topo;buffer,-c,-N,16;upsize;dnsize;stime,-p
opt_clean
tee -o $out.stat.txt stat $L
Y
yosys -q -l $out.log $out.ys
