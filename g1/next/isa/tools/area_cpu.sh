#!/bin/bash
# area_cpu.sh NAME CVXIF ZKN LIBERTY: logic of the whole processor in IHP 130 nm, memories left out, about 20 minutes each.
#   base 0 0 (rev 1), x 1 0 (with the glasses instructions, after `make chip`), zkn 0 1 (standard encryption instructions)
set -e; H=$(cd "$(dirname "$0")/.." && pwd); L=$(realpath "$4")
R=$(realpath $H/../../rev1); S=$H/build/syn; mkdir -p $S/$1; cd $S/$1
sed -e "s/FpgaEn: bit'(1)/FpgaEn: bit'(0)/; s/CvxifEn: bit'(0)/CvxifEn: bit'($2)/; s/ZKN: bit'(0)/ZKN: bit'($3)/" $R/rtl/g1r1_cva6_config_pkg.sv > cfg.sv
if [ $2 = 1 ]; then cp $H/build/g1r1_cpu.sv cpu.sv; X="$H/rtl/g1x_ops.sv $H/rtl/g1x_cvxif.sv"; else cp $R/rtl/g1r1_cpu.sv cpu.sv; X=; fi
grep -v "riscv-dbg\|behav/hpdcache_sram" $R/build/cva6.f | sed "s#^.*g1r1_cva6_config_pkg.sv#$PWD/cfg.sv#" > f.f
python3 - "$R/build/cva6/core/cache_subsystem/hpdcache/rtl/src/common/macros/behav" $S/stub.sv <<'P'
import sys
o = ""                                      # empty stand-ins for the two memory blocks
for n in ("hpdcache_sram_1rw", "hpdcache_sram_wbyteenable_1rw"):
    s = open(f"{sys.argv[1]}/{n}.sv").read(); i = s.index("module " + n)
    o += "(* blackbox *)\n" + s[i:s.index(");", s.index("input", i)) + 2] + "\nendmodule\n"
open(sys.argv[2], "w").write(o)
P
cat > s.ys <<Q
read_slang --threads 1 --keep-hierarchy --top g1r1_cpu --allow-use-before-declare --ignore-assertions --ignore-initial -D SYNTHESIS -f f.f $S/stub.sv $X cpu.sv
hierarchy -top g1r1_cpu
synth -top g1r1_cpu -flatten
dfflibmap -liberty $L
abc -liberty $L
opt_clean
tee -o stat.txt stat -liberty $L
Q
${YOSYS:-yowasp-yosys} -q -l log.txt s.ys > out.txt 2>&1; echo "$1 $?"; grep "Chip area" stat.txt
