#!/usr/bin/env bash
# The open tools for the board build, into $T (default /work): LiteX and LiteDRAM, openXC7's nextpnr with the
# chip database of the 325T, and prjxray for the bitstream file. Then the two LiteDRAM cores in build/fpga.
# Ubuntu: python3-venv cmake ninja-build meson libboost-all-dev libeigen3-dev gcc-riscv64-unknown-elf. About 10 minutes.
set -euo pipefail
cd "$(dirname "$0")/../.."; R=$PWD; T=${T:-/work}; mkdir -p "$T" build/fpga; cd "$T"
get() { [ -d "$(basename "$1")" ] || { git init -q "$(basename "$1")"; git -C "$(basename "$1")" fetch -q --depth 1 https://github.com/"$1" "$2"; git -C "$(basename "$1")" checkout -q FETCH_HEAD; git -C "$(basename "$1")" submodule update -q --init --recursive --depth 1; }; }
get enjoy-digital/litex 71ac211488fbd5edb8a544b5992269db70602b90
get enjoy-digital/litedram 04a7bba07a22175eeeaec59ce6735cf8d4518d87
get litex-hub/pythondata-software-picolibc 6a13ccce7c575b32c102dd9dc52178505b81fe39
get litex-hub/pythondata-software-compiler_rt 6eb76609c9627bf26635e57c63fb22cda7115887
get litex-hub/pythondata-cpu-vexriscv 642ecfed1c84460555d6d803d660cc60cfc1ecb6
get openXC7/nextpnr 58b4bc57a0855066ed1ae688689abeefc10389b8
get openXC7/prjxray-db 50b40e3080cbfecf8aaefda49e73617c5d50f18b
get openXC7/prjxray 1c07cbb2f2c985b730c84798a53e196557bacfa8
[ -d venv ] || python3 -m venv venv
venv/bin/pip -q install migen pyyaml packaging requests pyserial meson ninja fasm simplejson intervaltree sortedcontainers setuptools
for r in litex litedram pythondata-software-picolibc pythondata-software-compiler_rt pythondata-cpu-vexriscv; do venv/bin/pip -q install --no-deps -e $r; done
if [ ! -x nextpnr/build/nextpnr-himbaechel ]; then
  cmake -S nextpnr -B nextpnr/build -G Ninja -DARCH=himbaechel -DHIMBAECHEL_UARCH=xilinx -DBUILD_GUI=OFF -DBUILD_PYTHON=OFF -DBUILD_TESTS=OFF \
    -DUSE_OPENMP=ON -DCMAKE_BUILD_TYPE=Release -DHIMBAECHEL_PRJXRAY_DB="$T/prjxray-db" -DHIMBAECHEL_XILINX_DEVICES=
  ninja -C nextpnr/build nextpnr-himbaechel bbasm
fi
if [ ! -f chipdb/xc7k325t.bin ]; then
  mkdir -p chipdb
  python3 nextpnr/himbaechel/uarch/xilinx/gen/xilinx_gen.py --xray prjxray-db/kintex7 --device xc7k325t --bba chipdb/k.bba
  nextpnr/build/bba/bbasm -l chipdb/k.bba chipdb/xc7k325t.bin; rm chipdb/k.bba
fi
[ -x prjxray/build/tools/xc7frames2bit ] || { cmake -S prjxray -B prjxray/build -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5; make -C prjxray/build -j4 xc7frames2bit; }

# the controller for the board, with its own small processor that calibrates the memory, and the one for simulation
cd "$R/build/fpga"; export PATH="$T/venv/bin:$PATH"; Y=$R/fpga/k7325t/litedram.yml
python3 -m litedram.gen "$Y" --name litedram_k7 --output-dir litedram_k7 --no-compile-gateware
cp "$T/pythondata-cpu-vexriscv/pythondata_cpu_vexriscv/verilog/VexRiscv_Min.v" .
sed 's/"cpu": .*/"cpu": None,/; /cpu_variant/d; /integrated_sram/d; /"uart"/d' "$Y" > sim.yml
python3 -m litedram.gen sim.yml --sim --name litedram_sim --output-dir litedram_sim --no-compile-gateware || test -s litedram_sim/gateware/litedram_sim.v
