#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Compare the connections drawn by netlistsvg with the Yosys JSON netlist.

Usage: check_drawing.py <netlist.json> <drawing.svg>

The wires are followed by their coordinates only. The net names that netlistsvg
writes into the SVG are not used, since they come from the code under test.
"""
import json
import re
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict

SVG = "{http://www.w3.org/2000/svg}"
S = "{https://github.com/nturley/netlistsvg}"
OPEN = "open"
TOL = 1.6  # the wires end up to 1.5 units next to a pin


def translate(element):
    match = re.match(r"translate\(([-\d.e]+),\s*([-\d.e]+)\)", element.get("transform", ""))
    return (float(match[1]), float(match[2])) if match else (0.0, 0.0)


def constant_bits(text):
    """Bits of a Verilog constant, the least significant one first."""
    if "'" not in text:
        return [text]
    width, value = text.split("'")
    base, value = value[0], value[1:]
    if value in ("x", "z"):
        return [value] * int(width)
    if base == "h":
        value = bin(int(value, 16))[2:].zfill(int(width))
    return list(reversed(value))


def check(netlist, drawing):
    errors = []
    modules = json.load(open(netlist, encoding="utf-8"))["modules"]
    top = next(m for m in modules.values() if int(str(m.get("attributes", {}).get("top", "0")), 2))
    root = ET.parse(drawing).getroot()

    # Wires: segments are connected if an end of one is on the other
    segments = []
    for e in root.findall(SVG + "line"):
        x1, y1, x2, y2 = (float(e.get(k)) for k in ("x1", "y1", "x2", "y2"))
        if x1 != x2 and y1 != y2:
            errors.append(f"wire from {x1},{y1} to {x2},{y2} is not orthogonal")
        segments.append((min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2)))
    segments = list(set(segments))
    parent = list(range(len(segments)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    def on(x, y, s, tol=0.01):
        return s[0] - tol <= x <= s[2] + tol and s[1] - tol <= y <= s[3] + tol

    for i, a in enumerate(segments):
        for j, b in enumerate(segments[:i]):
            if any(on(a[k], a[k + 1], b) or on(b[k], b[k + 1], a) for k in (0, 2)):
                parent[find(i)] = find(j)

    # Pins: (cell, pin) -> group of wires
    drawn, kinds, constants = {}, {}, {}
    for g in root.findall(SVG + "g"):
        cell, kind = g.get("id")[5:], g.get(S + "type")
        kinds[cell] = kind
        if kind == "constant":
            constants[cell] = constant_bits("".join(g.itertext()).strip())
        x0, y0 = translate(g)
        for pin in g.findall(SVG + "g"):
            pid = pin.get(S + "pid")
            if pid is None:
                continue
            x, y = float(pin.get(S + "x")), float(pin.get(S + "y"))
            if kind in ("split", "join") and pin.find(SVG + "text") is not None:
                pid, (x, y) = pin.find(SVG + "text").text, translate(pin)
            ends = {find(i) for i, s in enumerate(segments)
                    if any(abs(s[k] - x0 - x) <= TOL and abs(s[k + 1] - y0 - y) <= TOL for k in (0, 2))}
            if len(ends) > 1:
                errors.append(f"several wires end at {cell}.{pid}")
            drawn[cell, pid] = ends.pop() if ends else None

    # Pins of the netlist
    drives, expected = {}, {}
    for name, port in top.get("ports", {}).items():
        if port["direction"] == "input":
            drives[name, "Y"] = port["bits"]
        else:
            expected[name, "A"] = port["bits"]
    for name, cell in top["cells"].items():
        for pin, bits in cell["connections"].items():
            if bits:
                direction = cell["port_directions"][pin]
                # Constants drive an inout pin, they do not connect it to other pins
                is_input = direction == "input" or (direction == "inout" and any(isinstance(b, str) for b in bits))
                (expected if is_input else drives)[name, pin] = bits
    for pin in list(drives) + list(expected):
        if pin not in drawn:
            errors.append(f"pin {'.'.join(pin)} is not drawn")
    driven = {bit for bits in drives.values() for bit in bits}

    groups = defaultdict(list)
    for pin, group in drawn.items():
        if group is not None:
            groups[group].append(pin)

    def span(label):
        first, _, last = label.partition(":")
        return int(first), int(last or first)

    def driver_bits(pin, depth=0):
        cell, pid = pin
        if depth > 50:
            return None
        if kinds[cell] == "constant":
            return constants[cell]
        if kinds[cell] == "split" and pid != "in":
            bits = net_bits(drawn.get((cell, "in")), depth + 1)
            first, last = span(pid)
            return bits[first:last + 1] if bits else None
        if kinds[cell] == "join" and pid == "out":
            bits = []
            for label in sorted((p for c, p in drawn if c == cell and p != "out"), key=span):
                part = net_bits(drawn[cell, label], depth + 1)
                first, last = span(label)
                width = last - first + 1
                if first != len(bits) or (part and len(part) != width):
                    return None
                bits += part or [OPEN] * width
            return bits
        return drives.get(pin)

    def net_bits(group, depth=0):
        found = [b for b in (driver_bits(p, depth) for p in groups.get(group, [])) if b]
        return found[0] if found and all(b == found[0] for b in found) else None

    for pin, bits in expected.items():
        group = drawn.get(pin)
        got = net_bits(group)
        if got is None and group is None:
            got = [OPEN] * len(bits)
        # Only a bit without a driver may be open
        if got and len(got) == len(bits) and all(
                a == b or (a == OPEN and isinstance(b, int) and b not in driven)
                for a, b in zip(got, bits)):
            continue
        # A wire without a driver connects the pins of an undriven net
        if got is None and not any(b in driven or isinstance(b, str) for b in bits):
            if all(expected.get(p, bits) == bits for p in groups[group]):
                continue
        errors.append(f"pin {'.'.join(pin)} is drawn on {got}, the netlist has {bits}")

    # Drivers of the same bit, such as pads and tristate buses, have a common wire
    def wires_of(pin, bit):
        group, bits = drawn.get(pin), drives[pin]
        found = {group} if len(bits) == 1 or groups.get(group, [pin]) != [pin] else set()
        for cell, pid in groups.get(group, []):
            if kinds[cell] == "split" and pid == "in":
                for c, label in drawn:
                    if c == cell and label != "in":
                        first, last = span(label)
                        if bit in bits[first:last + 1]:
                            found.add(drawn[c, label])
        return found - {None}

    sources = defaultdict(list)
    for pin, bits in drives.items():
        for bit in set(bits):
            sources[bit].append(pin)
    for bit, pins in sources.items():
        # The connection may lead through the split of a third driver
        reached, rest = wires_of(pins[0], bit), pins[1:]
        while near := [pin for pin in rest if wires_of(pin, bit) & reached]:
            reached = reached.union(*(wires_of(pin, bit) for pin in near))
            rest = [pin for pin in rest if pin not in near]
        for pin in rest:
            errors.append(f"bit {bit} of {'.'.join(pins[0])} and {'.'.join(pin)} is not connected")
    return errors, len(expected)


if __name__ == "__main__":
    ERRORS, PINS = check(sys.argv[1], sys.argv[2])
    for line in ERRORS:
        print(f"[ERROR] {line}")
    if ERRORS or not PINS:
        sys.exit(1)
    print(f"[INFO] All {PINS} driven pins are connected as in the netlist.")
