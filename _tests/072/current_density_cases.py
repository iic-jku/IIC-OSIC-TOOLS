#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Writes small SG13G2 layouts (and a few sky130A and gf180mcuD ones) with currents whose density, resistance and
# stage are known by hand, runs sak-current-density.py on each and compares. Used by test_current_density_sg13g2.sh.
# Usage: python3 current_density_cases.py <work_dir>. Exit code 0 when every case matches, 1 otherwise.

import importlib.machinery
import json
import os
import shutil
import subprocess
import sys
import time
import types

try:
    import pya
except ImportError:
    import klayout.db as pya

ACTIV, CONT, M1, VIA1, M2, TM2, PASSIV = (1, 0), (6, 0), (8, 0), (19, 0), (10, 0), (134, 0), (9, 0)
M1_RES, M3, M3_TEXT = (8, 29), (30, 0), (30, 25)
M1_PIN, M1_TEXT, M2_PIN, M2_TEXT, TM2_TEXT = (8, 2), (8, 25), (10, 2), (10, 25), (134, 25)
RS_M1 = 0.135  # Ohm/sq of Metal1 in the stack (sg13g2_tech.lef)


def box(cell, layout, layer, x1, y1, x2, y2):
    cell.shapes(layout.layer(*layer)).insert(pya.DBox(x1, y1, x2, y2))


def label(cell, layout, layer, text, x, y):
    cell.shapes(layout.layer(*layer)).insert(pya.DText(text, x, y))


def via(cell, layout, x, y, size=0.19):
    box(cell, layout, VIA1, x - size / 2, y - size / 2, x + size / 2, y + size / 2)


def write_gds(path, name, build):
    layout = pya.Layout()
    layout.dbu = 0.001
    cell = layout.create_cell(name)
    build(layout, cell)
    renamed = [c.name for c in layout.each_cell() if "$" in c.name]
    assert not renamed, f"{name}: cells renamed by a name clash: {renamed}"
    layout.write(path)


def write_text(path, text):
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)


def strip(width, y0=0.0):
    """A 20 um Metal1 line with the source label S at one end and the load label L at the other."""
    def build(ly, c):
        box(c, ly, M1, 0, y0, 20, y0 + width)
        label(c, ly, M1_TEXT, "S", 0.25, y0 + width / 2)
        label(c, ly, M1_TEXT, "L", 19.75, y0 + width / 2)
    return build


def vias(count):
    """2 um lines of Metal1 (source S) and Metal2 (load L) that overlap on 1 um, joined by 2 or 4 Via1."""
    def build(ly, c):
        box(c, ly, M1, 0, 0, 10, 2)
        box(c, ly, M2, 9, 0, 20, 2)
        label(c, ly, M1_TEXT, "S", 0.5, 1)
        label(c, ly, M2_TEXT, "L", 19.5, 1)
        spots = [(9.5, 0.6), (9.5, 1.4)] if count == 2 else [(9.25, 0.6), (9.25, 1.4), (9.75, 0.6), (9.75, 1.4)]
        for x, y in spots:
            via(c, ly, x, y)
    return build


def macro_cell(ly):
    mac = ly.create_cell("mac")
    box(mac, ly, M2, 0, 0, 10, 10)
    box(mac, ly, M2_PIN, 0, 0, 10, 10)
    label(mac, ly, M2_TEXT, "VDD", 5, 5)
    box(mac, ly, M1, 1, 1, 2, 9)  # inside the black box, must not count
    return mac


def write_macro(path, extra=False):
    layout = pya.Layout()
    layout.dbu = 0.001
    mac = macro_cell(layout)
    if extra:
        box(mac, layout, M1, 3, 1, 4, 9)
    layout.write(path)


def chip(ly, c):
    mac = macro_cell(ly)
    c.insert(pya.DCellInstArray(mac.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 4.6, 21, 5.4)  # 0.8 um of Metal2 into the macro pin: limit 1.6 mA
    label(c, ly, M2_TEXT, "VDD", 0.25, 5)


def view_macro(ly, c):
    box(c, ly, M1, 0, 0, 20, 0.3)  # pin VDD on a 0.3 um line: 1 mA cannot pass the screen
    label(c, ly, M1_TEXT, "VDD", 0.2, 0.15)
    box(c, ly, M1, 0, 2, 20, 2.3)
    label(c, ly, M1_TEXT, "VSS", 0.2, 2.15)
    # OUT carries no pin current but reaches a diffusion, so it may carry the whole 1 mA of the macro
    box(c, ly, M1, 0, 4, 20, 4.3)
    label(c, ly, M1_TEXT, "OUT", 0.2, 4.15)
    box(c, ly, ACTIV, 19, 3.9, 20, 4.4)
    for x in (19.3, 19.7):
        box(c, ly, CONT, x - 0.08, 4.07, x + 0.08, 4.23)


def hairpin(ly, c):
    """A 0.2 um Metal2 hairpin with 0.21 um between its arms, both labels at the open end: the current goes round."""
    box(c, ly, M2, 0, 0, 20, 0.2)
    box(c, ly, M2, 0, 0.41, 20, 0.61)
    box(c, ly, M2, 19.8, 0, 20, 0.61)
    label(c, ly, M2_TEXT, "S", 0.1, 0.1)
    label(c, ly, M2_TEXT, "L", 0.1, 0.51)


def diagonal(ly, c):
    """A 45 degree Metal2 line 1 um wide (1.414 um across on the pixel grid) between two wide pads."""
    w = 2 ** 0.5
    c.shapes(ly.layer(*M2)).insert(pya.DPolygon([pya.DPoint(0, 0), pya.DPoint(w, 0), pya.DPoint(15 + w, 15),
                                                 pya.DPoint(15, 15)]))
    box(c, ly, M2, -3, -3, 3, 0)
    box(c, ly, M2, 13.5, 15, 18, 18)
    label(c, ly, M2_TEXT, "S", 0, -1.5)
    label(c, ly, M2_TEXT, "L", 15.7, 16.5)


def plates(*boxes, points=(), source=(1, 5), load=(39, 5)):
    """Metal2 boxes and a polygon with a neck near x 20 um, where a pixel of 0.5 um has lines at 20.0 and 20.5."""
    def build(ly, c):
        for b in boxes:
            box(c, ly, M2, *b)
        c.shapes(ly.layer(*M2)).insert(pya.DPolygon([pya.DPoint(*p) for p in points]))
        label(c, ly, M2_TEXT, "S", *source)
        label(c, ly, M2_TEXT, "L", *load)
    return build


def pad(ly, c):
    """A TopMetal2 pad under a passivation opening feeds a 2 um TopMetal2 line (32 mA) to the load label."""
    box(c, ly, TM2, 0, 0, 10, 10)
    box(c, ly, PASSIV, 1, 1, 9, 9)
    label(c, ly, TM2_TEXT, "P", 5, 5)
    box(c, ly, TM2, 10, 4, 40, 6)
    label(c, ly, TM2_TEXT, "L", 39, 5)


def two_pads(ly, c):
    """Two pads feed a 3 um TopMetal2 line through 2 um of TopMetal2 inside an IO cell each, the load sits near the
    first: 8.4 squares to it against 28.4 to the second, so the first pad carries 77 % and its IO cell fails first."""
    io = ly.create_cell("sg13g2_IOPadVdd")
    box(io, ly, TM2, 0, 4, 10, 6)
    for x in (10, 100):
        c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans(pya.DVector(x, 0))))
    for x in (0, 110):
        box(c, ly, TM2, x, 0, x + 10, 10)
        box(c, ly, PASSIV, x + 1, 1, x + 9, 9)
        label(c, ly, TM2_TEXT, "P", x + 5, 5)
    box(c, ly, TM2, 20, 3.5, 100, 6.5)
    label(c, ly, TM2_TEXT, "L", 30, 5)


def pad_neck(ly, c):
    """A pad whose own metal narrows to 2 um of TopMetal2 (32 mA), then widens to 4 um before a 3 um strip in its IO
    cell (48 mA): the neck is part of the pad's span but not of the IO cell or its edge."""
    io = ly.create_cell("sg13g2_IOPadVdd")
    box(io, ly, TM2, 0, 3.5, 10, 6.5)
    c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans(pya.DVector(22, 0))))
    box(c, ly, TM2, 0, 0, 20, 20)
    box(c, ly, PASSIV, 1, 1, 19, 19)
    label(c, ly, TM2_TEXT, "P", 10, 10)
    box(c, ly, TM2, 20, 4, 21, 6)
    box(c, ly, TM2, 21, 3, 22, 7)
    box(c, ly, TM2, 32, 3.5, 60, 6.5)
    label(c, ly, TM2_TEXT, "L", 59, 5)


def analog_pad(ly, c):
    """An analog IO cell: its pad pin on the TopMetal2 of a pad feeds a 4 um line to Q, its padres pin (behind the
    series resistor, no pad of its own) a 0.2 um Metal2 line to L."""
    io = ly.create_cell("sg13g2_IOPadAnalog")
    box(io, ly, TM2, 0, 0, 20, 6)
    label(io, ly, TM2_TEXT, "pad", 10, 3)
    box(io, ly, M2, 2, 14, 18, 16)
    label(io, ly, M2_TEXT, "padres", 10, 15)
    c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans()))
    box(c, ly, TM2, -14, -4, 0, 10)
    box(c, ly, PASSIV, -13, -3, -1, 9)
    label(c, ly, TM2_TEXT, "P", -7, 3)
    box(c, ly, TM2, 20, 1, 60, 5)
    label(c, ly, TM2_TEXT, "Q", 59, 3)
    box(c, ly, M2, 18, 14.9, 40, 15.1)
    label(c, ly, M2_TEXT, "L", 39.9, 15)


def landing(ly, c):
    """A black box whose non-pin Metal2 meets the strap of the checked net S and the strap of the unchecked net X."""
    bb = ly.create_cell("lb")
    box(bb, ly, M2, 0, 0, 2, 2)
    box(bb, ly, M2_PIN, 0, 0, 2, 2)
    label(bb, ly, M2_TEXT, "P", 1, 1)
    box(bb, ly, M2, 4, 0, 5, 10)
    box(bb, ly, M2, 7, 0, 8, 10)
    c.insert(pya.DCellInstArray(bb.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 4, 24.5, 5)
    label(c, ly, M2_TEXT, "S", 0.25, 4.5)
    label(c, ly, M2_TEXT, "L", 10, 4.5)
    box(c, ly, M2, 26.5, 6, 27.5, 6.5)
    label(c, ly, M2_TEXT, "X", 26.6, 6.25)


def pad_tile(ly, c):
    """pad_neck plus a 1.5 um neck in the core, 2 um past the pad's span but in the same 20 um tile as its 2 um neck."""
    io = ly.create_cell("sg13g2_IOPadVdd")
    box(io, ly, TM2, 0, 3.5, 10, 6.5)
    c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans(pya.DVector(22, 0))))
    box(c, ly, TM2, 0, 0, 20, 20)
    box(c, ly, PASSIV, 1, 1, 19, 19)
    label(c, ly, TM2_TEXT, "P", 10, 10)
    box(c, ly, TM2, 20, 4, 22, 6)
    box(c, ly, TM2, 32, 3.5, 34, 6.5)
    box(c, ly, TM2, 34, 4.25, 40, 5.75)
    box(c, ly, TM2, 40, 3.5, 60, 6.5)
    label(c, ly, TM2_TEXT, "L", 59, 5)


