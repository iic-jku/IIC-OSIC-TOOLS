# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Layouts and netlists that the LVS decks have to match or to reject.

    lvs_cases.py <pdk> <library.gds> <library.cdl> <inverter> <out dir>

Writes <case>.gds and <case>.cdl and prints "<case> match" or "<case> differ", and behind it the
cells that have to be black boxes, if any.
"""

import re
import sys

import klayout.db as db

pdk, gds, cdl, INV, out = sys.argv[1:]
# Layers, the NMOS of the standard cells and its gate length
TECH = {
    "nangate45": dict(active=(1, 0), nplus=(4, 0), poly=(9, 0), cont=(10, 0), m1=(11, 0), label=(11, 0),
                      nmos="NMOS_VTL", length=0.05),
    "ics55": dict(active=(2, 1), nplus=(52, 1), poly=(41, 1), cont=(72, 1), m1=(81, 1), label=(81, 6),
                  nmos="nm1p2_svt_lp", length=0.06),
}[pdk]

text = re.sub(r"\n\+", " ", open(cdl).read())
inverter = re.search(rf"^\.SUBCKT\s+{INV}\s.*?^\.ENDS.*?$", text, re.M | re.S | re.I).group()
pins = inverter.split("\n")[0].split()[2:]
IN, OUT = (p for p in pins if p not in ("VDD", "VSS", "VNW", "VPW"))


def case(name, layout, top, netlist, match, boxes=""):
    options = db.SaveLayoutOptions()
    options.select_cell(top.cell_index())
    layout.write(f"{out}/{name}.gds", options)
    open(f"{out}/{name}.cdl", "w").write(netlist + "\n")
    # xargs -L1 joins a line that ends with a blank with the next one
    print(f"{name} {'match' if match else 'differ'} {boxes}".rstrip())


# One inverter
library = db.Layout()
library.read(gds)
cell = library.cell(INV)
swapped = re.sub(r"^M.*$", lambda m: re.sub(rf"\b({IN}|{OUT})\b", lambda p: OUT if p[1] == IN else IN, m[0]), inverter, flags=re.M)
double = re.sub(r"^(M.*)$", r"\1 M=2", inverter, flags=re.M)
assert swapped != inverter != double
case(INV, library, cell, inverter, True)
case(f"{INV}_ports", library, cell, swapped, False)
case(f"{INV}_multiplier", library, cell, double, False)

# A block of two inverters, with common rails and with rails that only have the same name
netlist = f"{inverter}\n.SUBCKT BLOCK A Y B Z VDD VSS\n"
for n, (a, y) in enumerate((("A", "Y"), ("B", "Z"))):
    netlist += f"X{n} " + " ".join({IN: a, OUT: y, "VNW": "VDD", "VPW": "VSS"}.get(p, p) for p in pins) + f" {INV}\n"
netlist += ".ENDS"
infos = library.layer_infos()
labels = {s.dtext.string: (info, s.dtext) for info in infos for s in cell.shapes(library.layer(info)).each(db.Shapes.STexts)}
metal1 = db.DBox()
for info in infos:
    if info.is_equivalent(db.LayerInfo(*TECH["m1"])):
        metal1 += cell.dbbox(library.layer(info))
top = library.create_cell("BLOCK")


def block(gap):
    top.clear()
    for n, nets in enumerate((("A", "Y", "VDD", "VSS"), ("B", "Z", "VDD", "VSS"))):
        move = db.DTrans(db.DVector(n * (metal1.width() + gap), 0))
        top.insert(db.DCellInstArray(cell.cell_index(), move))
        for pin, net in zip((IN, OUT, "VDD", "VSS"), nets):
            info, label = labels[pin]
            top.shapes(library.layer(info)).insert(db.DText(net, db.DTrans(move.disp + label.trans.disp)))


block(1)
case("rails_apart", library, top, netlist, False)
block(0)
case("rails_joined", library, top, netlist, True)
# The same with a netlist without subcircuits
flat = ".SUBCKT BLOCK A Y B Z VDD VSS\n"
for n, (a, y) in enumerate((("A", "Y"), ("B", "Z"))):
    names = {IN: a, OUT: y, "VNW": "VDD", "VPW": "VSS"}
    for m, line in enumerate(re.findall(r"^M\S*\s+(.*)$", inverter, re.M)):
        flat += f"M{n}{m} " + " ".join(names.get(w, w) for w in line.split()) + "\n"
flat += ".ENDS"
case("rails_joined_flat", library, top, flat, True)
block(1)
case("rails_apart_flat", library, top, flat, False)
block(0)
# An empty macro on a signal, and one with only a filler in it: nothing would check its connections
design = netlist.replace("\nX0 ", "\nXR A VDD VSS RAM\nX0 ")
macro = ".SUBCKT RAM Q VDD VSS\n.ENDS\n" + design
case("macro", library, top, macro, False)
macro_filler = ".SUBCKT FILL VDD VSS\n.ENDS\n.SUBCKT RAM Q VDD VSS\nXF VDD VSS FILL\n.ENDS\n"
case("macro_filler", library, top, macro_filler + design, False)
# The same macro in a cell that the block does not use, and in one that it uses
wrapper = macro_filler + ".SUBCKT WRAPPER Q VDD VSS\nXR Q VDD VSS RAM\n.ENDS\n"
case("macro_unused", library, top, wrapper + netlist, True)
case("macro_used", library, top, wrapper + netlist.replace("\nX0 ", "\nXW A VDD VSS WRAPPER\nX0 "), False)
# The filler itself has only supply pins and is no error
case("filler", library, top, ".SUBCKT FILL VDD VSS\n.ENDS\n" + netlist.replace("\nX0 ", "\nXF VDD VSS FILL\nX0 "), True)
if pdk == "ics55":
    # The macro in the layout as a black box, with its pin on the net of the netlist and on another one
    for name, pin in (("box", IN), ("box_wrong", OUT)):
        ram = library.create_cell("RAM")
        for net, on in (("Q", pin), ("VDD", "VDD"), ("VSS", "VSS")):
            info, label = labels[on]
            center = label.trans.disp
            ram.shapes(library.layer(*TECH["m1"])).insert(db.DBox(center.x - 0.03, center.y - 0.03, center.x + 0.03, center.y + 0.03))
            ram.shapes(library.layer(info)).insert(db.DText(net, label.trans))
        block(0)
        top.insert(db.DCellInstArray(ram.cell_index(), db.DTrans()))
        case(name, library, top, macro, pin == IN, "RAM")
        library.delete_cell(ram.cell_index())

# Two stacks of four NMOS between OUT and VSS. A gate that both stacks have is one poly line.
W, L = 0.5, TECH["length"]


def stacks(name, first, second, netlist, match, widths=((W,) * 4, (W,) * 4)):
    layout = db.Layout()
    layout.dbu = 0.0005
    top = layout.create_cell("STACK")

    def draw(layer, *b):
        top.shapes(layout.layer(*TECH[layer])).insert(db.DBox(*b))

    def label(string, x, y):
        top.shapes(layout.layer(*TECH["label"])).insert(db.DText(string, x, y))

    rows = (0.0, 2.0)
    for y, row in zip(rows, widths):
        for n, width in enumerate(row):  # the width changes in the middle between two gates
            draw("active", 0.27 + 0.4 * n if n else 0, y, 0.67 + 0.4 * n if n < 3 else 2.4, y + width)
        draw("nplus", -0.2, y - 0.2, 2.6, y + W + 0.2)
        for x in (0.1, 2.2):
            draw("cont", x, y + 0.2, x + 0.09, y + 0.29)
    for x, net in ((0.05, "OUT"), (2.15, "VSS")):
        draw("m1", x, 0, x + 0.2, 2.5)
        label(net, x + 0.1, 1)
    for n, (a, b) in enumerate(zip(first, second)):
        x = 0.45 + 0.4 * n
        lines = [(a, -0.6, 2.9)] if a == b else [(a, -0.6, 0.8), (b, 1.7, 3.2)]
        for net, y1, y2 in lines:
            draw("poly", x, y1, x + L, y2)
            y = y1 if y1 < 0 else y2 - 0.2
            draw("poly", x - 0.05, y, x + 0.15, y + 0.2)
            draw("cont", x, y + 0.05, x + 0.09, y + 0.14)
            draw("m1", x - 0.05, y, x + 0.15, y + 0.2)
            label(net, x + 0.05, y + 0.1)
    case(name, layout, top, netlist, match)


def stack_netlist(ports, *chains):
    lines = [f".SUBCKT STACK {ports}"]
    for c, (widths, gates, nets) in enumerate(chains):
        widths = widths if isinstance(widths, tuple) else (widths,) * len(gates)
        for n, gate in enumerate(gates):
            lines.append(f"M{c}{n} {nets[n]} {gate} {nets[n + 1]} VSS {TECH['nmos']} W={widths[n]}u L={L}u")
    return "\n".join(lines + [".ENDS"])


# One stack of full width, drawn as two of half the width
split = stack_netlist("OUT A B C D VSS", (2 * W, "ABCD", ("OUT", "p", "q", "r", "VSS")))
stacks("split_gates", "ABCD", "ABCD", split, True)
# Two stacks with a common gate pair in the middle: joining their middle nodes makes new paths
apart = [(W, "ABCD", ("OUT", "p", "q", "r", "VSS")), (W, "EBCF", ("OUT", "s", "t", "u", "VSS"))]
stacks("two_stacks", "ABCD", "EBCF", stack_netlist("OUT A B C D E F VSS", *apart), True)
apart[1] = (W, "EBCF", ("OUT", "s", "q", "u", "VSS"))
stacks("two_stacks_shorted", "ABCD", "EBCF", stack_netlist("OUT A B C D E F VSS", *apart), False)
# A narrow device at another place in each stack. The sums are the ones of two even stacks.
crossed, nets = ((0.5, 0.3, 0.5, 0.3), (0.3, 0.5, 0.3, 0.5)), (("OUT", "p", "q", "r", "VSS"), ("OUT", "s", "t", "u", "VSS"))
stacks("crossed_widths", "ABCD", "ABCD", stack_netlist("OUT A B C D VSS", *((w, "ABCD", n) for w, n in zip(crossed, nets))), True, crossed)
stacks("crossed_widths_even", "ABCD", "ABCD", stack_netlist("OUT A B C D VSS", *((0.4, "ABCD", n) for n in nets)), False, crossed)
