#!/bin/bash
# synth.sh NAME TOP FILES...  : cell area of one core tile in IHP 130 nm, memories left out
N=$1; T=$2; shift 2; Y=/OpenROAD-flow-scripts/tools/install/yosys/bin/yosys; L=/OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2/lib/sg13g2_stdcell_typ_1p20V_25C.lib
mkdir -p /work/syn; cd /work/syn
cat > $N.ys <<Q
read_slang --keep-hierarchy --top $T --allow-use-before-declare --ignore-assertions --ignore-initial -D SYNTHESIS $*
hierarchy -top $T
synth -top $T -run begin:fine
opt -fast
memory_map
opt -undriven -fine
techmap
opt -fast
dfflibmap -liberty $L
abc -liberty $L
opt_clean
tee -o $N.stat stat -hierarchy -liberty $L
Q
$Y -m slang -q -l $N.log $N.ys; tail -40 $N.stat