def named_beside(ly, c):
    """two_pads with the source label P only on each pad's metal beside its opening, none inside."""
    io = ly.create_cell("sg13g2_IOPadVdd")
    box(io, ly, TM2, 0, 4, 10, 6)
    for x in (10, 100):
        c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans(pya.DVector(x, 0))))
    for x in (0, 110):
        box(c, ly, TM2, x, 0, x + 10, 10)
        box(c, ly, PASSIV, x + 1, 1, x + 9, 9)
    for x in (0.5, 119.5):
        label(c, ly, TM2_TEXT, "P", x, 0.5)
    box(c, ly, TM2, 20, 3.5, 100, 6.5)
    label(c, ly, TM2_TEXT, "L", 30, 5)


def two_analog(ly, c):
    """Two analog IO cells, each with its pad, joined by a 2 um TopMetal2 line with the load in the middle."""
    io = ly.create_cell("sg13g2_IOPadAnalog")
    box(io, ly, TM2, 0, 0, 20, 6)
    label(io, ly, TM2_TEXT, "pad", 10, 3)
    for x in (0, 100):
        c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans(pya.DVector(x, 0))))
    box(c, ly, TM2, -14, -4, 0, 10)
    box(c, ly, PASSIV, -13, -3, -1, 9)
    box(c, ly, TM2, 120, -4, 134, 10)
    box(c, ly, PASSIV, 121, -3, 133, 9)
    label(c, ly, TM2_TEXT, "P", -7, 3)
    box(c, ly, TM2, 20, 2, 100, 4)
    label(c, ly, TM2_TEXT, "Q", 60, 3)


def own_pad(ly, c):
    """An analog IO cell whose padres label sits on its pad's metal: the chip joins padres to its own pad."""
    io = ly.create_cell("sg13g2_IOPadAnalog")
    box(io, ly, TM2, 0, 0, 20, 6)
    label(io, ly, TM2_TEXT, "pad", 10, 3)
    label(io, ly, TM2_TEXT, "padres", 15, 3)
    c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans()))
    box(c, ly, TM2, -14, -4, 0, 10)
    box(c, ly, PASSIV, -13, -3, -1, 9)
    label(c, ly, TM2_TEXT, "P", -7, 3)
    box(c, ly, TM2, 20, 1, 60, 5)
    label(c, ly, TM2_TEXT, "Q", 59, 3)


def tie(ly, c):
    """A leaf black box whose Metal1 bar carries a resistor marker between its pins A and B, wired to NA and NB."""
    bb = ly.create_cell("tiec")
    box(bb, ly, M1, 0, 0, 10, 1)
    box(bb, ly, M1_RES, 4, 0, 6, 1)
    box(bb, ly, M1_PIN, 0, 0, 1, 1)
    label(bb, ly, M1_TEXT, "A", 0.5, 0.5)
    box(bb, ly, M1_PIN, 9, 0, 10, 1)
    label(bb, ly, M1_TEXT, "B", 9.5, 0.5)
    c.insert(pya.DCellInstArray(bb.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M1, 10, 0, 20.5, 1)
    label(c, ly, M1_TEXT, "NA", 11, 0.5)
    box(c, ly, M1, 29.5, 0, 40, 1)
    label(c, ly, M1_TEXT, "NB", 39, 0.5)


def write_analog_real(path):
    """IHP's sg13g2_IOPadAnalog from the PDK with a Metal3 wire from its padres pin to the load label L."""
    layout = pya.Layout()
    layout.read(os.path.join(os.environ["PDK_ROOT"], "ihp-sg13g2", "libs.ref", "sg13g2_io", "gds", "sg13g2_io.gds"))
    top = layout.create_cell("analog_real")
    top.insert(pya.DCellInstArray(layout.cell("sg13g2_IOPadAnalog").cell_index(), pya.DTrans()))
    box(top, layout, M3, 57.3, 179.5, 57.9, 200)
    label(top, layout, M3_TEXT, "L", 57.6, 199.5)
    options = pya.SaveLayoutOptions()
    options.add_cell(top.cell_index())
    layout.write(path, options)


def rail(ly, c):
    """Five black-box cells whose Metal1 pin shapes form a 0.44 um rail, fed from the source label at one end."""
    cell = ly.create_cell("sc")
    box(cell, ly, M1, 0, 0, 2, 0.44)
    box(cell, ly, M1_PIN, 0, 0, 2, 0.44)
    label(cell, ly, M1_TEXT, "VDD", 1, 0.22)
    for k in range(5):
        c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(2 + 2 * k, 0))))
    box(c, ly, M1, 0, 0, 2, 0.44)
    label(c, ly, M1_TEXT, "S", 0.5, 0.22)


def two_stripes(ly, c):
    """A macro with two Metal2 pin stripes joined inside by Metal1, only one labelled, the chip feeds the other."""
    mac = ly.create_cell("mm")
    for x, name in ((0, ""), (8, "VDD")):
        box(mac, ly, M2, x, 0, x + 2, 10)
        box(mac, ly, M2_PIN, x, 0, x + 2, 10)
        if name:
            label(mac, ly, M2_TEXT, name, x + 1, 5)
    box(mac, ly, M1, 0, 0, 10, 2)
    for x in (0.5, 1.5, 8.5, 9.5):
        via(mac, ly, x, 1)
    c.insert(pya.DCellInstArray(mac.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 4, 21, 5)  # 1 um of Metal2 onto the unlabelled stripe at x 20 to 22 only
    label(c, ly, M2_TEXT, "S", 0.5, 4.5)


def pin_fed(ly, c):
    """A macro: two Metal2 pin stripes, only the left one labelled, feed a 0.5 um Metal1 line loaded at its center."""
    for x in (0, 18):
        box(c, ly, M2, x, 0, x + 2, 10)
        box(c, ly, M2_PIN, x, 0, x + 2, 10)
        box(c, ly, M1, x, 0, x + 2, 2)
        for vx in (0.5, 1.5):
            for vy in (0.5, 1.5):
                via(c, ly, x + vx, vy)
    label(c, ly, M2_TEXT, "VDD", 1, 5)
    box(c, ly, M1, 2, 0.5, 18, 1)  # on the 0.5 um pixel grid
    label(c, ly, M1_TEXT, "L", 10, 0.75)


def pin_wide(ly, c):
    """pin_fed with the right pin shape drawn 6 um past its stripe, so the shape's center lies off the metal."""
    pin_fed(ly, c)
    box(c, ly, M2_PIN, 18, 0, 26, 10)


def pin_rail(ly, c):
    """A macro: two Metal2 pin stripes feed a 0.44 um Metal1 rail of eight black-box cells sc between them."""
    cell = ly.create_cell("sc")
    box(cell, ly, M1, 0, 0, 2, 0.44)
    box(cell, ly, M1_PIN, 0, 0, 2, 0.44)
    label(cell, ly, M1_TEXT, "VDD", 1, 0.22)
    for k in range(8):
        c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(2 + 2 * k, 0))))
    for x in (0, 18):
        box(c, ly, M2, x, 0, x + 2, 10)
        box(c, ly, M2_PIN, x, 0, x + 2, 10)
        box(c, ly, M1, x, 0, x + 2, 2)
        for vx in (0.5, 1.5):
            for vy in (0.5, 1.5):
                via(c, ly, x + vx, vy)
    label(c, ly, M2_TEXT, "VDD", 1, 5)


def pin_cell(ly, name):
    """A 2 um cell with Metal1 pins VSS (y 0 to 0.5) and VDD (y 3.5 to 4)."""
    cell = ly.create_cell(name)
    for y, pin in ((0, "VSS"), (3.5, "VDD")):
        box(cell, ly, M1, 0, y, 2, y + 0.5)
        box(cell, ly, M1_PIN, 0, y, 2, y + 0.5)
        label(cell, ly, M1_TEXT, pin, 1, y + 0.25)
    return cell


def supply_pair(places, vss_at, extra=None):
    """Black-box cells (pin_cell) on two 40 um Metal1 rails of 0.5 um, one row of 0.5 um pixels each, VDD fed by its
    label at x 0.25 and VSS at vss_at. places: (cell, x) of the cells, extra(ly, c) draws more."""
    def build(ly, c):
        made = {}
        for name, x in places:
            if name not in made:
                made[name] = pin_cell(ly, name)
            c.insert(pya.DCellInstArray(made[name].cell_index(), pya.DTrans(pya.DVector(x, 0))))
        if extra:
            extra(ly, c)
        box(c, ly, M1, 0, 0, 40, 0.5)
        box(c, ly, M1, 0, 3.5, 40, 4)
        label(c, ly, M1_TEXT, "VDD", 0.25, 3.75)
        label(c, ly, M1_TEXT, "VSS", vss_at, 0.25)
    return build


def pad_drop(ly, c):
    """A pad whose IO cell takes its current over 40 um of 3 um TopMetal2, then 20 um more of it in the core to L."""
    io = ly.create_cell("sg13g2_IOPadVdd")
    box(io, ly, TM2, 0, 3.5, 40, 6.5)
    c.insert(pya.DCellInstArray(io.cell_index(), pya.DTrans(pya.DVector(10, 0))))
    box(c, ly, TM2, 0, 0, 10, 10)
    box(c, ly, PASSIV, 1, 1, 9, 9)
    label(c, ly, TM2_TEXT, "P", 5, 5)
    box(c, ly, TM2, 50, 3.5, 70, 6.5)
    label(c, ly, TM2_TEXT, "L", 69, 5)


def gf_pin_fed(ly, c):
    """gf180mcuD: pin_fed on its layers, the pin shapes and labels on datatype 10."""
    for x in (0, 18):
        box(c, ly, (36, 0), x, 0, x + 2, 10)
        box(c, ly, (36, 10), x, 0, x + 2, 10)
        box(c, ly, (34, 0), x, 0, x + 2, 2)
        for vx in (0.5, 1.5):
            for vy in (0.5, 1.5):
                box(c, ly, (35, 0), x + vx - 0.13, vy - 0.13, x + vx + 0.13, vy + 0.13)
    label(c, ly, (36, 10), "VDD", 1, 5)
    box(c, ly, (34, 0), 2, 0.5, 18, 1)
    label(c, ly, (34, 10), "L", 10, 0.75)


