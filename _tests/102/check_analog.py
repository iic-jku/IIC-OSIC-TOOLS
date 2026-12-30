#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Compare the connections in the drawing of an analog netlist with the netlist.

Usage: check_analog.py <netlist> <drawing.svg> <subcircuit>

The connections follow from the coordinates of the wires alone: wires are connected
where one of them ends, and wires with the same name or supply symbol are connected.
The bulk of a transistor is not drawn at its usual net, so it is not compared.
"""

import json
import re
import sys
import xml.etree.ElementTree as ET

SVG = "{http://www.w3.org/2000/svg}"
PINS = {"m": "DGS", "q": "CBE", "r": "PN", "c": "PN", "l": "PN", "g": ["P", "N", "CP", "CN"]}


def read_netlist(path, subckt):
    """Return {(device, pin): net} of the subcircuit."""
    text = re.sub(r"\\\n|\n\+", " ", open(path, encoding="utf-8").read())
    body = re.search(rf"^\.?subckt\s+{subckt}\s.*?\n(.*?)^\.?ends", text, re.S | re.M | re.I).group(1)
    nets = {}
    for line in body.splitlines():
        words = line.replace("(", " ").replace(")", " ").split()
        # the X of a PDK device is not a part of its name
        name = re.sub(r"^X(?=[A-Z])", "", words[0])
        for pin, net in zip(PINS[name[0].lower()], words[1:]):
            nets[name, pin] = net.lower()
    return nets


def read_drawing(path):
    """Return {(device, pin): group} with the same group for connected pins."""
    root = ET.parse(path).getroot()
    wires = [tuple(float(w.get(k)) for k in ("x1", "y1", "x2", "y2"))
             for w in root.iter(SVG + "line") if w.get("class") == "wire"]
    parent = {}

    def find(item):
        while parent.setdefault(item, item) != item:
            item = parent[item]
        return item

    def touches(x, y, wire):
        x1, y1, x2, y2 = wire
        return (abs((x2 - x1) * (y - y1) - (y2 - y1) * (x - x1)) < 0.01
                and min(x1, x2) - 0.01 <= x <= max(x1, x2) + 0.01 and min(y1, y2) - 0.01 <= y <= max(y1, y2) + 0.01)

    def connect(x, y, item):
        parent[find(item)] = find(("point", x, y))
        for i, wire in enumerate(wires):
            if touches(x, y, wire):
                parent[find(item)] = find(("wire", i))

    for i, (x1, y1, x2, y2) in enumerate(wires):
        connect(x1, y1, ("wire", i))
        connect(x2, y2, ("wire", i))

    def name_of(element):
        return "".join(element.find(SVG + "text").itertext())

    for group in root.iter(SVG + "g"):
        if group.get("class") == "terminal":
            x, y = map(float, group.get("data-at").split(","))
            # a ground symbol has no text
            name = name_of(group) if group.find(SVG + "text") is not None else "ground"
            connect(x, y, ("name", name))
        elif group.get("class") == "rail":
            line = group.findall(SVG + "line")[-1]
            connect(float(line.get("x1")), float(line.get("y1")), ("name", name_of(group)))
    pins = {}
    for group in root.iter(SVG + "g"):
        if group.get("class") == "device":
            for pin, (x, y) in json.loads(group.get("data-pins")).items():
                pins[group.get("data-name"), pin] = ("pin", group.get("data-name"), pin)
                connect(x, y, pins[group.get("data-name"), pin])
    return {key: find(item) for key, item in pins.items()}


def main():
    netlist, drawing, subckt = sys.argv[1:]
    nets, groups = read_netlist(netlist, subckt), read_drawing(drawing)
    if set(nets) != set(groups):
        sys.exit(f"[ERROR] Pins that are only in one of them: {sorted(set(nets) ^ set(groups))}")
    errors = 0
    for name, first, second in (("not connected", nets, groups), ("connected", groups, nets)):
        seen = {}
        for pin in sorted(first):
            other = seen.setdefault(first[pin], pin)
            if second[other] != second[pin]:
                print(f"[ERROR] {'.'.join(other)} and {'.'.join(pin)} are {name} in the drawing")
                errors += 1
    if errors:
        sys.exit(1)
    print(f"[INFO] {len(nets)} pins at {len(set(nets.values()))} nets are correct")


main()
