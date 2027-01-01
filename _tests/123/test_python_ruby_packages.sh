#!/bin/bash
# SPDX-FileCopyrightText: 2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Use Python packages and the gem rggen for one small job with a known result. Test 003 only imports the packages, and no test used these beyond that.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
TEST_NAME="Python and Ruby packages do a small job"
WORKDIR=${RUNS_DIR}/${RAND}/123
mkdir -p "$WORKDIR" && cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1, see <$WORKDIR>."
    ERROR=1
}

ok() {
    [ "$DEBUG" = 1 ] && echo "[INFO] $1"
    return 0
}


# py <name> <python>: run the code from stdin and expect the line "ok"
py() {
    local name=$1 python=$2
    cat > "$name.py"
    if timeout 120 "$python" "$name.py" > "$name.log" 2>&1 && grep -q '^ok$' "$name.log"; then
        ok "$name"
    else
        fail "$name does not work"
    fi
}

py use_pyrtl python3 << 'EOF'
import pyrtl
a, b = pyrtl.Input(4, "a"), pyrtl.Input(4, "b")
o = pyrtl.Output(5, "o")
o <<= a + b
sim = pyrtl.Simulation()
sim.step({"a": 7, "b": 9})
assert sim.inspect("o") == 16
print("ok")
EOF

py use_pyverilog python3 << 'EOF'
from pyverilog.vparser.parser import parse
with open("inv.v", "w") as f:
    f.write("module inv (input a, output y); assign y = ~a; endmodule")
ast, _ = parse(["inv.v"])
assert ast.description.definitions[0].name == "inv"
print("ok")
EOF

py use_edalize python3 << 'EOF'
import os
from edalize.edatool import get_edatool
with open("hello.v", "w") as f:
    f.write('module hello; initial begin $display("edalize runs"); $finish; end endmodule')
os.makedirs("edalize", exist_ok=True)
edam = {"name": "hello", "toplevel": "hello", "files": [{"name": os.path.abspath("hello.v"), "file_type": "verilogSource"}]}
tool = get_edatool("icarus")(edam=edam, work_root="edalize")
tool.configure()
tool.build()
tool.run()
assert os.path.exists("edalize/hello")
print("ok")
EOF

py use_schemdraw python3 << 'EOF'
import schemdraw
import schemdraw.elements as elm
drawing = schemdraw.Drawing(show=False)
drawing += elm.Resistor().label("R1")
drawing.save("r.svg")
assert "R1" in open("r.svg").read()
print("ok")
EOF

# hdl21 lives in a virtual environment, which the PYTHONPATH of the image would shadow
(
    unset PYTHONPATH
    "$TOOLS/vlsirtools/bin/python" > hdl21.log 2>&1 << 'EOF'
import sys
import hdl21 as h

@h.module
class Divider:
    VSS, inp, out = h.Ports(3)
    r1 = h.R(r=1000)(p=inp, n=out)
    r2 = h.R(r=1000)(p=out, n=VSS)

h.netlist(Divider, sys.stdout, fmt="spice")
EOF
)
if grep -qi '^\.SUBCKT Divider' hdl21.log && [ "$(grep -c '1000' hdl21.log)" -ge 2 ]; then
    ok "hdl21"
else
    fail "hdl21 does not write a netlist"
fi

# pyuvm drives a cocotb simulation
cat > adder.v << 'EOF'
module adder (input [3:0] a, b, output [4:0] y); assign y = a + b; endmodule
EOF
cat > test_uvm.py << 'EOF'
import cocotb
import pyuvm
from cocotb.triggers import Timer
from pyuvm import uvm_test

@pyuvm.test()
class AdderTest(uvm_test):
    async def run_phase(self):
        self.raise_objection()
        dut = cocotb.top
        dut.a.value, dut.b.value = 7, 9
        await Timer(1, "ns")
        assert int(dut.y.value) == 16
        self.drop_objection()
EOF
py use_pyuvm python3 << 'EOF'
from cocotb_tools.runner import get_runner
from cocotb_tools.check_results import get_results
runner = get_runner("icarus")
runner.build(sources=["adder.v"], hdl_toplevel="adder", timescale=("1ns", "1ps"), always=True)
tests, failed = get_results(runner.test(hdl_toplevel="adder", test_module="test_uvm"))
assert (tests, failed) == (1, 0), (tests, failed)
print("ok")
EOF

# fusesoc builds and runs a core with Icarus Verilog
mkdir -p core && cp hello.v core/ 2> /dev/null
cat > core/hello.core << 'EOF'
CAPI=2:
name: ::hello:1.0
filesets:
  rtl:
    files: [hello.v]
    file_type: verilogSource
targets:
  sim:
    filesets: [rtl]
    flow: sim
    flow_options:
      tool: icarus
    toplevel: hello
EOF
if timeout 120 fusesoc --cores-root core run --target=sim ::hello:1.0 > fusesoc.log 2>&1 && grep -q 'edalize runs' fusesoc.log; then
    ok "fusesoc"
else
    fail "fusesoc does not run a core"
fi

# rggen writes the SystemVerilog of a register block, which needs the library of rggen to elaborate, so check only for the module and the field
cat > block.yml << 'EOF'
register_blocks:
  - name: block_0
    byte_size: 16
    registers:
      - name: control
        offset_address: 0x0
        bit_fields:
          - { name: enable, bit_assignment: { lsb: 0, width: 1 }, type: rw, initial_value: 0 }
EOF
echo '{ bus_width: 32, address_width: 16 }' > config.yml
if timeout 120 rggen -c config.yml -o rggen block.yml > rggen.log 2>&1 && grep -rq '^module block_0' rggen && grep -rq 'control_enable' rggen; then
    ok "rggen"
else
    fail "rggen does not write a register block"
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <$TEST_NAME> FAILED."
    exit 1
else
    echo "[INFO] Test <$TEST_NAME> passed."
    exit 0
fi
