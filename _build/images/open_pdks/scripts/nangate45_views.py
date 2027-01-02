#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Repair and complete the views of the Nangate Open Cell Library.

    nangate45_views.py gds <in.gds> <out.gds>
    nangate45_views.py cell-lef <in.lef> <antenna_areas.txt> <out.lef>
    nangate45_views.py tech-lef <in.lef> <out.lef>
    nangate45_views.py corner <name> <in.lib> <typical.lib> <out.lib>
    nangate45_views.py verilog <in.v> <typical.lib> <out.v>
    nangate45_views.py licence <in.lib or .cdl> <out>

Every change checks that the source looks as expected, so a new version of the
library stops the build here instead of getting a wrong repair.
"""

import re
import struct
import sys

NOTICE = "Changed by IIC-OSIC-TOOLS (see README.md of the PDK)"

# The files still have the header from before the library was released under
# Apache-2.0. It stays as it is, as it holds the copyright notice, which the
# licence requires to keep. The text here goes in front of it.
OLD_TERMS = "This file has been provided pursuant to a License Agreement containing"
LICENCE = """SPDX-License-Identifier: Apache-2.0
Copyright (C) 2004-2011 Nangate Inc.
The Nangate Open Cell Library is published under the Apache License 2.0, see the
files LICENSE and NOTICE of the PDK. According to its release, the Si2 Alliance, together
with Silvaco, relicensed it from a proprietary licence:
https://foss-eda-tools.googlesource.com/third_party/freepdk45 (2021-12-09)
The header below is from the time before. Its text about a License Agreement
refers to the former licence. The notices of copyright and trademarks stay.
"""


def with_licence(src, text, mark, notice):
    """The text with the notice and the licence as comments in front, mark is the comment sign."""
    if text.count(OLD_TERMS) != 1:
        sys.exit(f"[ERROR] {src} does not have the old licence header.")
    return "".join(f"{mark} {line}\n" for line in (notice + "\n" + LICENCE).splitlines()) + text


def lib_licence(src, text, notice):
    """The same for Liberty, which only has block comments. All corners have the area of
    FILLCELL_X1 in FILLCELL_X2 as well, see fix_gds."""
    text, n = re.subn(r"(cell \(FILLCELL_X2\) \{[^{}]*?\barea\s*:\s*)0\.266000;", r"\g<1>0.532000;", text)
    if n != 1:
        sys.exit(f"[ERROR] {src}: the area of FILLCELL_X2 is not as expected.")
    notice += ", area of FILLCELL_X2"
    head = with_licence(src, text, "*", notice)
    return "/*\n" + head[:-len(text)] + "*/\n" + text


def fix_licence(src, dst):
    """The typical Liberty file and the CDL, which has no other change."""
    text, notice = open(src).read(), f"{NOTICE}: licence note"
    open(dst, "w").write(lib_licence(src, text, notice) if src.endswith(".lib") else with_licence(src, text, "*", notice))


# ---------------------------------------------------------------------------
# GDS: contacts without the 5 nm enclosure of rules CONTACT.4 and CONTACT.5,
# and FILLCELL_X2, which has the layout of FILLCELL_X1 and so fills only half of
# the 0.38 um that it has in the LEF
# ---------------------------------------------------------------------------
ACTIVE, POLY, CONT, METAL1 = 1, 9, 10, 11
# Shapes to add in um. The gates stay as they are.
ADD = [
    ("CLKGATETST_X8", POLY, (1.315, 0.745, 1.390, 0.820)),
    ("CLKGATE_X1", POLY, (0.690, 0.550, 0.765, 0.625)),
    ("SDFFRS_X1", POLY, (0.850, 0.555, 0.925, 0.630)),
    ("SDFFRS_X1", POLY, (1.040, 0.555, 1.115, 0.630)),
    ("SDFFRS_X2", ACTIVE, (3.710, 0.745, 3.720, 0.840)),
    ("CLKGATE_X2", METAL1, (2.320, 0.180, 2.410, 0.190)),
    ("SDFFRS_X2", METAL1, (1.180, 1.115, 1.315, 1.125)),
]
# Contacts to move by 5 nm: (cell, box, dx, dy). More active instead would come
# too close to poly. The metal1 above has to follow, in the LEF too.
MOVE = [
    ("CLKGATE_X2", (2.320, 0.220, 2.385, 0.285), 0, -0.005),
    ("SDFFRS_X2", (1.215, 1.120, 1.280, 1.185), 0, -0.005),
]
FILLER, FILLER_WIDTH, FILLER_SHAPES = "FILLCELL_X2", 0.19, 7
LEF_RECTS = {
    ("FILLCELL_X2", "RECT 0 1.315 0.19 1.485 ;"): "RECT 0 1.315 0.38 1.485 ;",
    ("FILLCELL_X2", "RECT 0 -0.085 0.19 0.085 ;"): "RECT 0 -0.085 0.38 0.085 ;",
    ("CLKGATE_X2", "RECT 2.32 0.185 2.41 1.215 ;"): "RECT 2.32 0.18 2.41 1.215 ;",
    ("SDFFRS_X2", "RECT 1.18 1.12 1.315 1.485 ;"): "RECT 1.18 1.115 1.315 1.485 ;",
}


def gds_real(b):
    sign = -1 if b[0] & 0x80 else 1
    return sign * int.from_bytes(b[1:], "big") / 2**56 * 16 ** ((b[0] & 0x7F) - 64)


def fix_gds(src, dst):
    data = open(src, "rb").read()
    out, pos, dbu, cell, layer = bytearray(), 0, None, None, None
    todo_add, todo_move, widened = list(ADD), list(MOVE), 0
    # The contact in the middle of each new poly shape
    contacts = {(a[0], tuple(round(v + d, 3) for v, d in zip(a[2], (0.005, 0.005, -0.005, -0.005)))) for a in ADD if a[1] == POLY}

    def record(kind, payload=b""):
        return struct.pack(">HH", len(payload) + 4, kind) + payload

    def box(x1, y1, x2, y2):
        c = [round(v / dbu) for v in (x1, y1, x1, y2, x2, y2, x2, y1, x1, y1)]
        return struct.pack(">10i", *c)

    while pos < len(data):
        size, kind = struct.unpack(">HH", data[pos:pos + 4])
        if size < 4:  # padding after ENDLIB
            out += data[pos:]
            break
        body = data[pos + 4:pos + size]
        if kind == 0x0305:  # UNITS, meters per database unit
            dbu = gds_real(body[8:]) * 1e6
        elif kind == 0x0606:  # STRNAME
            cell = body.rstrip(b"\0").decode()
        elif kind == 0x0D02:  # LAYER
            layer = struct.unpack(">h", body)[0]
        elif kind == 0x1003 and layer == CONT:  # XY
            xy = struct.unpack(f">{len(body) // 4}i", body)
            bbox = (min(xy[::2]), min(xy[1::2]), max(xy[::2]), max(xy[1::2]))
            contacts.discard((cell, tuple(round(v * dbu, 3) for v in bbox)))
            for m in list(todo_move):
                if m[0] == cell and bbox == tuple(round(v / dbu) for v in m[1]):
                    x1, y1, x2, y2 = m[1]
                    body = box(x1 + m[2], y1 + m[3], x2 + m[2], y2 + m[3])
                    todo_move.remove(m)
        elif kind == 0x1003 and cell == FILLER and len(body) == 40:  # its boxes, not the texts
            xy = struct.unpack(">10i", body)
            step = round(FILLER_WIDTH / dbu)
            body = struct.pack(">10i", *(v + step if n % 2 == 0 and v > step / 2 else v for n, v in enumerate(xy)))
            widened += 1
        elif kind == 0x0700:  # ENDSTR
            for a in list(todo_add):
                if a[0] == cell:
                    out += record(0x0800) + record(0x0D02, struct.pack(">h", a[1]))
                    out += record(0x0E02, struct.pack(">h", 0)) + record(0x1003, box(*a[2])) + record(0x1100)
                    todo_add.remove(a)
        out += record(kind, body)
        pos += size
    if todo_add or todo_move or contacts:
        sys.exit(f"[ERROR] {src}: not found: {todo_add + todo_move + sorted(contacts)}")
    if widened != FILLER_SHAPES:
        sys.exit(f"[ERROR] {src}: {widened} shapes in {FILLER} instead of {FILLER_SHAPES}")
    open(dst, "wb").write(out)


# ---------------------------------------------------------------------------
# LEF
# ---------------------------------------------------------------------------
def fix_cell_lef(src, table, dst):
    areas = {}
    for line in open(table):
        if line.strip() and not line.startswith("#"):
            cell, pin, gate, diff = line.split()
            areas[cell, pin] = (float(gate), float(diff))
    out, cell, pin, used, pins, rects = [], None, None, set(), set(), dict(LEF_RECTS)
    for line in open(src):
        w = line.split()
        if w[:1] == ["MACRO"]:
            cell = w[1]
        elif w[:1] == ["PIN"]:
            pin = w[1]
            if pin not in ("VDD", "VSS"):
                pins.add((cell, pin))
        if w[:1] == ["ANTENNADIFFAREA"]:  # 0.0 at the antenna diode
            continue
        if w == ["PORT"] and (cell, pin) in areas and (cell, pin) not in used:
            used.add((cell, pin))
            gate, diff = areas[cell, pin]
            if gate:
                out.append(f"    ANTENNAGATEAREA {gate:.6f} ;\n")
            if diff:
                out.append(f"    ANTENNADIFFAREA {diff:.6f} ;\n")
        new = rects.pop((cell, line.strip()), None)
        out.append(line.replace(line.strip(), new) if new else line)
    if rects:
        sys.exit(f"[ERROR] {src}: shapes not found: {sorted(rects)}")
    if used != set(areas) or used != pins:
        sys.exit(f"[ERROR] {src}: pins not in the LEF or not in {table}: {sorted((set(areas) - used) | (pins - used))}")
    open(dst, "w").write(f"# {NOTICE}: antenna areas, metal1 of CLKGATE_X2, SDFFRS_X2 and FILLCELL_X2\n" + "".join(out))


# The antenna rule of the deck: the metal of a layer has at most 300 times the
# gate area, unless the net has a diffusion. LEF has no such unless, so the
# ratio gets out of reach from less than the smallest diffusion on.
ANTENNA = """  ANTENNAAREARATIO 300 ;
  ANTENNADIFFAREARATIO PWL ( ( 0 300 ) ( 0.007 300 ) ( 0.0075 1000000 ) ( 1000 1000000 ) ) ;
