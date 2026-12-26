#!/bin/bash
# simq.sh CONFIG... : Verilog, then a fast simulator (no TileLink checkers, clang)
source /work/env.sh; cd /work/chipyard/sims/verilator
for c in "$@"; do
  [ $c = AuroraQuadBoomGemmini ] && T=2 || T=1
  make verilog CONFIG=${c}Config > /work/log/elab-$c.log 2>&1 || { echo "$c elab FAIL" >> /work/log/simq.txt; continue; }
  make -j4 CONFIG=${c}Config VERILATOR_THREADS=$T VERILATOR_OPT_FLAGS="-O3 --x-assign fast --x-initial fast --noassert --output-split 20000 --compiler clang" CXX=/usr/bin/clang++ LINK=/usr/bin/clang++ OPT_GLOBAL="-O2 -std=gnu++20" CFG_CXXFLAGS_COROUTINES=-std=gnu++20 OPT_FAST="-O3 -march=native -Wno-c++11-narrowing" > /work/log/sim-$c.log 2>&1; echo "$c $? $(date +%T)" >> /work/log/simq.txt
done
