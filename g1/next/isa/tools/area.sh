#!/bin/bash
# area.sh LIBERTY_TYP LIBERTY_SLOW: size of the three instructions in IHP 130 nm (logic synthesis, before layout) and the
# delay of the slowest path in the slow corner without wires. Needs yowasp-yosys (pip).
H=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$H/build/syn"; cd "$H/build/syn"; Y=${YOSYS:-yowasp-yosys}
cp "$1" typ.lib; cp "$2" slow.lib; cp "$H"/rtl/g1x_ops.sv .
for op in all blend diff dot8; do
  # a build with one instruction: the others are never asked for, so their logic goes
  case $op in all) W=;; blend) W=0;; diff) W=1;; dot8) W=2;; esac
  if [ -n "$W" ]; then echo "module one(input clk, rst_n, v, input [63:0] a, b, output vo, output [63:0] y); g1x_ops u(clk, rst_n, v, 2'd$W, a, b, vo, y); endmodule" > one.sv; T=one; else echo "module one; endmodule" > one.sv; T=g1x_ops; fi
  $Y -q -p "read_slang --threads 1 --top $T g1x_ops.sv one.sv; synth -flatten -top $T; dfflibmap -liberty typ.lib; abc -liberty typ.lib; opt_clean; tee -o $op.stat stat -liberty typ.lib" >$op.log 2>$op.err || cat $op.err
  echo "$op: $(grep -E 'Chip area' $op.stat)"
done
$Y -p "read_slang --threads 1 --top g1x_ops g1x_ops.sv; synth -flatten -top g1x_ops; dfflibmap -liberty slow.lib; abc -liberty slow.lib -script +strash;dch;map,-B,0.9;topo;buffer,-c;upsize;dnsize;stime,-p" > delay.log 2>&1
grep -oE "Delay *= *[0-9.]+ ps" delay.log | tail -1