def split_pin(ly, c):
    """A macro with two VDD pin stripes that the chip joins only to the first, the second is fed inside the macro."""
    mac = ly.create_cell("sp")
    for x in (0, 8):
        box(mac, ly, M2, x, 0, x + 2, 10)
        box(mac, ly, M2_PIN, x, 0, x + 2, 10)
        label(mac, ly, M2_TEXT, "VDD", x + 1, 5)
    c.insert(pya.DCellInstArray(mac.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 4, 21, 5)
    label(c, ly, M2_TEXT, "S", 0.5, 4.5)


def twice_placed(ly, c):
    """A cell placed twice, a 0.5 um Metal1 line labelled OUT_I with a black-box cell tw at its far end, whose top
    labels name the copies OUT_I and OUT_Q (the Q half of a modulator is a copy of its I half)."""
    tw = ly.create_cell("tw")
    box(tw, ly, M1, 0, 0, 1, 0.5)
    box(tw, ly, M1_PIN, 0, 0, 1, 0.5)
    label(tw, ly, M1_TEXT, "B", 0.5, 0.25)
    half = ly.create_cell("half")
    box(half, ly, M1, 0, 0, 20, 0.5)
    label(half, ly, M1_TEXT, "OUT_I", 0.25, 0.25)
    half.insert(pya.DCellInstArray(tw.cell_index(), pya.DTrans(pya.DVector(19, 0))))
    for y, name in ((0, "OUT_I"), (10, "OUT_Q")):
        c.insert(pya.DCellInstArray(half.cell_index(), pya.DTrans(pya.DVector(0, y))))
        label(c, ly, M1_TEXT, name, 0.25, y + 0.25)


def stub_cells(ly, c):
    """Five abutting 4 um cells with a subcell, so their pin shapes do not grow. The VDD label sits on a Metal1 stub
    that one Via1 joins to the Metal2 rail at the cell's top edge, the source S feeds the first rail over 2 um of
    0.5 um Metal2."""
    dev = ly.create_cell("dev")
    box(dev, ly, ACTIV, 0, 0, 1, 1)
    cell = ly.create_cell("stub")
    cell.insert(pya.DCellInstArray(dev.cell_index(), pya.DTrans(pya.DVector(1.5, 0.5))))
    box(cell, ly, M2, 0, 3.5, 4, 4)
    box(cell, ly, M1, 1.75, 2.5, 2.25, 4)
    via(cell, ly, 2, 3.75)
    box(cell, ly, M1_PIN, 1.875, 2.625, 2.125, 2.875)
    label(cell, ly, M1_TEXT, "VDD", 2, 2.75)
    for k in range(5):
        c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(2 + 4 * k, 0))))
    box(c, ly, M2, 0, 3.5, 2, 4)
    label(c, ly, M2_TEXT, "S", 0.25, 3.75)


def two_rails(ly, name="two", rails=(0, 3.5), labels=(0, 3.5)):
    """A cell with 0.5 um Metal2 VDD rails 4 um long at the given heights, not joined inside it, each with a pin
    shape. The VDD labels at the heights in labels sit in the cell, any other rail's label in a child cell."""
    dev = ly.cell("dev") or ly.create_cell("dev")
    if dev.is_empty():
        box(dev, ly, ACTIV, 0, 0, 1, 1)
    cell = ly.create_cell(name)
    cell.insert(pya.DCellInstArray(dev.cell_index(), pya.DTrans(pya.DVector(1.5, 1.5))))
    for y in rails:
        box(cell, ly, M2, 0, y, 4, y + 0.5)
        box(cell, ly, M2_PIN, 0, y, 4, y + 0.5)
        if y in labels:
            label(cell, ly, M2_TEXT, "VDD", 2, y + 0.25)
        else:
            lab = ly.create_cell(f"{name}_label")
            label(lab, ly, M2_TEXT, "VDD", 2, y + 0.25)
            cell.insert(pya.DCellInstArray(lab.cell_index(), pya.DTrans()))
    return cell


def split_rails(ly, c):
    """Cell two (two_rails). The source S feeds the upper rail, 0.2 um of Metal2 in the parent join the rail ends,
    and the load L sits beyond the lower rail."""
    c.insert(pya.DCellInstArray(two_rails(ly).cell_index(), pya.DTrans()))
    box(c, ly, M2, -2, 3.5, 0, 4)
    label(c, ly, M2_TEXT, "S", -1.75, 3.75)
    box(c, ly, M2, 4, 0, 4.2, 4)
    box(c, ly, M2, -6, 0, 0, 0.5)
    label(c, ly, M2_TEXT, "L", -5.75, 0.25)


def split_apart(ly, c):
    """Cell two (two_rails) with its upper rail fed from S and its lower rail from T, no parent metal between them."""
    c.insert(pya.DCellInstArray(two_rails(ly).cell_index(), pya.DTrans()))
    box(c, ly, M2, -2, 3.5, 0, 4)
    label(c, ly, M2_TEXT, "S", -1.75, 3.75)
    box(c, ly, M2, -6, 0, 0, 0.5)
    label(c, ly, M2_TEXT, "T", -5.75, 0.25)


def split_link(ly, c, cell):
    """The cell placed at the origin, S feeding its upper rail over 2 um of Metal2, 0.2 um of Metal2 joining the rail
    ends at x 4 to 4.2."""
    c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans()))
    box(c, ly, M2, -2, 2, 0, 4)
    label(c, ly, M2_TEXT, "S", -1.75, 3.75)
    box(c, ly, M2, 4, 0, 4.2, 4)


def split_cells(ly, c):
    """Cell two (two_rails) in split_link, with no load but its own."""
    split_link(ly, c, two_rails(ly))


def split_loose(ly, c):
    """Cell lp in split_link: the upper VDD rail labelled in the cell, the lower one a pin shape labelled in a child
    cell, on no net of the cell."""
    split_link(ly, c, two_rails(ly, "lp", labels=(3.5,)))


def split_mixed(ly, c):
    """Cell two (two_rails) with both rails joined by 2 um of Metal2 at the left and fed from S, and cell one, a single
    rail, behind 0.2 um of Metal2."""
    c.insert(pya.DCellInstArray(two_rails(ly).cell_index(), pya.DTrans()))
    box(c, ly, M2, -2, 0, 0, 4)
    label(c, ly, M2_TEXT, "S", -1.75, 3.75)
    one = two_rails(ly, "one", rails=(0,))
    c.insert(pya.DCellInstArray(one.cell_index(), pya.DTrans(pya.DVector(-12, 10))))
    box(c, ly, M2, -2, 4, -1.8, 10.5)
    box(c, ly, M2, -8, 10, -1.8, 10.5)


def metal_res(ly, c):
    """A 20 um Metal1 line, 1 um wide, with a resistor marker across its middle between the source S and the load L."""
    box(c, ly, M1, 0, 0, 20, 1)
    box(c, ly, M1_RES, 9, 0, 11, 1)
    label(c, ly, M1_TEXT, "S", 0.5, 0.5)
    label(c, ly, M1_TEXT, "L", 19.5, 0.5)


def sky_ring(ly, c):
    """sky130A: a met3 plate whose island, the source S, sits inside a ring-shaped metal resistor marker (as in the
    supply pads of sky130_fd_io), with the load L outside the ring."""
    box(c, ly, (70, 20), 0, 0, 20, 20)
    for x1, y1, x2, y2 in ((7.9, 7.9, 12.1, 8), (7.9, 12, 12.1, 12.1), (7.9, 8, 8, 12), (12, 8, 12.1, 12)):
        box(c, ly, (70, 13), x1, y1, x2, y2)
    label(c, ly, (70, 5), "S", 10, 10)
    label(c, ly, (70, 5), "L", 19.5, 10)


def bx_macro(ly, c):
    """A macro whose OUT line reaches a diffusion inside the subcell bxdev, VDD and VSS on 5 um of Metal1."""
    dev = ly.create_cell("bxdev")
    box(dev, ly, ACTIV, 0, 0, 1, 0.5)
    for x in (0.3, 0.7):
        box(dev, ly, CONT, x - 0.08, 0.17, x + 0.08, 0.33)
    box(dev, ly, M1, 0, 0, 1, 0.5)
    c.insert(pya.DCellInstArray(dev.cell_index(), pya.DTrans(pya.DVector(19, 6))))
    for y, name in ((0, "VDD"), (10, "VSS")):
        box(c, ly, M1, 0, y, 20, y + 5)
        label(c, ly, M1_TEXT, name, 0.5, y + 2.5)
    box(c, ly, M1, 0, 6.1, 20, 6.4)
    label(c, ly, M1_TEXT, "OUT", 0.5, 6.25)


def sky_strip(ly, c):
    """sky130A: a 20 um met1 line, 0.5 um wide, source S and load L at its ends."""
    box(c, ly, (68, 20), 0, 0, 20, 0.5)
    label(c, ly, (68, 5), "S", 0.25, 0.25)
    label(c, ly, (68, 5), "L", 19.75, 0.25)


def sky_mcon(ly, c):
    """sky130A: 2 um lines of li1 (source S) and met1 (load L) that overlap on 1 um, joined by two mcons."""
    box(c, ly, (67, 20), 0, 0, 10, 2)
    box(c, ly, (68, 20), 9, 0, 20, 2)
    label(c, ly, (67, 5), "S", 0.5, 1)
    label(c, ly, (68, 5), "L", 19.5, 1)
    for y in (0.6, 1.4):
        box(c, ly, (67, 44), 9.415, y - 0.085, 9.585, y + 0.085)


def gf_strip(ly, c):
    """gf180mcuD: a 20 um Metal1 line, 0.5 um wide, source S and load L at its ends (labels on datatype 10)."""
    box(c, ly, (34, 0), 0, 0, 20, 0.5)
    label(c, ly, (34, 10), "S", 0.25, 0.25)
    label(c, ly, (34, 10), "L", 19.75, 0.25)


def gf_macro(ly, c):
    """gf180mcuD: pins VDD and VSS on 5 um Metal1, and OUT on 0.3 um Metal1 to a COMP diffusion, no pin current."""
    for y, name in ((0, "VDD"), (10, "VSS")):
        box(c, ly, (34, 0), 0, y, 20, y + 5)
        label(c, ly, (34, 10), name, 0.5, y + 2.5)
    box(c, ly, (34, 0), 0, 6, 20, 6.3)
    label(c, ly, (34, 10), "OUT", 0.5, 6.15)
    box(c, ly, (22, 0), 19, 5.8, 20, 6.5)
    for x in (19.25, 19.75):
        box(c, ly, (33, 0), x - 0.11, 6.04, x + 0.11, 6.26)