"""


def fix_tech_lef(src, dst):
    text = open(src).read()
    if "ANTENNA" in text:
        sys.exit(f"[ERROR] {src} has antenna rules.")
    for n in range(1, 11):
        block = re.search(rf"^LAYER metal{n}\n.*?^END metal{n}$", text, re.S | re.M)
        if not block:
            sys.exit(f"[ERROR] {src} has no LAYER metal{n}.")
        new = block.group().replace(f"END metal{n}", ANTENNA + f"END metal{n}")
        text = text[:block.start()] + new + text[block.end():]
    open(dst, "w").write(with_licence(src, text, "#", f"{NOTICE}: antenna rules"))


# ---------------------------------------------------------------------------
# Liberty
# ---------------------------------------------------------------------------
def groups(text, kind):
    """The (name, body) of all groups of this kind, by the balance of braces."""
    for m in re.finditer(rf"^\s*{kind}\s*\(([^)]*)\)\s*\{{", text, re.M):
        depth, pos = 1, m.end()
        while depth:
            c = re.compile(r"[{}]").search(text, pos)
            depth += 1 if c.group() == "{" else -1
            pos = c.end()
        yield m.group(1).strip(), text[m.end():pos - 1]


def fix_corner(corner, src, typical, dst):
    """The files of the slow and fast corner lack the tap cell, which ORFS added."""
    text, typ = open(src).read(), open(typical).read()
    cells = lambda t: [name for name, _ in groups(t, "cell")]
    have, want = cells(text), cells(typ)
    if sorted(have + ["TAPCELL_X1"]) != sorted(want):
        sys.exit(f"[ERROR] {src} and {typical} differ in more than TAPCELL_X1.")
    body = dict(groups(typ, "cell"))["TAPCELL_X1"]
    if "leakage" in body or "timing" in body:
        sys.exit(f"[ERROR] TAPCELL_X1 of {typical} has values of a corner.")
    # All corners have the same library name, by which tools would mix them up.
    name = "library (NangateOpenCellLibrary)"
    if text.count(name) != 1:
        sys.exit(f"[ERROR] {src} has another library name.")
    text = text.replace(name, f"library (NangateOpenCellLibrary_{corner})")
    end = text.rindex("}")
    text = text[:end] + "\n  cell (TAPCELL_X1) {" + body + "}\n\n" + text[end:]
    open(dst, "w").write(lib_licence(src, text, f"{NOTICE}: library name, TAPCELL_X1"))


# ---------------------------------------------------------------------------
# Verilog
# ---------------------------------------------------------------------------
def fix_verilog(src, typical, dst):
    """Add power pins, a time scale, a switch for the specify blocks and the tap cell, repair the flip-flops."""
    text = open(src).read()
    cells = re.findall(r"^module (\w+)", text, re.M)
    want = [name for name, _ in groups(open(typical).read(), "cell")]
    if sorted(cells + ["TAPCELL_X1"]) != sorted(want):
        sys.exit(f"[ERROR] {src} and {typical} differ in more than TAPCELL_X1.")

    def header(m):
        ports = m.group(2).strip()
        comma = ", " if ports else ""
        return (f"module {m.group(1)} ({ports}\n`ifdef USE_POWER_PINS\n  {comma}VDD, VSS\n`endif\n);\n"
                "`ifdef USE_POWER_PINS\n  inout VDD, VSS;\n`endif\n")

    text += "\nmodule TAPCELL_X1 ();\nendmodule\n"
    text, n = re.subn(r"^module (\w+) \(([^)]*)\);\n", header, text, flags=re.M)
    if n != len(want):
        sys.exit(f"[ERROR] {src}: {n} of {len(want)} module headers found.")
    # The flip-flops drive their own inputs RN, SN and SE from a copy without X.
    # Against the signal from outside this makes them X from the start.
    text, n = re.subn(r"^ *ng_xbuf\((RN|SN|SE)(_d)?, \1x, 1'b1\);\n", "", text, flags=re.M)
    if n != 36:
        sys.exit(f"[ERROR] {src}: {n} instead of 36 drivers of an input found.")
    text = re.sub(r"^  specify$", "`ifndef FUNCTIONAL\n  specify", text, flags=re.M)
    text = re.sub(r"^  endspecify$", "  endspecify\n`endif", text, flags=re.M)
    notice = (f"{NOTICE}: USE_POWER_PINS adds the power pins,\n"
              "FUNCTIONAL leaves out the paths and timing checks. New time scale, TAPCELL_X1,\n"
              "and the flip-flops no longer drive their inputs RN, SN and SE.")
    open(dst, "w").write(with_licence(src, "`timescale 1ns/1ps\n`celldefine\n" + text + "`endcelldefine\n", "//", notice))


MODES = {"gds": fix_gds, "cell-lef": fix_cell_lef, "tech-lef": fix_tech_lef, "corner": fix_corner, "verilog": fix_verilog,
         "licence": fix_licence}
if len(sys.argv) < 4 or sys.argv[1] not in MODES:
    sys.exit(__doc__)
MODES[sys.argv[1]](*sys.argv[2:])
