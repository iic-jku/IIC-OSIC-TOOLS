# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""An ORFS design with one instance of every logic cell of a library.

    all_cells.py write <PDK> <library folder> <directory>
    all_cells.py check <directory> <final netlist>

The cells form a random network (always the same one) without combinational
loops.
"""

import glob
import os
import random
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "107"))
from cell_views import POWER, read_lef  # noqa: E402

CLOCKS = ("CK", "CKN", "GN", "G")
# The cells that the ORFS platform of ics55 does not use: the ECO gate array,
# the bus holder and XNOR4X2, whose pin D the router cannot reach
SKIP = {"ics55": r"G[A-Z].*|BHD.*|XNOR4X2_.*", "nangate45": r"$"}


def write(pdk, library, directory):
    rng = random.Random(3)
    lef = {name: pins for name, (pins, *_) in read_lef(*glob.glob(f"{library}/lef/*.lef")).items()}
    cells = sorted(name for name, pins in lef.items()
                   if set(pins) - POWER and "output" in pins.values() and not re.fullmatch(SKIP[pdk], name))
    instances = [(f"u_{n}", cell) for n, cell in enumerate(cells)]
    flops = [i for i in instances if "DFF" in i[1]]
    logic = [i for i in instances if "DFF" not in i[1]]
    rng.shuffle(logic)
    # Nets that a cell may read, and the ones that nothing reads yet
    driven = [f"a[{bit}]" for bit in range(8)]
    unread = list(driven)
    nets, count = {}, 0

    def connect(instance, cell, direction):
        nonlocal count
        for pin, kind in lef[cell].items():
            if kind != direction or pin in POWER:
                continue
            if direction == "output":
                nets[instance, pin] = f"n{count}"
                driven.append(f"n{count}")
                unread.append(f"n{count}")
                count += 1
            elif pin in CLOCKS and not re.match("CKGT|CLKGATE", cell):
                nets[instance, pin] = "clk"
            else:
                nets[instance, pin] = unread.pop(rng.randrange(len(unread))) if unread else rng.choice(driven)

    for instance in flops:
        connect(*instance, "output")
    for instance in logic:
        connect(*instance, "input")
        connect(*instance, "output")
    for instance in flops:
        connect(*instance, "input")
    # Everything ends in a flip-flop or here, so the flow removes no cell.
    unread += sorted({net for (_, pin), net in nets.items() if pin in ("Q", "QN")} - set(unread), key=lambda net: int(net[1:]))
    lines = [f"module all_cells (clk, a, y);\ninput clk;\ninput [7:0] a;\noutput [{len(unread) - 1}:0] y;",
             "wire " + ", ".join(f"n{n}" for n in range(count)) + ";"]
    lines += [f"assign y[{n}] = {net};" for n, net in enumerate(unread)]
    lines += [f"{cell} {instance} (" + ", ".join(f".{pin}({nets[instance, pin]})" for pin in lef[cell] if (instance, pin) in nets) + ");"
              for instance, cell in instances]
    with open(f"{directory}/all_cells.v", "w") as f:
        f.write("\n".join(lines) + "\nendmodule\n")
    with open(f"{directory}/constraint.sdc", "w") as f:
        f.write("create_clock -name clk -period 10000 [get_ports clk]\n")
    with open(f"{directory}/cells.txt", "w") as f:
        f.writelines(f"{instance} {cell}\n" for instance, cell in instances)
    # The hook of ORFS after the resizer, which replaces weak cells
    with open(f"{directory}/post_resize.tcl", "w") as f:
        f.write(f"""set list [open {os.path.abspath(directory)}/cells.txt]
foreach {{instance cell}} [read $list] {{
    set inst [[ord::get_db_block] findInst $instance]
    # The flow inserts the tie cells anew, under other names.
    if {{ $inst eq "NULL" }} {{ continue }}
    if {{ [[$inst getMaster] getName] ne $cell }} {{
        puts "restore $instance to $cell"
        $inst swapMaster [[ord::get_db] findMaster $cell]
    }}
}}
close $list
""")


def check(directory, netlist):
    text = open(netlist).read()
    found = {instance: cell for cell, instance in re.findall(r"^\s*(\w+)\s+\\?(u_\d+)\s*\(", text, re.M)}
    expected = dict(line.split() for line in open(f"{directory}/cells.txt"))
    # The tie cells get new instance names in the flow.
    types = set(re.findall(r"^\s*(\w+)\s+\S+\s*\(", text, re.M))
    wrong = {f"{cell} is {found.get(instance)}" for instance, cell in expected.items()
             if found.get(instance) != cell and not (re.match("LOGIC|TIE", cell) and cell in types)}
    print(f"{len(expected)} cells, {len(wrong)} replaced or missing", *sorted(wrong), sep="\n")
    sys.exit(1 if wrong or not expected else 0)


{"write": write, "check": check}[sys.argv[1]](*sys.argv[2:])
