#!/usr/bin/env bash
# layout/ring.sh: checks the pad ring alone, without the core, in a few minutes: places the
# pads, connects the supply ring and tests that it reaches every pad, then runs the rules IHP
# requires before manufacturing (its "minimum" set, without the metal density rules).
# Needs Docker with openroad/orfs and hpretl/iic-osic-tools. Results in $WORK.
set -euo pipefail
cd "$(dirname "$0")/.."; R=$PWD; WORK=${WORK:-/work/ring}; mkdir -p "$WORK/drc"; chmod 777 "$WORK/drc"
python3 - rtl/g1r1_chip.sv > "$WORK/ring.v" <<'P'
# the pads of the chip and one cell
import re, sys
s = re.sub(r"`ifdef AURORA_SIM_PADS.*?`endif\n", "", open(sys.argv[1]).read(), flags=re.S)
head = s[s.index("module g1r1_chip"):s.index("// ----")]
ports = [(d, n) for d, l in re.findall(r"^\s*(input|output|inout)\s+wire (.+)$", head, re.M) for n in re.findall(r"\w+", l)]
print(f"module g1r1_chip ({', '.join(n for _, n in ports)});")
for d, n in ports: print(f"  {d} {n};")
print("  wire t;\n  sg13g2_buf_1 u_core (.A(t));")
for c, i, p in re.findall(r"(sg13g2_IOPad\w+)\s+(pad_\w+) \(\.pad\((\w+)\)", s): print(f"  {c} {i} (.pad({p}));")
for c, l in re.findall(r"(sg13g2_IOPad\w+) (pwr_[^;]*);", s):
    for i in re.findall(r"pwr_\w+", l): print(f"  {c} {i} ();")
print("endmodule")
P
area() { sed -n "s/^export $1 *= *//p" layout/chip.mk; }
cat > "$WORK/ring.tcl" <<T
set P \$::env(PLATFORM_DIR)
foreach l {sg13g2_tech sg13g2_stdcell sg13g2_io bondpad_70x70} { read_lef \$P/lef/\$l.lef }
read_liberty \$P/lib/sg13g2_stdcell_typ_1p20V_25C.lib
read_liberty \$P/lib/sg13g2_io_typ_1p2V_3p3V_25C.lib
read_verilog $WORK/ring.v
link_design g1r1_chip
initialize_floorplan -die_area "$(area DIE_AREA)" -core_area "$(area CORE_AREA)" -site CoreSite
source \$P/make_tracks.tcl
source $R/layout/global_connect.tcl
source $R/layout/footprint.tcl
global_connect
source $R/layout/pdn.tcl
pdngen
check_power_grid -net VDD -dont_require_terminals
check_power_grid -net VSS -dont_require_terminals
write_def $WORK/ring.def
T
docker run --rm -v "$R:$R:ro" -v "$WORK:$WORK" -e REV1="$R" -e WORK="$WORK" openroad/orfs bash -c '
  source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1; cd /OpenROAD-flow-scripts/flow; export PLATFORM_DIR=$PWD/platforms/ihp-sg13g2 P=platforms/ihp-sg13g2 FOOTPRINT_TCL=x
  export IO_BONDPAD_SIZE=70 IO_BONDPAD_NAME=bondpad_70x70 IO_SEALRING_OFFSET=70 IO_LENGTH=180 IO_WIDTH=80
  export IO_FILLER_CELLS="$(echo sg13g2_Filler{10000,4000,2000,1000,400,200})"
  openroad -exit -no_splash $WORK/ring.tcl > $WORK/ring.log 2>&1; grep "^ring\|PSM\|ERROR" $WORK/ring.log
  F=$PLATFORM_DIR; L=; for l in tech stdcell io; do L="$L<lef-files>$F/lef/sg13g2_$l.lef</lef-files>"; done
  sed "s,<lef-files>.*</lef-files>,$L<lef-files>$F/lef/bondpad_70x70.lef</lef-files>,;s,<map-file>.*</map-file>,<map-file>$F/sg13g2.map</map-file>," $P/sg13g2.lyt > /tmp/k.lyt
  python3 util/def2stream.py --design-name=g1r1_chip --in-def=$WORK/ring.def --in-files="$F/gds/sg13g2_stdcell.gds $F/gds/sg13g2_io.gds $F/gds/bondpad_70x70.gds" \
    --out-file=$WORK/ring.gds --tech-file=/tmp/k.lyt --layer-map=$F/sg13g2.map > $WORK/gds.log 2>&1'
layout/drc.sh "$WORK/ring.gds" "$WORK/drc" --minimum_drc --no_density
