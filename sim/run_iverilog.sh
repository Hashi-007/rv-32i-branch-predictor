#!/usr/bin/env bash
set -euo pipefail

# Compile + run with Icarus Verilog (SystemVerilog)
# Assumes you are in the folder with tb.sv, instructions.mem, and the RTL *.sv files.

iverilog -g2012 -o sim \
  tb.sv \
  *.sv

vvp sim
echo
echo "Open waveforms with: gtkwave dump.vcd"
