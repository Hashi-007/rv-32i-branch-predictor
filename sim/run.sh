#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

# Compile TB once + compile design files from parent folder (no chance of picking tb.sv)
iverilog -g2012 -o sim -s tb tb.sv ../*.sv

# Run and log output so nothing "disappears"
vvp sim | tee run.log
