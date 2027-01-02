#!/usr/bin/env bash
# layout7/same_plic.sh [FILE]: proves with Yosys and ABC that layout7/plic.sv does the same as rtl/g1r1_plic.sv:
# from any equal contents of their registers, every output and every next register value is equal.
set -euo pipefail
cd "$(dirname "$0")/.."; OTHER=$(readlink -f "${1:-layout7/plic.sv}"); O=$(mktemp)
docker run --rm -v "$PWD:$PWD:ro" -v "$OTHER:/other.sv:ro" -w "$PWD" "${IMAGE:-openroad/orfs}" bash -c '
  source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1; mkdir /tmp/p; n=0
  for f in rtl/g1r1_plic.sv /other.sv; do n=$((n + 1))
    yosys -q -m slang -p "read_slang --top g1r1_plic $f; flatten; proc; memory; techmap; dffunmap; setundef -zero; simplemap; opt_clean; rename -wire; splitnets -ports; expose -evert-dff -dff; opt_clean -purge; rename g1r1_plic p$n; write_rtlil /tmp/p/$n.il"
  done
  yosys -p "read_rtlil /tmp/p/1.il; read_rtlil /tmp/p/2.il; miter -equiv -flatten p1 p2 m; hierarchy -top m; setundef -zero; techmap; opt_clean; aigmap; stat; write_aiger /tmp/p/m.aig" > /tmp/p/m.log || tail -3 /tmp/p/m.log
  timeout 600 yosys-abc -c "&r /tmp/p/m.aig; &ps; &cec -m"' > "$O"
tail -2 "$O"; grep -q "Networks are equivalent" "$O"
