#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Compare the cells, pins, pin directions and areas in all views of a library.

    cell_views.py <libs.ref/library>...

The LEF is the reference for the Verilog, CDL and Liberty files, and for the
outline of the cells in the GDS. Power and well pins are left out, as not every
view has them.
"""

import glob
import gzip
import re
import sys

import klayout.db as db

POWER = {"VDD", "VSS", "VNW", "VPW"}


def read_lef(path):
    cells = {}
    for m in re.finditer(r"^MACRO (\S+)\n(.*?)^END \1\s*$", open(path).read(), re.S | re.M):
        pins = {p.group(1): re.search(r"DIRECTION (\w+)", p.group(2)).group(1).lower()
                for p in re.finditer(r"^\s+PIN (\S+)\s*\n(.*?)^\s+END \1\s*$", m.group(2), re.S | re.M)}
        x, y = re.search(r"SIZE ([\d.]+) BY ([\d.]+)", m.group(2)).groups()
        cells[m.group(1)] = pins, float(x) * float(y), (float(x), float(y))
    return cells


def read_verilog(path):
    text = re.sub(r"`ifdef USE_POWER_PINS.*?`endif", "", open(path).read(), flags=re.S)
    cells = {}
    for m in re.finditer(r"^module\s+(\w+)\s*\(.*?\)\s*;(.*?)^endmodule", text, re.S | re.M):
        pins = {}
        for direction, names in re.findall(r"^\s*(input|output|inout)\s+([^;]*);", m.group(2), re.M):
            pins.update((n.split()[-1], direction) for n in names.split(","))
        cells[m.group(1)] = pins, None
    return cells


def read_cdl(path):
    text = open(path).read().replace("\n+", " ")
    return {m.group(1): (dict.fromkeys(m.group(2).split()), None) for m in re.finditer(r"^\.SUBCKT\s+(\S+)(.*)$", text, re.M | re.I)}


def read_liberty(path):
    cells = {}
    for text in re.split(r"^\s*cell\s*\(", gzip.open(path, "rt").read(), flags=re.M)[1:]:
        pins = {}
        for p in re.finditer(r'^\s*pin\s*\(\s*"?(\w+)"?\s*\)\s*\{(.*?)(?=^\s*pin\s*\(|\Z)', text, re.S | re.M):
            pins[p.group(1)] = re.search(r'\bdirection\s*:\s*"?(\w+)', p.group(2)).group(1)
        # Nodes of a state table
        pins = {n: d for n, d in pins.items() if d != "internal"}
        cells[re.match(r'\s*"?(\w+)', text).group(1)] = pins, float(re.search(r'\barea\s*:\s*"?([\d.e+-]+)', text).group(1))
    return cells


def compare(name, lef, view):
    found = [f"{c} is only in the {'LEF' if c in lef else 'view'}" for c in sorted(set(lef) ^ set(view))]
    for cell in sorted(set(lef) & set(view)):
        (want, size, _), (pins, area) = lef[cell], view[cell]
        if set(want) - POWER != set(pins) - POWER:
            found.append(f"{cell}: pins {sorted((set(want) ^ set(pins)) - POWER)}")
        found += [f"{cell}: direction of {p}" for p in set(want) & set(pins) - POWER if pins[p] and pins[p] != want[p]]
        if area is not None and abs(area - size) > 0.01 * size:
            found.append(f"{cell}: area {area}, {size:.3f} in the LEF")
    print(f"{name}: {len(view)} cells, {len(found)} differences")
    for line in found:
        print("  " + line)
    return len(found)



def compare_gds(name, lef, path):
    """Every cell has a box of the size in the LEF, its outline."""
    layout, found = db.Layout(), []
    layout.read(path)
    for cell, (_, _, size) in sorted(lef.items()):
        view = layout.cell(cell)
        boxes = [s.dbbox() for i in layout.layer_indexes() for s in view.shapes(i).each()] if view else []
        if not any(abs(b.width() - size[0]) < 1e-4 and abs(b.height() - size[1]) < 1e-4 for b in boxes):
            found.append(f"{cell}: no outline of {size[0]} x {size[1]} um")
    print(f"{name}: {len(lef)} cells, {len(found)} differences")
    for line in found:
        print("  " + line)
    return len(found)


def main(libraries):
    bad = 0
    for ref in libraries:
        reference = read_lef(*glob.glob(ref + "/lef/*.lef"))
        layout = [f for f in glob.glob(ref + "/gds/*.gds") if "filldens" not in f]
        bad += compare_gds(layout[0].rsplit("/", 1)[-1], reference, *layout)
        for kind, reader in (("verilog/*.v", read_verilog), ("cdl/*.cdl", read_cdl), ("lib/*.lib.gz", read_liberty)):
            files = sorted(glob.glob(f"{ref}/{kind}"))
            if not files:
                sys.exit(f"[ERROR] No {kind} in {ref}.")
            bad += sum(compare(f.rsplit("/", 1)[-1], reference, reader(f)) for f in files)
    sys.exit(bad > 0)


if __name__ == "__main__":
    main(sys.argv[1:])
