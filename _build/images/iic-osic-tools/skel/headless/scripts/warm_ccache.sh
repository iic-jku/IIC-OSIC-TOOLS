#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Fill the ccache directory of the image with the Verilator library, by one build with verilator and one with cocotb.
# ccache stops if it cannot create its directory, as in a container with a read-only root, but works with an existing read-only one.

set -e
echo "[INFO] Filling ccache with the Verilator library."

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT
cd "$WORKDIR"

echo 'module warmup(input a, output b); assign b = a; endmodule' > warmup.v
verilator --binary warmup.v

cat > Makefile << 'EOF'
TOPLEVEL_LANG = verilog
VERILOG_SOURCES = $(CURDIR)/warmup.v
COCOTB_TOPLEVEL = warmup
COCOTB_TEST_MODULES = test_warmup
include $(shell cocotb-config --makefiles)/Makefile.sim
EOF
cat > test_warmup.py << 'EOF'
import cocotb


@cocotb.test()
async def warmup(dut):
    pass
EOF
make SIM=verilator

if [ ! -d "$(ccache -k cache_dir)/lock" ]; then
    echo "[ERROR] The builds left no ccache directory."
    exit 1
fi
