#!/bin/sh
# Size of the logic in three open kits, one after the other factory: IHP 130 nm, Nangate 45 nm, ASAP 7 nm. 22 nm lies between the last
# two; its own kit needs an agreement. Before layout, memories left out (they come from the factory's generator). Needs docker.
cd "$(dirname "$0")/.." && mkdir -p build/syn && cp ../eye/rtl/*.sv ../../npu2/rtl/*.sv rtl/*.sv build/syn/
cat > build/syn/box.v <<'V'
(* blackbox *) module g1e_fuses (output [255:0] hash); endmodule
V
P=/OpenROAD-flow-scripts/flow/platforms; A=$P/asap7/lib/NLDM/asap7sc7p5t
one() {  # kit, part, flip-flop library, all libraries. Engine and the rest apart: in one piece the tool takes much longer
    L=""; for l in $4; do L="$L -liberty $l"; done
    if [ $2 = engine ]; then TOP="--top g1_npu2 --blackboxed-module g1_npu2_ram"; else TOP="--top g1e_chip --blackboxed-module g1n_ram --blackboxed-module g1_npu2 --blackboxed-module g1e_fuses"; fi
    cat > build/syn/$1-$2.ys <<Y
plugin -i slang
read_slang --keep-hierarchy $TOP box.v g1n_sha256.sv g1n_gate.sv g1n_eye.sv g1_npu2_sram.sv g1_npu2.sv $(cd rtl; echo *.sv)
synth -flatten -noabc -run begin:check
dfflibmap -liberty $3
abc$L -D 15000 -script "+strash;dch;map,{D};topo;stime,-p"
opt_clean
tee -o $1-$2.txt stat$L
Y
    docker run --rm -v "$PWD/build/syn:/w" -w /w openroad/orfs:latest sh -c "/OpenROAD-flow-scripts/tools/install/yosys/bin/yosys -t $1-$2.ys > $1-$2.log 2>&1" || tail -5 build/syn/$1-$2.log
}
I=$P/ihp-sg13g2/lib/sg13g2_stdcell_typ_1p20V_25C.lib; N=$P/nangate45/lib/NangateOpenCellLibrary_typical.lib; S=${A}_SEQ_RVT_TT_nldm_220123.lib
AA="$S ${A}_SIMPLE_RVT_TT_nldm_211120.lib.gz ${A}_INVBUF_RVT_TT_nldm_220122.lib.gz ${A}_AO_RVT_TT_nldm_211120.lib.gz ${A}_OA_RVT_TT_nldm_211120.lib.gz"
for part in ${PARTS:-rest engine}; do one ihp130 $part $I $I & one nangate45 $part $N $N & one asap7 $part $S "$AA" & wait; done
for k in ihp130 nangate45 asap7; do for part in rest engine; do echo "$k $part: $(grep -h 'Chip area for' build/syn/$k-$part.txt | tail -1)"; done; done