TOOL_NAME = "sak-current-density"


def run(args):
    proc = subprocess.run(["sak-current-density.py", *args], capture_output=True, text=True, check=False)
    try:
        body = json.loads(proc.stdout)
    except ValueError:
        body = {}
    return proc.returncode, body, proc.stderr


def row_ma(body, at):
    """The current of the first report row whose point starts with at, as the report prints it, None for no row."""
    with open(body.get("report", os.devnull), encoding="utf-8") as fh:
        for ln in fh:
            cols = ln.split("|")
            if len(cols) == 10 and cols[8].strip().startswith(at):
                return float(cols[5])
    return None


def net_of(body, name):
    for net in body.get("nets", []):
        if name in net["net"].split(","):
            return net
    return None


class Checker:
    def __init__(self):
        self.errors = 0

    def expect(self, ok, text):
        if not ok:
            print(f"[ERROR] {text}")
            self.errors += 1


ONE_LOAD = "nets:\n  S:\n    sources: [S]\n    loads:\n      - {label: L, current_ma: %s, source: test}\n"
PAIR = ("black_box: [pa, pb]\nnets:\n  VDD:\n    sources: [VDD]\n    loads:\n"
        "      - {cells: [pa, pb], pin: VDD, current_ma: 0.25, source: test}\n"
        "  VSS:\n    sources: [VSS]\n    loads:\n"
        "      - {cells: [pa, pb], pin: VSS, current_ma: -0.25, source: test}\n")


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    chk = Checker()
    common = ["--json", "--max", "0", "-t", "ihp-sg13g2", "-w", out]

    def check_case(name, build, budget, expect_code, verdict=None, stage=None, ratio=None, tol=0.02, ir=None,
                   pixel="0.5", net="S"):
        gds = os.path.join(out, f"{name}.gds")
        yml = os.path.join(out, f"{name}.yaml")
        write_gds(gds, name, build)
        write_text(yml, budget)
        code, body, err = run(["check", *common, "--pixel", pixel, "-b", yml, gds])
        chk.expect(code == expect_code, f"{name}: exit {code}, want {expect_code} {err.strip()}")
        if verdict is None:
            return body
        entry = net_of(body, net)
        if entry is None:
            chk.expect(False, f"{name}: no result for net {net}")
            return body
        chk.expect(entry["verdict"] == verdict, f"{name}: verdict {entry['verdict']}, want {verdict}")
        if stage:
            chk.expect(entry["stage"].startswith(stage), f"{name}: stage {entry['stage']}, want {stage}")
        if ratio is not None:
            got = entry["worst_ratio"]
            chk.expect(got is not None and abs(got - ratio) <= tol * ratio,
                       f"{name}: worst ratio {got}, want {ratio:.4f} +- {tol * 100:.0f} %")
        if ir is not None:
            with open(body["report"], encoding="utf-8") as fh:
                lines = [ln for ln in fh.read().splitlines() if "label L:" in ln]
            got = float(lines[0].split(":")[-1]) if lines else None
            chk.expect(got is not None and abs(got - ir) <= 0.03 * ir, f"{name}: IR drop {got} mV, want {ir:.3f}")
        return body

    # 0.5 um of Metal1 carries 0.5 mA, so 1 mA is twice the limit, and the 19.5 um between the labels are
    # 0.135 * 19.5 / 0.5 = 5.265 Ohm
    check_case("strip_fail", strip(0.5), ONE_LOAD % "1.0", 1, "fail", "solve", 2.0, ir=1.0 * RS_M1 * 19.5 / 0.5)
    # 0.3 um off the pixel grid: the flat band gives 0.36 mA, so 0.5 mA is 1.389 of it
    check_case("strip_offgrid", strip(0.3, 0.1), ONE_LOAD % "0.5", 1, "fail", "solve", 0.5 / 0.36, pixel="0.25",
               ir=0.5 * RS_M1 * 19.5 / 0.3)
    # below the floor of one Cont (0.3 mA) no geometry is looked at
    check_case("floor", strip(0.5), ONE_LOAD % "0.2", 0, "pass", "floor")
    # 5 um of Metal1 hold 2 mA everywhere, the screen proves it
    check_case("screen", strip(5.0), ONE_LOAD % "2.0", 0, "pass", "screen")
    # two Via1 share 1 mA: 0.5 mA each against 0.4 mA
    check_case("vias_fail", vias(2), ONE_LOAD % "1.0", 1, "fail", "solve", 1.25, tol=0.03)
    # four Via1: about 0.25 mA each, a warning but a pass
    body = check_case("vias_pass", vias(4), ONE_LOAD % "1.0", 0, "pass", "solve")
    entry = net_of(body, "S")
    chk.expect(entry is not None and entry["worst_ratio"] is not None and 0.55 < entry["worst_ratio"] < 0.8,
               f"vias_pass: worst ratio {entry and entry['worst_ratio']}, want 0.55 to 0.8")
    # a load label that is not on the net is an input error, and so is a key the budget does not know
    check_case("bad_label", strip(0.5), "nets:\n  S:\n    sources: [S]\n    loads:\n"
               "      - {label: X, current_ma: 1, source: test}\n", 2)
    body = check_case("bad_key", strip(0.5), "black_boxes: [x]\n" + ONE_LOAD % "1.0", 2)
    chk.expect("unknown key" in body.get("error", ""), f"bad_key: {body.get('error')}")
    # the arms of the hairpin share pixels but not metal: 1 mA goes round through 0.2 um (0.6 mA)
    check_case("hairpin", hairpin, ONE_LOAD % "1.0", 1, "fail", "solve", 1.0 / 0.6, tol=0.03)
    # the 45 degree line is 1 um wide (2 mA), not the 1.414 um a pixel line crosses: 2.5 mA is 1.25 of it
    check_case("diagonal", diagonal, ONE_LOAD % "2.5", 1, "fail", "solve", 1.25, tol=0.06)
    # a neck between two pixel lines: 0.4 um wide (0.8 mA) and 0.24 um long, in x and in y
    left, right = (0, 0, 20.1, 10), (20.34, 0, 40, 10)
    check_case("neck", plates(left, (20.1, 4.83, 20.34, 5.23), right), ONE_LOAD % "1.0", 1, "fail", "solve", 1.25)
    # the mesh fits into 1702 nodes without the line in the neck, so a note has to name it
    _code, body, _err = run(["check", *common, "--max-nodes", "1702", "-b", os.path.join(out, "neck.yaml"),
                             os.path.join(out, "neck.gds")])
    notes = (net_of(body, "S") or {}).get("notes", [])
    chk.expect(any("1 of 1 places" in n and "(20.22, 5.03)" in n for n in notes), f"neck, 1702 nodes: notes {notes}")
    check_case("neck_y", plates((0, 0, 40, 10.1), (19.83, 10.1, 20.23, 10.34), (0, 10.34, 40, 20), load=(39, 15)),
               ONE_LOAD % "1.0", 1, "fail", "solve", 1.25)
    # a neck with ends that reach 40 and 30 nm into two more rows of pixels: 1.07 um (2.14 mA)
    check_case("neck_ends", plates(left, (20.1, 4.96, 20.34, 6.03), right), ONE_LOAD % "2.6", 1, "fail", "solve",
               2.6 / 2.14)
    # two necks of 0.4 um in the same row of pixels: each carries half of the 1.4 mA, in the mesh up to 6 % more
    check_case("neck_two", plates(left, (20.1, 4.3, 20.34, 4.7), (20.1, 4.91, 20.34, 5.31), right), ONE_LOAD % "1.4", 0,
               "pass", "solve", 0.7 / 0.8, tol=0.06)
    # two necks of 0.2 um (flat 0.6 mA) that end on the pixel line along the right plate: each is a section of its own
    # with half of the 1 mA, not both together one of 0.4 um (0.8 mA)
    check_case("neck_side", plates((0, 0, 20.26, 10), (20.26, 4.4, 20.5, 4.6), (20.26, 5.4, 20.5, 5.6),
                                   (20.5, 0, 40, 10)), ONE_LOAD % "1.0", 0, "pass", "solve", 0.5 / 0.6)
    # there and back through the same pixels: both necks of 0.2 um (flat 0.6 mA) carry the whole 0.9 mA
    check_case("neck_back", plates((0, 0, 20.1, 5.1), (20.1, 4.9, 20.34, 5.1), (20.34, 0, 30, 15),
                                   (20.1, 5.31, 20.34, 5.51), (0, 5.31, 20.1, 15), load=(1, 10)), ONE_LOAD % "0.9", 1,
               "fail", "solve", 1.5)
    # a notch with long 45 degree edges leaves 0.4 um (0.8 mA) at its tip
    check_case("neck_notch", plates(points=((0, 0), (0, 10), (10.65, 10), (20.25, 0.4), (29.85, 10), (40, 10), (40, 0))),
               ONE_LOAD % "1.0", 1, "fail", "solve", 1.25)
    # the source label in the pixel of the neck
    check_case("neck_source", plates(left, (20.1, 4.83, 20.34, 5.23), right, source=(20.05, 5)), ONE_LOAD % "1.0", 1,
               "fail", "solve", 1.25)
    # two plates that overlap in a corner of 0.4 x 0.4 um: 0.566 um across (1.131 mA)
    check_case("neck_corner", plates((0, 0, 20.1, 10.1), (19.7, 9.7, 40, 20), load=(39, 15)), ONE_LOAD % "1.5", 1, "fail",
               "solve", 1.5 / (0.8 * 2 ** 0.5))
    # the same with the source in the corner
    check_case("neck_corner_source", plates((0, 0, 20.1, 10.1), (19.7, 9.7, 40, 20), source=(19.8, 9.8), load=(39, 15)),
               ONE_LOAD % "1.5", 1, "fail", "solve", 1.5 / (0.8 * 2 ** 0.5))
    # a neck to a dead end carries nothing: 1 mA through the 10 um beside it
    check_case("neck_dead", plates((0, 0, 40, 10), (20.1, 10, 20.4, 10.24), (18, 10.24, 22, 12)), ONE_LOAD % "1.0", 0,
               "pass", "solve", 0.05, tol=0.05)
    # a pad as the source: 40 mA through 2 um of TopMetal2 (32 mA)
    check_case("pad", pad, "nets:\n  P:\n    loads:\n      - {label: L, current_ma: 40, source: test}\n", 1, "fail",
               "solve", 40 / 32, tol=0.03, net="P")
    # two pads share 45 mA unevenly: the near one carries 77 % (34.7 mA) through 2 um of TopMetal2 (32 mA) inside
    # its IO cell, both pads reach their limit at 32 mA, and the fail asks for another pad
    body = check_case("two_pads", two_pads, "nets:\n  P:\n    loads:\n      - {label: L, current_ma: 45, source: test}\n",
                      1, "fail", "solve", 0.7713 * 45 / 32, tol=0.04, net="P")
    entry = net_of(body, "P") or {}
    pads = sorted(entry.get("pads", []), key=lambda p: p["at_um"][0])
    chk.expect(len(pads) == 2 and all(p["io_cell"] == "sg13g2_IOPadVdd" for p in pads),
               f"two_pads: pads {pads}, want two in sg13g2_IOPadVdd")
    if len(pads) == 2:
        total = pads[0]["current_ma"] + pads[1]["current_ma"]
        chk.expect(abs(total - 45) < 0.01 * 45 and 0.74 < pads[0]["current_ma"] / total < 0.80,
                   f"two_pads: pad currents {[p['current_ma'] for p in pads]}, want 45 mA with 74 to 80 % on the first")
        chk.expect(all(p["limit_ma"] is not None and abs(p["limit_ma"] - 32) < 0.05 * 32 for p in pads),
                   f"two_pads: pad limits {[p['limit_ma'] for p in pads]}, want 32 mA")
    chk.expect(any("add a pad" in n for n in entry.get("notes", [])), f"two_pads: notes {entry.get('notes')}")
    # the pad's limit counts its own metal up to the IO cell: the 2 um neck (32 mA), not the 3 um strip (48 mA)
    body = check_case("pad_neck", pad_neck, "nets:\n  P:\n    loads:\n      - {label: L, current_ma: 40, source: test}\n",
                      1, "fail", "solve", 40 / 32, tol=0.03, net="P")
    entry = net_of(body, "P") or {}
    pads = entry.get("pads", [])
    chk.expect(len(pads) == 1 and pads[0]["limit_ma"] is not None and abs(pads[0]["limit_ma"] - 32) < 0.05 * 32,
               f"pad_neck: pads {pads}, want one with a limit of 32 mA")
    chk.expect(any("add a pad" in n for n in entry.get("notes", [])), f"pad_neck: notes {entry.get('notes')}")
    # a black box drops parent metal outside its pins on S and on X, and only the landing on the checked net S warns
    body = check_case("landing", landing, "black_box: [lb]\n" + ONE_LOAD % "0.2", 0, "pass", "floor")
    chk.expect(any("lb 1 (first at (24.25, 4.5) on Metal2)" in w for w in body.get("warnings", [])) and
               not any("lb 2" in w for w in body.get("warnings", [])),
               f"landing: warnings {body.get('warnings')}, want lb once at (24.25, 4.5)")
    # the pad's limit comes from the unreduced rows of its span: its 2 um neck (32 mA, 33 mA there) is the limit
    # although a narrower neck outside the span shares its 20 um tile, and the fail asks for another pad
    body = check_case("pad_tile", pad_tile, "nets:\n  P:\n    loads:\n      - {label: L, current_ma: 33, source: test}\n",
                      1, "fail", "solve", net="P")
    entry = net_of(body, "P") or {}
    pads = entry.get("pads", [])
    chk.expect(len(pads) == 1 and pads[0]["limit_ma"] is not None and abs(pads[0]["limit_ma"] - 32) < 0.05 * 32,
               f"pad_tile: pads {pads}, want one with a limit of 32 mA")
    chk.expect(any("add a pad" in n for n in entry.get("notes", [])), f"pad_tile: notes {entry.get('notes')}")
    # a named source beside the openings makes each opening of its polygon a source of its own
    body = check_case("named_beside", named_beside, "nets:\n  P:\n    sources: [P]\n    loads:\n"
                      "      - {label: L, current_ma: 45, source: test}\n", 1, "fail", "solve", net="P")
    pads = sorted((net_of(body, "P") or {}).get("pads", []), key=lambda p: p["at_um"][0])
    chk.expect(len(pads) == 2 and 0.74 < pads[0]["current_ma"] / 45 < 0.80
               and all(p["limit_ma"] and abs(p["limit_ma"] - 32) < 0.05 * 32 for p in pads),
               f"named_beside: pads {pads}, want two, 74 to 80 % on the first, limits of 32 mA")
    # two analog pads share 40 mA: each pad pin is held against its own pad's current, not the net's 40 mA
    body = check_case("two_analog", two_analog, "nets:\n  P:\n    loads:\n      - {label: Q, current_ma: 40, source: test}\n",
                      0, "pass", "solve", net="P")
    ratios = [p["ratio"] for p in body.get("rated_pins", []) if p["pin"].endswith("/pad")]
    chk.expect(len(ratios) == 2 and all(abs(r - 20 / 27) < 0.05 for r in ratios),
               f"two_analog: pad pin ratios {ratios}, want about {20 / 27:.3f} each")
    # padres joined to its own pad carries no DC and is not rated
    body = check_case("own_pad", own_pad, "nets:\n  P:\n    loads:\n      - {label: Q, current_ma: 20, source: test}\n",
                      0, "pass", "screen", net="P")
    padres = [p for p in body.get("rated_pins", []) if p["pin"].endswith("/padres")]
    chk.expect(len(padres) == 1 and padres[0]["current_ma"] is None,
               f"own_pad: padres {padres}, want it unrated")
    # a resistor marker in a leaf black box keeps its two pins apart, so NB is no load of NA
    body = check_case("tie", tie, "black_box: [tiec]\nnets:\n  NA:\n    sources: [NA]\n    loads:\n"
                      "      - {label: NB, current_ma: 0.2, source: test}\n", 2)
    chk.expect("not on this net" in body.get("error", ""), f"tie: {body.get('error')}")
    # IHP's analog pad: its padres pin reaches its Metal2 through one Via2, so 0.5 mA entered on Metal3 fails at
    # that via (0.4 mA) although the pin's rating is 0.6 mA, and the note asks to move the net to pad
    real = os.path.join(out, "analog_real.gds")
    write_analog_real(real)
    write_text(os.path.join(out, "analog_real.yaml"),
               "nets:\n  L:\n    loads:\n      - {label: L, current_ma: 0.5, source: test}\n")
    code, body, err = run(["check", *common, "-c", "analog_real", "-b", os.path.join(out, "analog_real.yaml"), real])
    entry = net_of(body, "L") or {}
    notes = " ".join(entry.get("notes", []))
    chk.expect(code == 1 and entry.get("worst_ratio") is not None and abs(entry["worst_ratio"] - 1.25) < 0.03
               and "move it to the pin without the resistor" in notes and "add a pad" not in notes,
               f"analog_real: exit {code}, ratio {entry.get('worst_ratio')}, notes {entry.get('notes')} {err.strip()}")
    # the analog pad: 1 mA on padres (0.6 mA) fails, the net solved from the padres pin as its source, and 30 mA on
    # pad (27 mA) fails although its wide metal passes the screen
    analog = "nets:\n  L:\n    loads:\n      - {label: L, current_ma: %s, source: test}\n" \
             "  P:\n    loads:\n      - {label: Q, current_ma: %s, source: test}\n"
    body = check_case("analog_fail", analog_pad, analog % ("1.0", "30"), 1, "fail", "solve", 1.0 / 0.6, tol=0.02,
                      net="L")
    entry = net_of(body, "L") or {}
    chk.expect(any("connect the net to pad" in n for n in entry.get("notes", [])),
               f"analog_fail: notes on L {entry.get('notes')}")
    entry = net_of(body, "P") or {}
    chk.expect(entry.get("verdict") == "fail" and entry.get("stage") == "screen"
               and abs((entry.get("worst_ratio") or 0) - 30 / 27) < 1e-6,
               f"analog_fail: P {entry.get('verdict')} at {entry.get('stage')}, ratio {entry.get('worst_ratio')}")
    body = check_case("analog_pass", analog_pad, analog % ("0.5", "20"), 0, "pass", "screen", 0.5 / 0.6, tol=1e-6,
                      net="L")
    ratios = sorted((p["pin"], p["ratio"]) for p in body.get("rated_pins", []))
    chk.expect(len(ratios) == 2 and abs(ratios[0][1] - 20 / 27) < 1e-3 and abs(ratios[1][1] - 0.5 / 0.6) < 1e-3,
               f"analog_pass: rated pins {ratios}")
    # 2 mA spread over five cells of a 0.44 um rail (0.44 mA): close to 2 mA flows past the source
    body = check_case("rail", rail, "black_box: [sc]\nnets:\n  S:\n    sources: [S]\n    loads:\n"
                      "      - {cells: [sc], pin: VDD, current_ma: 2, source: test}\n", 1, "fail", "solve")
    entry = net_of(body, "S")
    chk.expect(entry is not None and entry["worst_ratio"] is not None and 3.5 < entry["worst_ratio"] < 4.6,
               f"rail: worst ratio {entry and entry['worst_ratio']}, want 3.5 to 4.6")
    # a cell placed twice carries its label OUT_I into the copy that the top names OUT_Q: the budget's OUT_I is the
    # net that the label names, so its 0.4 mA reach tw on that net alone (the screen passes them on 0.5 um of Metal1)
    body = check_case("twice_placed", twice_placed, "black_box: [tw]\nnets:\n  OUT_I:\n    sources: [OUT_I]\n"
                      "    loads:\n      - {cells: [tw], pin: B, current_ma: 0.4, source: test}\n", 0, "pass",
                      "screen", net="OUT_I")
    entry = net_of(body, "OUT_I") or {}
    with open(body.get("report", os.devnull), encoding="utf-8") as fh:
        text = fh.read()
    chk.expect(abs(entry.get("current_ma", 0) - 0.4) < 1e-9 and net_of(body, "OUT_Q") is None and "sits on" not in text,
               f"twice_placed: OUT_I {entry.get('current_ma')} mA, OUT_Q checked {net_of(body, 'OUT_Q') is not None}, "
               f"label warning {'sits on' in text}")
    # the stub cells join the parent by their rails, which a black box drops, so their VDD pin is on no net of the
    # budget. As net_pins (black boxes too) each pin is all the metal of its net in the cell, the rails are one node,
    # and the 1.5 mA cross the 0.5 um Metal2 feed (1 mA), 1.5 of it
    stub = ("%s: [stub]\nnets:\n  S:\n    sources: [S]\n    loads:\n"
            "      - {cells: [stub], pin: VDD, current_ma: 1.5, source: test}\n")
    check_case("stub_pins", stub_cells, stub % "black_box", 2)
    check_case("stub_nets", stub_cells, stub % "net_pins", 1, "fail", "solve", 1.5)
    # two VDD rails of a net_pins cell that the cell does not join stay two nodes: the 0.8 mA of L and half of the
    # cell's 0.01 mA cross the 0.2 um Metal2 link in the parent (0.6 mA)
    check_case("split_rails", split_rails, "net_pins: [two]\nnets:\n  S:\n    sources: [S]\n    loads:\n"
               "      - {label: L, current_ma: 0.8, source: test}\n"
               "      - {cells: [two], pin: VDD, current_ma: 0.01, source: test}\n", 1, "fail", "solve", 0.805 / 0.6,
               tol=0.03)
    # two such rails on two nets of the parent stay two nets, each fed by its own source
    body = check_case("split_apart", split_apart, "net_pins: [two]\nnets:\n  S:\n    sources: [S]\n    loads:\n"
                      "      - {cells: [two], pin: VDD, current_ma: 0.8, source: test}\n  T:\n    sources: [T]\n"
                      "    loads:\n      - {cells: [two], pin: VDD, current_ma: 0.8, source: test}\n", 0, "pass")
    chk.expect([(net_of(body, n) or {}).get("net") for n in "ST"] == ["S", "T"],
               f"split_apart: nets {[n['net'] for n in body.get('nets', [])]}, want S and T apart")
    # a cells load splits evenly over the two rails: 0.8 of the 1.6 mA cross the link, at x 4.10 wherever the report
    # places its equal sections
    body = check_case("split_cells", split_cells, "net_pins: [two]\nnets:\n  S:\n    sources: [S]\n    loads:\n"
                      "      - {cells: [two], pin: VDD, current_ma: 1.6, source: test}\n", 1, "fail", "solve")
    got = row_ma(body, "(4.10, ")
    chk.expect(got is not None and abs(got - 0.8) < 1e-3, f"split_cells: link {got} mA, want 0.8")
    # a pin shape on no net of the cell takes no share, so no current crosses the link to it
    body = check_case("split_loose", split_loose, "net_pins: [lp]\nnets:\n  S:\n    sources: [S]\n    loads:\n"
                      "      - {cells: [lp], pin: VDD, current_ma: 1.6, source: test}\n", 1, "fail", "solve")
    chk.expect(row_ma(body, "(4.10, ") is None, f"split_loose: link {row_ma(body, '(4.10, ')} mA, want none")
    # a cells load splits per instance first: one takes 0.45 of the 0.9 mA through its 0.2 um feed (0.6 mA)
    check_case("split_mixed", split_mixed, "net_pins: [two, one]\nnets:\n  S:\n    sources: [S]\n    loads:\n"
               "      - {cells: [two, one], pin: VDD, current_ma: 0.9, source: test}\n", 0, "pass", "solve", 0.75,
               tol=0.01)
    # a view would join the rails of a net_pins cell into one node, so it is refused
    sv_gds = os.path.join(out, "split_view_two.gds")
    sv = pya.Layout()
    sv.dbu = 0.001
    two_rails(sv)
    sv.write(sv_gds)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", os.path.join(out, "split_view_two_current.yaml"), "--gds",
                           sv_gds, "--cell", "two", "--source", "test", "--current", "VDD=1.6"])
    chk.expect(code == 0, f"view split_view: exit {code} {err.strip()}")
    body = check_case("split_view", split_cells, "net_pins: [two]\nviews:\n  - {view: split_view_two_current.yaml}\nnets:\n"
                      "  S:\n    sources: [S]\n", 2)
    chk.expect("net_pins cell" in (body.get("error") or ""), f"split_view: error {body.get('error')}")
    # a macro's budget without a pad: both pin shapes of VDD feed the line, the unlabelled one too, so each half of
    # the 0.5 um Metal1 (0.5 mA) carries 0.4 mA
    body = check_case("pin_fed", pin_fed, "nets:\n  VDD:\n    loads:\n      - {label: L, current_ma: 0.8, source: test}\n",
                      0, "pass", "solve", 0.8, net="VDD")
    entry = net_of(body, "VDD")
    chk.expect(entry is not None and any("2 pin shapes" in n for n in entry.get("notes", [])),
               f"pin_fed: notes {entry and entry.get('notes')}, want the two pin shapes as sources")
    chk.expect(entry is not None and entry.get("pads") == [], f"pin_fed: pads {entry and entry.get('pads')}, want none")
    # a pin shape wider than its stripe still feeds it where they overlap
    check_case("pin_wide", pin_wide, "nets:\n  VDD:\n    loads:\n      - {label: L, current_ma: 0.8, source: test}\n",
               0, "pass", "solve", 0.8, net="VDD")
    # a macro's budget can take the current of a pin from the macro's own view, which must fit the layout: 0.8 mA over
    # eight cells of the rail, about 0.4 mA through its 0.44 um next to each stripe
    pr_gds = os.path.join(out, "pin_rail.gds")
    write_gds(pr_gds, "pin_rail", pin_rail)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", os.path.join(out, "pin_rail_current.yaml"),
                           "--gds", pr_gds, "--source", "test", "--current", "VDD=0.8"])
    chk.expect(code == 0, f"view pin_rail: exit {code} {err.strip()}")
    from_view = ("black_box: [sc]\nnets:\n  VDD:\n    loads:\n"
                 "      - {cells: [sc], pin: VDD, view: pin_rail_current.yaml}\n")
    body = check_case("pin_rail", pin_rail, from_view, 0, "pass", "solve", net="VDD")
    entry = net_of(body, "VDD")
    chk.expect(entry is not None and abs(entry["current_ma"] - 0.8) < 1e-9 and 0.8 < entry["worst_ratio"] < 1.0,
               f"pin_rail: {entry and (entry['current_ma'], entry['worst_ratio'])}, want 0.8 mA at 0.8 to 1.0")
    shutil.copy(pr_gds, os.path.join(out, "pin_rail_other.gds"))
    write_gds(pr_gds, "pin_rail", lambda ly, c: (pin_rail(ly, c), box(c, ly, M3, 0, 0, 1, 1)))
    code, body, err = run(["check", *common, "-b", os.path.join(out, "pin_rail.yaml"), pr_gds])
    chk.expect(code == 2 and "stale" in err + json.dumps(body), f"pin_rail stale view: exit {code} {err.strip()[:80]}")
    write_text(os.path.join(out, "pin_rail_moved.yaml"), from_view.replace("pin_rail_current", "pin_rail_old"))
    other = os.path.join(out, "pin_rail_other.gds")
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", os.path.join(out, "pin_rail_old.yaml"),
                           "--gds", other, "--source", "test", "--current", "VDD=0.8"])
    code, body, err = run(["check", *common, "-b", os.path.join(out, "pin_rail_moved.yaml"), pr_gds])
    chk.expect(code == 2 and "written for" in err + json.dumps(body),
               f"pin_rail view of another layout: exit {code} {err.strip()[:80]}")
    # the marker cap keeps the worst over all nets: one marker left goes to the fail of the second net
    mod = importlib.machinery.SourceFileLoader("sak_cd", shutil.which("sak-current-density.py")).load_module()
    mod.MARKERS_TOTAL = 1
    row = {"layer": "Metal1", "element": "Metal1", "current_ma": 1.0, "limit_ma": None, "ratio": None,
           "box": pya.Box(0, 0, 100, 100)}
    cases = [types.SimpleNamespace(net=types.SimpleNamespace(name="A"), rows=[dict(row), dict(row)]),
             types.SimpleNamespace(net=types.SimpleNamespace(name="B"), rows=[dict(row, limit_ma=0.5, ratio=2.0)])]
    mk = os.path.join(out, "cap.lyrdb")
    got = mod.write_markers(mk, types.SimpleNamespace(top=types.SimpleNamespace(name="cap"), dbu=0.001), cases, 0.5)
    with open(mk, encoding="utf-8") as fh:
        text = fh.read()
    chk.expect(got == (1, 3) and "above the limit" in text and "unresolved" not in text,
               f"marker cap: {got}, want (1, 3) with the fail of B kept")
    # currents that differ only by the rounding of the solve (1e-15, it differs between CPUs) give equal ratios: of two
    # such sections the first in scan order is reported in either order, a section 1e-6 higher still wins, and a
    # section at its limit is at ratio 1 and passes
    mesh = types.SimpleNamespace(ext=types.SimpleNamespace(dbu=0.001, conductors=[{"name": "Metal2",
                                                                                   "limit": {"ma_per_um": 3.0}}]))
    for first, second, want in ((0.8 * (1 + 1e-15), 0.8, None), (0.8, 0.8 * (1 + 1e-6), 3250)):
        rows = [mod.Mesh._section_row(mesh, 0, ma, 200, False, pya.Box(4000, y, 4200, y + 500)) | {"dir": 1}
                for y, ma in ((0, first), (3000, second))]
        for order in (rows, rows[::-1]):
            got = [mod.Mesh._worst_per_tile(mesh, order)[0]["box"].center().y,
                   mod.Mesh._span_worst(order, [pya.Box(0, 0, 10000, 10000)])[0]["box"].center().y]
            exp = want if want is not None else order[0]["box"].center().y
            chk.expect(got == [exp, exp], f"rounded ratio: tile and span pick y {got}, want {exp}")
    at_limit = mod.Mesh._section_row(mesh, 0, 0.6 * (1 + 1e-15), 200, False, pya.Box(0, 0, 200, 500))["ratio"]
    chk.expect(at_limit == 1.0, f"rounded ratio: {at_limit!r} at the limit, want 1.0")
    # IR drop limits. pa at the far end of both rails and pb near their feeds share 0.25 mA. Each 0.5 um pixel link
    # is one square of Metal1, so pa sits behind 4 links at 0.25 mA, 3 at 0.25 mA less pb's quarters, 69 at
    # 0.125 mA and 3 of its own: 0.135 x 10.375 = 1.4006 mV on each rail, 2.8013 mV in all, and pb 0.135 x 1.5625 =
    # 0.2109 mV on each. Each rail alone stays below the 2 mV limit, their sum at pa does not, the entry for pb alone
    # passes (it would fail on pa's sum), and the 0.25 mA pass at the floor, so the limits have the nets solved.
    two = supply_pair([("pa", 38), ("pb", 2)], 0.25)
    limits = ("ir_drop:\n  - {supply: VDD, ground: VSS, max_mv: 2.0, source: spec}\n"
              "  - {supply: VDD, ground: VSS, cells: [pb], max_mv: 1.0, source: spec}\n"
              "  - {supply: VDD, ground: VSS, cells: [pa], max_mv: 3.0, source: spec}\n")
    body = check_case("pair_two", two, PAIR + limits, 1, "pass", "solve", net="VDD")
    got = [(e["verdict"], e["worst_load"], e["supply_mv"], e["ground_mv"], e["sum_mv"])
           for e in body.get("ir_drop", [])]
    want = [("fail", "pa", 1.4006, 1.4006, 2.8013), ("pass", "pb", 0.2109, 0.2109, 0.4219),
            ("pass", "pa", 1.4006, 1.4006, 2.8013)]
    chk.expect(len(got) == 3 and all(g[:2] == w[:2] and all(abs(a - b) < 0.01 * b for a, b in zip(g[2:], w[2:]))
                                     for g, w in zip(got, want)), f"pair_two: {got}, want {want}")
    chk.expect("for the IR limit, passes at the floor" in (net_of(body, "VDD") or {}).get("stage", ""),
               f"pair_two: stage {(net_of(body, 'VDD') or {}).get('stage')}, want solved for the IR limit")
    with open(body.get("markers", os.devnull), encoding="utf-8") as fh:
        text = fh.read()
    chk.expect("IR drop above its limit" in text, "pair_two: no marker for the IR drop above its limit")
    check_case("pair_none", two, PAIR, 0, "pass", "floor", net="VDD")
    # pa near the feed of VDD and far from that of VSS, pb the other way round: each loses 0.2109 + 1.3331 =
    # 1.5441 mV, below 2.2 mV, although the worst drops of the two rails would add up to 2.6663 mV
    body = check_case("pair_cross", supply_pair([("pa", 2), ("pb", 36)], 39.75),
                      PAIR + "ir_drop:\n  - {supply: VDD, ground: VSS, max_mv: 2.2, source: spec}\n", 0, "pass",
                      "solve", net="VDD")
    entry = (body.get("ir_drop") or [{}])[0]
    chk.expect(entry.get("verdict") == "pass" and abs(entry.get("sum_mv", 0) - 1.5441) < 0.01 * 1.5441,
               f"pair_cross: {entry}, want a pass at 1.5441 mV")
    for name, item, want in (("ir_key", "{supply: VDD, max: 5}", "unknown key"),
                             ("ir_cells", "{supply: VDD, ground: VSS, cells: [zz], max_mv: 5}", "no load of zz"),
                             ("ir_net", "{supply: VDDX, max_mv: 5}", "no net the budget checks")):
        body = check_case(name, two, PAIR + f"ir_drop:\n  - {item}\n", 2)
        chk.expect(want in body.get("error", ""), f"{name}: {body.get('error')}, want '{want}'")
    for name, item, want in (("ir_alias", "{supply: S, ground: L, max_mv: 5}", "same net"),
                             ("ir_bool", "{supply: S, max_mv: true}", "not a number")):
        body = check_case(name, strip(0.5), ONE_LOAD % "0.2" + f"ir_drop:\n  - {item}\n", 2)
        chk.expect(want in body.get("error", ""), f"{name}: {body.get('error')}, want '{want}'")
    # a macro with a current view on both rails, its pins joined into one node each: pmac at the far end draws 0.25 mA
    # behind 76 links of one square, 0.135 x 76 x 0.25 = 2.565 mV on each rail, 5.13 mV in all. That is 0.64 of 8 mV,
    # a marker in the warn band, and 1.14 of the 4.5 mV of the entry for pmac, a fail marker.
    pm_gds = os.path.join(out, "pmac.gds")
    layout = pya.Layout()
    layout.dbu = 0.001
    pin_cell(layout, "pmac")
    layout.write(pm_gds)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", os.path.join(out, "pmac_current.yaml"), "--gds",
                           pm_gds, "--source", "test", "--current", "VDD=0.25", "--current", "VSS=-0.25"])
    chk.expect(code == 0, f"view pmac: exit {code} {err.strip()}")
    body = check_case("pair_view", supply_pair([("pmac", 38)], 0.25),
                      "views:\n  - {view: pmac_current.yaml}\nnets:\n  VDD:\n    sources: [VDD]\n"
                      "  VSS:\n    sources: [VSS]\nir_drop:\n  - {supply: VDD, ground: VSS, max_mv: 8, source: spec}\n"
                      "  - {supply: VDD, ground: VSS, cells: [pmac], max_mv: 4.5, source: spec}\n", 1, "pass", "solve",
                      net="VDD")
    got = [(e["verdict"], e["worst_load"], e["sum_mv"]) for e in body.get("ir_drop", [])]
    chk.expect([g[:2] for g in got] == [("pass", "pmac"), ("fail", "pmac")]
               and all(abs(g[2] - 5.13) < 0.01 * 5.13 for g in got), f"pair_view: {got}, want 5.13 mV, pass and fail")
    with open(body.get("markers", os.devnull), encoding="utf-8") as fh:
        text = fh.read()
    chk.expect("IR drop between 0.5 and 1 of its limit" in text and "IR drop above its limit" in text,
               "pair_view: want an IR marker in the warn band and one above the limit")
    # label loads have no instance, so a limit with a ground cannot pair them: LV at the far end of VDD and LG at that
    # of VSS (79 links, 2.666 mV each) are judged one net at a time, with a warning
    labels = supply_pair([], 0.25, lambda ly, c: (label(c, ly, M1_TEXT, "LV", 39.75, 3.75),
                                                  label(c, ly, M1_TEXT, "LG", 39.75, 0.25)))
    body = check_case("pair_labels", labels, "nets:\n  VDD:\n    sources: [VDD]\n    loads:\n"
                      "      - {label: LV, current_ma: 0.25, source: test}\n  VSS:\n    sources: [VSS]\n    loads:\n"
                      "      - {label: LG, current_ma: -0.25, source: test}\n"
                      "ir_drop:\n  - {supply: VDD, ground: VSS, max_mv: 4, source: spec}\n", 0, "pass", "solve",
                      net="VDD")
    entry = (body.get("ir_drop") or [{}])[0]
    chk.expect(abs(entry.get("sum_mv", 0) - 2.666) < 0.01 * 2.666
               and any("sit on only one of VDD and VSS" in w for w in body.get("warnings", [])),
               f"pair_labels: {entry}, warnings {body.get('warnings')}, want 2.666 mV and the warning")
    # the drop over a pad's span: 30 mA cross 40 um of 3 um TopMetal2 from the edge of the pad metal to the far side
    # of the IO cell, 40 / 3 squares, 30 x 0.0145 x 40 / 3 = 5.8 mV, plus at most 3 % in the pad metal past the
    # opening. The 20 um of the line beyond the cell add 30 x 0.0145 x 20 / 3 = 2.9 mV at L, outside the span, plus up
    # to 5 % where the current crowds into the one piece under the label. A limit on one net (no ground) has the net
    # solved, which passes at the screen.
    body = check_case("pad_drop", pad_drop, "nets:\n  P:\n    loads:\n      - {label: L, current_ma: 30, source: test}\n"
                      "ir_drop:\n  - {supply: P, max_mv: 50, source: spec}\n", 0, "pass", "solve", net="P")
    entry = net_of(body, "P") or {}
    pads = entry.get("pads", [])
    drop = pads[0]["drop_mv"] if len(pads) == 1 else None
    chk.expect(drop is not None and 5.8 <= drop <= 5.8 * 1.03, f"pad_drop: pads {pads}, want one with 5.8 to 5.97 mV")
    limit = (body.get("ir_drop") or [{}])[0]
    chk.expect(drop is not None and limit.get("ground") is None and limit.get("ground_mv") == 0
               and 2.9 <= limit.get("sum_mv", 0) - drop <= 2.9 * 1.05,
               f"pad_drop: limit {limit}, want the drop at L 2.9 to 3.05 mV above the pad's")
    chk.expect("passes at the screen" in entry.get("stage", ""), f"pad_drop: stage {entry.get('stage')}")
    # the unlabelled stripe takes the name VDD from the stripe it joins inside the macro, so its 1 mA reaches S
    mm_gds = os.path.join(out, "mm.gds.gz")
    mm_view = os.path.join(out, "mm_current.yaml")
    layout = pya.Layout()
    layout.dbu = 0.001
    two_stripes(layout, layout.create_cell("unused"))
    layout.delete_cell(layout.cell("unused").cell_index())
    layout.write(mm_gds)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", mm_view, "--gds", mm_gds, "--state", "active",
                           "--source", "test", "--current", "VDD=1"])
    chk.expect(code == 0, f"view mm (gzipped GDS): exit {code} {err.strip()}")
    body = check_case("stripes", two_stripes, "views:\n  - {view: mm_current.yaml, state: active}\n"
                      "nets:\n  S:\n    sources: [S]\n", 0, "pass", "screen")
    entry = net_of(body, "S")
    chk.expect(entry is not None and abs(entry["current_ma"] - 1.0) < 1e-9,
               f"stripes: current of S {entry and entry['current_ma']}, want 1.0")

    # the view from a data file of '<pin> <ampere>' lines and from an OpenSTA power report
    data = os.path.join(out, "currents.txt")
    write_text(data, "# from ngspice\nVDD 0.0012\nVSS -0.0012\n")
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", os.path.join(out, "vm_data.yaml"), "--gds",
                           os.path.join(out, "strip_fail.gds"), "--state", "active", "--source", "test", "--data",
                           data])
    chk.expect(code == 2 and "no pin label" in body.get("error", ""),
               f"--data with unknown pins: exit {code}, {body.get('error')}")
    rpt = os.path.join(out, "power.rpt")
    write_text(rpt, "Group  Internal  Switching  Leakage  Total\nTotal  1.0e-3  2.0e-3  3.0e-4  3.3e-3  100.0%\n")
    for kind, extra, want in (("--data", [data], 1.2), ("--sta-power", [rpt, "--supply", "VDD=1.5", "--ground", "VSS"],
                                                        2.2)):
        vm = os.path.join(out, "vm2.gds")
        write_gds(vm, "vm", view_macro)
        code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", os.path.join(out, "vm2.yaml"), "--gds", vm,
                               "--state", "active", "--source", "test", kind, *extra])
        got = body.get("pins_ma", {}).get("VDD")
        chk.expect(code == 0 and got is not None and abs(got - want) < 1e-9, f"view {kind}: VDD {got}, want {want}")

    # a black-box macro with a current view: 2 mA through 0.8 um of Metal2 (1.6 mA)
    mac_gds = os.path.join(out, "mac.gds")
    mac_view = os.path.join(out, "mac_current.yaml")
    write_macro(mac_gds)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", mac_view, "--gds", mac_gds, "--state", "active",
                           "--source", "test", "--current", "VDD=2"])
    chk.expect(code == 0, f"view: exit {code} {err.strip()}")
    budget = "views:\n  - {view: mac_current.yaml, state: active}\nnets:\n  VDD:\n    sources: [VDD]\n"
    check_case("macro", chip, budget, 1, "fail", "solve", 2.0 / 1.6, net="VDD")
    # writing the same macro again a second later changes only the GDS time stamps, the view stays valid
    time.sleep(1.1)
    write_macro(mac_gds)
    code, body, err = run(["check", *common, "-b", os.path.join(out, "macro.yaml"), os.path.join(out, "macro.gds")])
    chk.expect(code == 1, f"view after a rewrite with the same content: exit {code}, want 1 {body.get('error')}")
    # one more shape in the macro makes the view stale
    write_macro(mac_gds, extra=True)
    code, body, err = run(["check", *common, "-b", os.path.join(out, "macro.yaml"), os.path.join(out, "macro.gds")])
    chk.expect(code == 2 and "stale" in body.get("error", ""), f"stale view: exit {code}, {body.get('error')}")
    # a view written for the changed macro does not fit the chip, which still holds the old copy
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", mac_view, "--gds", mac_gds, "--state", "active",
                           "--source", "test", "--current", "VDD=2"])
    code, body, err = run(["check", *common, "-b", os.path.join(out, "macro.yaml"), os.path.join(out, "macro.gds")])
    chk.expect(code == 2 and "another version" in body.get("error", ""),
               f"chip with an old copy of the macro: exit {code}, {body.get('error')}")
    write_macro(mac_gds)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", mac_view, "--gds", mac_gds, "--state", "active",
                           "--source", "test", "--current", "VDD=2"])
    # --json before the subcommand, a budget net without a load, and a load current that is no number
    code, body, err = run(["--json", "check", "-t", "ihp-sg13g2", "-w", out, "-b", os.path.join(out, "macro.yaml"),
                           os.path.join(out, "macro.gds")])
    chk.expect(code == 1 and body.get("tool") == TOOL_NAME, f"--json before check: exit {code}, {err.strip()[:80]}")
    body = check_case("no_load", strip(0.5), "nets:\n  S:\n    sources: [S]\n", 0, "no load")
    chk.expect(any("no load" in w for w in body.get("warnings", [])), f"no_load: warnings {body.get('warnings')}")
    body = check_case("not_number", strip(0.5), ONE_LOAD % "lots", 2)
    chk.expect("not a number" in body.get("error", ""), f"not_number: {body.get('error')}")
    # a pin whose second shape the chip leaves unconnected: that part is fed by the macro and drops out
    sp_gds = os.path.join(out, "sp_macro.gds")
    sp_view = os.path.join(out, "sp_current.yaml")
    layout = pya.Layout()
    layout.dbu = 0.001
    split_pin(layout, layout.create_cell("unused"))
    layout.delete_cell(layout.cell("unused").cell_index())
    layout.write(sp_gds)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", sp_view, "--gds", sp_gds, "--source", "test",
                           "--current", "VDD=1"])
    chk.expect(code == 0 and body.get("state") == "default", f"view without --state: {body.get('state')}, want default")
    body = check_case("split_pin", split_pin, "views:\n  - {view: sp_current.yaml}\n"
                      "nets:\n  S:\n    sources: [S]\n", 0, "pass", "screen")
    chk.expect(len(body.get("nets", [])) == 1, f"split_pin: {len(body.get('nets', []))} nets checked, want 1")

    # a macro checked on its own: VDD (1 mA on 0.3 um) stays unresolved, VSS (0.1 mA) passes at the floor, and OUT,
    # which carries no pin current but reaches a diffusion, is bounded by the macro's whole 1 mA and stays unresolved
    vm_gds = os.path.join(out, "vm.gds")
    vm_view = os.path.join(out, "vm_current.yaml")
    write_gds(vm_gds, "vm", view_macro)
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", vm_view, "--gds", vm_gds, "--state", "active",
                           "--source", "test", "--current", "VDD=1", "--current", "VSS=-0.1"])
    chk.expect(code == 0 and body.get("warnings"), f"view vm: exit {code}, want a warning on the unbalanced pins")
    code, body, err = run(["check", *common, "-v", vm_view, vm_gds])
    chk.expect(code == 0, f"view mode: exit {code}, want 0 {err.strip()}")
    for name, verdict in (("VDD", "unresolved"), ("VSS", "pass"), ("OUT", "unresolved")):
        entry = net_of(body, name)
        chk.expect(entry is not None and entry["verdict"] == verdict,
                   f"view mode {name}: {entry and entry['verdict']}, want {verdict}")
    # the warning says that the two unresolved nets are not checked and names VDD, the one with a pin current
    chk.expect(any("2 nets stay unresolved, so their wiring is not checked" in w and "VDD 1.000 mA" in w
                   and "VSS" not in w for w in body.get("warnings", [])),
               f"view mode: warnings {body.get('warnings')}, want the unresolved nets and VDD named")
    code, body, err = run(["view", "--json", "-t", "ihp-sg13g2", "-o", vm_view, "--gds", vm_gds, "--state", "idle",
                           "--source", "test", "--current", "VDD=0.01", "--current", "VSS=-0.01"])
    chk.expect(code == 0, f"view vm state idle: exit {code}, want 0 {err.strip()}")
    code, body, err = run(["check", *common, "-v", vm_view, vm_gds])
    chk.expect(code == 2 and "name one" in body.get("error", ""), f"two states without -s: exit {code}, want 2")
    code, body, err = run(["check", *common, "-v", vm_view, "-s", "idle", vm_gds])
    chk.expect(code == 0 and net_of(body, "VDD") and net_of(body, "VDD")["verdict"] == "pass",
               f"state idle: exit {code}, want 0 and VDD passing")
    # the view must belong to the layout checked with it
    code, body, err = run(["check", *common, "-v", vm_view, "-s", "active", os.path.join(out, "strip_fail.gds")])
    chk.expect(code == 2, f"view of another layout: exit {code}, want 2")
    # a PDK without a metal stack is a usage error
    code, body, err = run(["check", "--json", "-t", "asap7", "-w", out, "-v", vm_view, "-s", "active", vm_gds])
    chk.expect(code == 3, f"PDK without a metal stack: exit {code}, want 3")

    # a metal resistor is metal: the current flows through it and its 1 um of Metal1 (1 mA) is judged, 1.2 mA is 1.2
    check_case("metal_res", metal_res, ONE_LOAD % "1.2", 1, "fail", "solve", 1.2)

    # a macro on its own with --black-box: OUT reaches a diffusion only inside bxdev, so read in full it is
    # bounded by the whole 2 mA and unresolved, and with bxdev as a black box it carries no current
    bx_gds = os.path.join(out, "bx.gds")
    bx_view = os.path.join(out, "bx_current.yaml")
    write_gds(bx_gds, "bx", bx_macro)
    run(["view", "-t", "ihp-sg13g2", "-o", bx_view, "--gds", bx_gds, "--source", "test", "--current", "VDD=2",
         "--current", "VSS=-2"])
    code, body, err = run(["check", *common, "-v", bx_view, bx_gds])
    entry = net_of(body, "OUT")
    chk.expect(code == 0 and entry is not None and entry["verdict"] == "unresolved",
               f"bx read in full: exit {code}, OUT {entry and entry['verdict']}, want unresolved")
    code, body, err = run(["check", *common, "-v", bx_view, "--black-box", "bxdev", bx_gds])
    chk.expect(code == 0 and net_of(body, "OUT") is None, f"bx with --black-box: exit {code}, OUT {net_of(body, 'OUT')}")
    code, body, err = run(["check", *common, "-b", os.path.join(out, "macro.yaml"), "--black-box", "x",
                           os.path.join(out, "macro.gds")])
    chk.expect(code == 3, f"--black-box with -b: exit {code}, want 3")

    # sky130A (tech LEF at Tj = 90 C): 0.5 um of met1 holds 2.8 x 0.5 = 1.4 mA, so 2 mA is 1.429 of it, and the
    # 19.5 um between the labels are 0.125 * 19.5 / 0.5 = 4.875 Ohm
    common[4] = "sky130A"
    check_case("sky_strip", sky_strip, ONE_LOAD % "2.0", 1, "fail", "solve", 2.0 / 1.4, ir=2.0 * 0.125 * 19.5 / 0.5)
    check_case("sky_strip_pass", sky_strip, ONE_LOAD % "1.0", 0, "pass", "screen")
    # two mcons share 1 mA through the solve of li1 (12.8 Ohm/sq): 0.5 mA each against 0.36 mA
    check_case("sky_mcon", sky_mcon, ONE_LOAD % "1.0", 1, "fail", "solve", 0.5 / 0.36, tol=0.03)
    # the island inside a ring-shaped resistor marker belongs to the plate's net, 5 mA through 20 um of met3 pass
    check_case("sky_ring", sky_ring, ONE_LOAD % "5.0", 0, "pass", "screen")
    # gf180mcuD (design manual at 125 C): 0.5 um of Metal1 holds 0.67 x 0.5 = 0.335 mA, and the line is
    # 0.09 * 19.5 / 0.5 = 3.51 Ohm. Below one Poly2 contact (0.14 mA, the floor) nothing is looked at.
    common[4] = "gf180mcuD"
    check_case("gf_strip", gf_strip, ONE_LOAD % "0.5", 1, "fail", "solve", 0.5 / 0.335, ir=0.5 * 0.09 * 19.5 / 0.5)
    check_case("gf_floor", gf_strip, ONE_LOAD % "0.1", 0, "pass", "floor")
    # a gf180mcuD macro fed at its two pin shapes on datatype 10: 0.4 mA through each half of 0.5 um Metal1 (0.335 mA)
    check_case("gf_pin_fed", gf_pin_fed, "nets:\n  VDD:\n    loads:\n      - {label: L, current_ma: 0.8, source: x}\n",
               1, "fail", "solve", 0.4 / 0.335, net="VDD")
    # COMP is a DC path: OUT, without a pin current, is bounded by the macro's whole 1 mA and stays unresolved
    gm_gds = os.path.join(out, "gm.gds")
    gm_view = os.path.join(out, "gm_current.yaml")
    write_gds(gm_gds, "gm", gf_macro)
    code, body, err = run(["view", "--json", "-t", "gf180mcuD", "-o", gm_view, "--gds", gm_gds, "--source", "test",
                           "--current", "VDD=1", "--current", "VSS=-1"])
    chk.expect(code == 0, f"view gm: exit {code} {err.strip()}")
    code, body, err = run(["check", *common, "-v", gm_view, gm_gds])
    entry = net_of(body, "OUT")
    chk.expect(code == 0 and entry is not None and entry["verdict"] == "unresolved",
               f"gf180mcuD OUT: exit {code}, {entry and entry['verdict']}, want unresolved {err.strip()[:80]}")
    return 1 if chk.errors else 0


if __name__ == "__main__":
    sys.exit(main())
