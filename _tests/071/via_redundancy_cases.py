#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Writes small SG13G2 layouts (and one each of sky130A and gf180mcuD) with a known number of net-opening cuts,
# runs sak-via-redundancy.py on each and compares. Used by test_via_redundancy_sg13g2.sh. Usage: python3 via_redundancy_cases.py <work_dir>
# Exit code 0 when every case matches, 1 otherwise.

import json
import os
import subprocess
import sys

try:
    import pya
except ImportError:
    import klayout.db as pya

ACTIV, CONT, M1, VIA1, M2 = (1, 0), (6, 0), (8, 0), (19, 0), (10, 0)
M1_PIN, M1_TEXT, M2_PIN, M2_TEXT = (8, 2), (8, 25), (10, 2), (10, 25)


def box(cell, layout, layer, x1, y1, x2, y2):
    cell.shapes(layout.layer(*layer)).insert(pya.DBox(x1, y1, x2, y2))


def label(cell, layout, layer, text, x, y):
    cell.shapes(layout.layer(*layer)).insert(pya.DText(text, x, y))


def via(cell, layout, x, y, layer=VIA1, size=0.19):
    box(cell, layout, layer, x - size / 2, y - size / 2, x + size / 2, y + size / 2)


def case(out_dir, name, build):
    layout = pya.Layout()
    layout.dbu = 0.001
    cell = layout.create_cell(name)
    build(cell, layout)
    renamed = [c.name for c in layout.each_cell() if "$" in c.name]
    assert not renamed, f"case {name}: cells renamed by a name clash: {renamed}"
    path = os.path.join(out_dir, f"{name}.gds")
    layout.write(path)
    return path


def single_no_room(c, ly):
    # Metal1 and Metal2 lines that overlap in a 0.5 um square with one Via1: no room for two cuts (0.70 needed)
    box(c, ly, M1, 0, 0, 10, 0.5)
    box(c, ly, M2, 9.5, 0, 10, 10)
    via(c, ly, 9.75, 0.25)
    label(c, ly, M1_TEXT, "A", 0.25, 0.25)
    label(c, ly, M2_TEXT, "A", 9.75, 9.75)


def single_room(c, ly):
    # the same with a 1.0 x 0.5 um overlap: two cuts fit along x
    box(c, ly, M1, 0, 0, 10, 0.5)
    box(c, ly, M2, 9.0, 0, 10, 10)
    via(c, ly, 9.5, 0.25)
    label(c, ly, M1_TEXT, "A", 0.25, 0.25)
    label(c, ly, M2_TEXT, "A", 9.5, 9.75)


def double_cut(c, ly):
    single_room(c, ly)
    via(c, ly, 9.25, 0.25)
    via(c, ly, 9.75, 0.25)


def stub(c, ly):
    # one Via1 to a Metal2 stub that holds no terminal
    box(c, ly, M1, 0, 0, 10, 0.5)
    box(c, ly, M2, 9.0, 0, 10, 3)
    via(c, ly, 9.5, 0.25)
    label(c, ly, M1_TEXT, "A", 0.25, 0.25)


def loop(c, ly):
    # two single cuts between the same two polygons at different places: neither opens the net
    box(c, ly, M1, 0, 0, 10, 0.5)
    box(c, ly, M2, 0, 0, 0.5, 5)
    box(c, ly, M2, 0, 4.5, 10, 5)
    box(c, ly, M2, 9.5, 0, 10, 5)
    via(c, ly, 0.25, 0.25)
    via(c, ly, 9.75, 0.25)
    label(c, ly, M1_TEXT, "A", 5, 0.25)
    label(c, ly, M2_TEXT, "A", 5, 4.75)


def contacts(c, ly):
    # diffusion with a column of three contacts (parallel, fine) and diffusion with one contact (opens the net)
    box(c, ly, ACTIV, 0, 0, 0.5, 2)
    box(c, ly, ACTIV, 3, 0, 3.5, 0.5)
    for y in (0.3, 0.8, 1.3):
        via(c, ly, 0.25, y, CONT, 0.16)
    via(c, ly, 3.25, 0.25, CONT, 0.16)
    box(c, ly, M1, 0.05, 0.1, 3.45, 0.4)
    box(c, ly, M1, 0.05, 0.1, 0.45, 1.5)
    label(c, ly, M1_TEXT, "B", 1.5, 0.25)


def dangling(c, ly):
    # a Via1 with no Metal2 above it
    box(c, ly, M1, 0, 0, 10, 0.5)
    via(c, ly, 5, 0.25)
    label(c, ly, M1_TEXT, "A", 0.25, 0.25)


def black_box(c, ly):
    # a black box with two pin stripes of one name, the parent reaches each with one via: the stripes are joined
    # inside the black box, so neither via opens the net
    mac = ly.create_cell("bb")
    for x in (0, 8):
        box(mac, ly, M2, x, 0, x + 2, 10)
        box(mac, ly, M2_PIN, x, 0, x + 2, 10)
        label(mac, ly, M2_TEXT, "VDD", x + 1, 5)
    c.insert(pya.DCellInstArray(mac.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M1, 0, 0, 31, 0.5)
    via(c, ly, 21, 0.25)
    via(c, ly, 29, 0.25)
    label(c, ly, M1_TEXT, "A", 0.25, 0.25)


def pinless(c, ly):
    # the parent lands a via on the Metal2 of a black-box cell that has no pin shapes: the black box drops that
    # metal, the via dangles, and the report names the cell
    cell = ly.create_cell("nopins")
    box(cell, ly, M2, 0, 0, 2, 2)
    c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M1, 0, 0, 22, 0.5)
    via(c, ly, 21, 0.25)
    label(c, ly, M1_TEXT, "A", 0.25, 0.25)


def ring(c, ly):
    # a black-box ring without pin shapes around a via that misses its Metal2: the ring's box holds the via, its
    # metal does not, so the via dangles on its own and the ring is not named
    cell = ly.create_cell("sealr")
    for x1, y1, x2, y2 in ((-5, -5, 35, -4), (-5, 4, 35, 5), (-5, -5, -4, 5), (34, -5, 35, 5)):
        box(cell, ly, M2, x1, y1, x2, y2)
    c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans()))
    dangling(c, ly)


def grown(c, ly):
    # a black box whose pin shape covers only the top of its Metal1 stripe, and a via from the parent's Metal2 onto
    # the bottom: the pin grows to its stripe, so the via is the one connection to the pin, not a dangling cut
    cell = ly.create_cell("bbg")
    box(cell, ly, M1, 0, 0, 2, 10)
    box(cell, ly, M1_PIN, 0, 6, 2, 10)
    label(cell, ly, M1_TEXT, "A", 1, 8)
    c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 2, 20.6, 2.5)
    via(c, ly, 20.3, 2.25)
    label(c, ly, M2_TEXT, "B", 0.25, 2.25)


def grown_merged(c, ly):
    # as grown, but the stripe is two raw shapes and the pin shape overlaps only the upper one: the pin grows to
    # the merged metal, so the via on the lower shape still reaches it
    cell = ly.create_cell("bbm")
    box(cell, ly, M1, 0, 6, 2, 10)
    box(cell, ly, M1, 0, 0, 2, 6.5)
    box(cell, ly, M1_PIN, 0, 8, 2, 10)
    label(cell, ly, M1_TEXT, "A", 1, 9)
    c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 2, 20.6, 2.5)
    via(c, ly, 20.3, 2.25)
    label(c, ly, M2_TEXT, "B", 0.25, 2.25)


def macro_landing(c, ly):
    # a macro (it has a subcell, so its pins do not grow): strap A lands on its first stripe below the pin shape
    # and touches no pin, strap B overlaps the second stripe over its pin shape and beyond it, so only A is lost
    sub = ly.create_cell("macl_sub")
    box(sub, ly, M1, 0, 0, 1, 1)
    mac = ly.create_cell("macl")
    mac.insert(pya.DCellInstArray(sub.cell_index(), pya.DTrans(pya.DVector(4, 4))))
    box(mac, ly, M2, 0, 0, 2, 10)
    box(mac, ly, M2_PIN, 0, 6, 2, 10)
    label(mac, ly, M2_TEXT, "VDD", 1, 8)
    box(mac, ly, M2, 8, 0, 10, 10)
    box(mac, ly, M2_PIN, 8, 0, 10, 4)
    label(mac, ly, M2_TEXT, "VSS", 9, 2)
    c.insert(pya.DCellInstArray(mac.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 2, 21, 3)
    label(c, ly, M2_TEXT, "A", 0.25, 2.5)
    box(c, ly, M2, 24, 3, 29, 6)
    label(c, ly, M2_TEXT, "B", 24.25, 4.5)


def on_metal2(c, ly, name, x, y):
    # a labelled Metal2 pad on one Via1 at x, y
    via(c, ly, x, y)
    box(c, ly, M2, x - 0.2, y - 0.2, x + 0.2, y + 0.2)
    label(c, ly, M2_TEXT, name, x, y)


def mom(marker, pins=True):
    # a Metal1 finger capacitor under the marker of a MoM capacitor, each plate with a pin shape and on one Via1, and a
    # Metal3 wire on one Via2 that only crosses it. Without pin shapes the wire could be a plate too, so it is left out.
    def build(c, ly):
        box(c, ly, (99, marker), 0, 0, 10, 6)
        for k, y in enumerate((0, 5.4)):
            box(c, ly, M1, 0, y, 10, y + 0.6)
            if pins:
                box(c, ly, (8, 2), 0, y, 10, y + 0.6)
            for x in range(k, 10, 2):
                box(c, ly, M1, x, 0.6 if k == 0 else 1, x + 0.3, 5 if k == 0 else 5.4)
            on_metal2(c, ly, "AB"[k], 4, y + 0.3)
        if not pins:
            return
        box(c, ly, (30, 0), -5, 2.5, 15, 3)
        box(c, ly, M2, -5, 2.5, -4.5, 3)
        via(c, ly, -4.75, 2.75, (29, 0), 0.19)
        label(c, ly, M2_TEXT, "X", -4.75, 2.75)
    return build


def resistor(c, ly):
    # a poly resistor as the PCells draw it, GatPoly only at the heads beside the marker PolyRes, and the Metal1 of
    # each head on one Via1
    box(c, ly, (128, 0), 0, 0.5, 1, 5.5)
    for k, y in enumerate((0, 5.5)):
        box(c, ly, (5, 0), 0, y, 1, y + 0.5)
        for x in (0.3, 0.7):
            via(c, ly, x, y + 0.25, CONT, 0.16)
        box(c, ly, M1, 0, y, 1, y + 0.5)
        on_metal2(c, ly, "AB"[k], 0.5, y + 0.25)


def bipolar(c, ly):
    # base and emitter of an HBT, Metal1 under the marker TRANS without Activ or GatPoly, each on one Via1
    box(c, ly, (26, 0), 0, 0, 4, 4)
    for name, y in ("B", 0.5), ("E", 2.5):
        box(c, ly, M1, 0.5, y, 3.5, y + 0.5)
        on_metal2(c, ly, name, 2, y + 0.25)


def many(c, ly):
    # a cell placed 51 times, one strap over all of their non-pin stripes: above the landing check's 50
    cell = ly.create_cell("manyc")
    box(cell, ly, M2, 0, 0, 1, 1)
    box(cell, ly, M2_PIN, 0, 0, 1, 1)
    label(cell, ly, M2_TEXT, "P", 0.5, 0.5)
    box(cell, ly, M2, 2, 0, 3, 3)
    for k in range(51):
        c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(4 * k, 0))))
    box(c, ly, M2, 0, 2, 204, 2.5)
    label(c, ly, M2_TEXT, "S", 0.25, 2.25)


def pinless_inside(c, ly):
    # a via that misses its Metal2 over a pinless cell inside a macro that has pins: the macro's inside is not the
    # parent's, so the pinless cell is not named
    fill = ly.create_cell("fillp")
    box(fill, ly, M2, 0, 0, 2, 2)
    mac = ly.create_cell("macp")
    box(mac, ly, M2, 8, 0, 10, 10)
    box(mac, ly, M2_PIN, 8, 0, 10, 10)
    label(mac, ly, M2_TEXT, "VDD", 9, 5)
    mac.insert(pya.DCellInstArray(fill.cell_index(), pya.DTrans()))
    c.insert(pya.DCellInstArray(mac.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    c.insert(pya.DCellInstArray(fill.cell_index(), pya.DTrans(pya.DVector(60, 0))))  # so fillp is a known black box
    box(c, ly, M1, 0, 0, 22, 0.5)
    via(c, ly, 21, 0.25)
    label(c, ly, M1_TEXT, "A", 0.25, 0.25)


def landing(c, ly):
    # the parent's Metal2 strap lands on a black box's Metal2 stripe that is no pin shape and touches none of its
    # pins: the black box drops the stripe, and the report counts the overlap
    cell = ly.create_cell("bbl")
    box(cell, ly, M2, 0, 6, 2, 10)
    box(cell, ly, M2_PIN, 0, 6, 2, 10)
    label(cell, ly, M2_TEXT, "VDD", 1, 8)
    box(cell, ly, M2, 8, 0, 10, 10)
    c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 4, 29, 5)
    label(c, ly, M2_TEXT, "A", 0.25, 4.5)


def landing_pin(c, ly):
    # a pin shape covers only part of its stripe and the parent strap overlaps both: the connection holds
    cell = ly.create_cell("bbp")
    box(cell, ly, M2, 0, 0, 2, 10)
    box(cell, ly, M2_PIN, 0, 0, 2, 5)
    label(cell, ly, M2_TEXT, "VDD", 1, 2.5)
    c.insert(pya.DCellInstArray(cell.cell_index(), pya.DTrans(pya.DVector(20, 0))))
    box(c, ly, M2, 0, 4, 21, 7)
    label(c, ly, M2_TEXT, "A", 0.25, 5.5)


def abutting(c, ly):
    # two abutting leaf black boxes share a Metal1 rail: the pin of one grows over its rail, which overlaps the
    # other's rail outside that one's pins, and the parent draws nothing there, so no connection is lost
    a = ly.create_cell("abta")
    box(a, ly, M1, 0, 0, 2, 0.3)
    box(a, ly, M1_PIN, 0.5, 0, 1, 0.3)
    label(a, ly, M1_TEXT, "VSS", 0.75, 0.15)
    b = ly.create_cell("abtb")
    box(b, ly, M1, -0.1, 0, 2, 0.3)
    box(b, ly, M2, 1, 1, 1.5, 1.5)
    box(b, ly, M2_PIN, 1, 1, 1.5, 1.5)
    label(b, ly, M2_TEXT, "Y", 1.25, 1.25)
    c.insert(pya.DCellInstArray(a.cell_index(), pya.DTrans()))
    c.insert(pya.DCellInstArray(b.cell_index(), pya.DTrans(pya.DVector(2, 0))))


def sky_mcon(c, ly):
    # sky130A: li1 and met1 lines that overlap in a 0.3 um square with one mcon, no room for a second (0.53 um)
    box(c, ly, (67, 20), 0, 0, 10, 0.3)
    box(c, ly, (68, 20), 9.7, 0, 10, 10)
    via(c, ly, 9.85, 0.15, layer=(67, 44), size=0.17)
    label(c, ly, (67, 5), "A", 0.15, 0.15)
    label(c, ly, (68, 5), "A", 9.85, 9.85)


def sky_label_pin(c, ly):
    # sky130A: a black box whose supply ring is met4 under a label, without a pin shape (as the sky130 SRAM), joined to
    # a labelled met5 strap by one via4 without room for a second (2.4 um needed)
    bb = ly.create_cell("sklbb")
    box(bb, ly, (71, 20), 0, 0, 1.2, 10)
    label(bb, ly, (71, 5), "vccd1", 0.6, 5)
    c.insert(pya.DCellInstArray(bb.cell_index(), pya.DTrans(pya.DVector(10, 0))))
    box(c, ly, (72, 20), 0, 8.4, 11.2, 10)
    via(c, ly, 10.6, 9.2, layer=(71, 44), size=0.8)
    label(c, ly, (72, 5), "vccd1", 0.8, 9.2)


def gf_label_pin(c, ly):
    # gf180mcuD: a black box whose pin is Metal1 under a label, without a pin shape (as in gf180mcu's standard
    # cells), joined to a labelled Metal2 line by one Via1 without room for a second (0.78 um)
    bb = ly.create_cell("gflbb")
    box(bb, ly, (34, 0), 0, 0, 0.4, 3)
    label(bb, ly, (34, 10), "A", 0.2, 1.5)
    c.insert(pya.DCellInstArray(bb.cell_index(), pya.DTrans(pya.DVector(10, 0))))
    box(c, ly, (36, 0), 0, 2.6, 10.4, 3)
    via(c, ly, 10.2, 2.8, layer=(35, 0), size=0.26)
    label(c, ly, (36, 10), "A", 0.2, 2.8)


CASES = [  # name, builder, opening cuts, with room, dangling cuts, extra arguments
    ("single_no_room", single_no_room, 1, 0, 0, []),
    ("single_room", single_room, 1, 1, 0, []),
    ("double_cut", double_cut, 0, 0, 0, []),
    ("stub", stub, 0, 0, 0, []),
    ("loop", loop, 0, 0, 0, []),
    ("contacts", contacts, 1, 0, 0, []),
    ("dangling", dangling, 0, 0, 1, []),
    ("black_box", black_box, 0, 0, 0, ["-b", "bb"]),
    ("pinless", pinless, 0, 0, 1, ["-b", "nopins"]),
    ("ring", ring, 0, 0, 1, ["-b", "sealr"]),
    ("grown", grown, 1, 0, 0, ["-b", "bbg"]),
    ("landing", landing, 0, 0, 0, ["-b", "bbl"]),
    ("landing_pin", landing_pin, 0, 0, 0, ["-b", "bbp"]),
    ("grown_merged", grown_merged, 1, 0, 0, ["-b", "bbm"]),
    ("macro_landing", macro_landing, 0, 0, 0, ["-b", "macl"]),
    ("many", many, 0, 0, 0, ["-b", "manyc"]),
    ("pinless_inside", pinless_inside, 0, 0, 1, ["-b", "macp", "-b", "fillp"]),
    ("abutting", abutting, 0, 0, 0, ["-b", "abta", "-b", "abtb"]),
    ("cmomi", mom(39), 2, 0, 0, []),
    ("cmomf", mom(40), 2, 0, 0, []),
    ("cmomi_no_pins", mom(39, pins=False), 2, 0, 0, []),
    ("cmomi_cmos5l", mom(39), 2, 0, 0, ["-t", "ihp-sg13cmos5l"]),
    ("cmomf_cmos5l", mom(40), 2, 0, 0, ["-t", "ihp-sg13cmos5l"]),
    ("resistor", resistor, 2, 0, 0, []),
    ("resistor_cmos5l", resistor, 2, 0, 0, ["-t", "ihp-sg13cmos5l"]),
    ("bipolar", bipolar, 2, 0, 0, []),
    ("sky_mcon", sky_mcon, 1, 0, 0, ["-t", "sky130A"]),
    ("gf_label_pin", gf_label_pin, 1, 0, 0, ["-t", "gf180mcuD", "-b", "gflbb"]),
    ("sky_label_pin", sky_label_pin, 1, 0, 0, ["-t", "sky130A", "-b", "sklbb"]),
]

def run(args):
    proc = subprocess.run(["sak-via-redundancy.py", *args], capture_output=True, text=True, check=False)
    return proc.returncode, proc.stdout, proc.stderr


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    errors = 0
    for name, build, opening, room, dangle, extra in CASES:
        path = case(out, name, build)
        pdk = [] if "-t" in extra else ["-t", "ihp-sg13g2"]
        code, stdout, stderr = run(["--json", *pdk, "-w", out, *extra, path])
        try:
            body = json.loads(stdout)
            got = (body["opening_cuts"], body["with_room"], sum(body["dangling_cuts"].values()))
        except (ValueError, KeyError):
            print(f"[ERROR] case {name}: exit {code}, no result: {stderr.strip()}")
            errors += 1
            continue
        if code != 0 or got != (opening, room, dangle):
            print(f"[ERROR] case {name}: exit {code}, got {got}, want {(opening, room, dangle)}")
            errors += 1
        elif not os.path.isfile(os.path.join(out, f"{name}_via_redundancy.lyrdb")):
            print(f"[ERROR] case {name}: no marker database")
            errors += 1
        elif name == "pinless" and body.get("dangling_on_pinless_black_boxes") != {"nopins": 1}:
            print(f"[ERROR] case pinless: {body.get('dangling_on_pinless_black_boxes')}, want the cell nopins once")
            errors += 1
        elif name == "ring" and body.get("dangling_on_pinless_black_boxes"):
            print(f"[ERROR] case ring: {body.get('dangling_on_pinless_black_boxes')}, want none")
            errors += 1
        elif name == "landing" and body.get("parent_on_black_box_metal") != {"bbl": 1}:
            print(f"[ERROR] case landing: {body.get('parent_on_black_box_metal')}, want the cell bbl once")
            errors += 1
        elif name == "landing" and body.get("parent_on_black_box_metal_at") != [
                {"cell": "bbl", "layer": "Metal2", "x_um": 28.5, "y_um": 4.5}]:
            print(f"[ERROR] case landing: {body.get('parent_on_black_box_metal_at')}, want bbl at (28.5, 4.5)")
            errors += 1
        elif name == "macro_landing" and body.get("parent_on_black_box_metal") != {"macl": 1}:
            print(f"[ERROR] case macro_landing: {body.get('parent_on_black_box_metal')}, want the cell macl once")
            errors += 1
        elif name == "pinless_inside" and body.get("dangling_on_pinless_black_boxes"):
            print(f"[ERROR] case pinless_inside: {body.get('dangling_on_pinless_black_boxes')}, want none")
            errors += 1
        elif name not in ("landing", "macro_landing") and body.get("parent_on_black_box_metal"):
            print(f"[ERROR] case {name}: parent metal on black boxes {body.get('parent_on_black_box_metal')}")
            errors += 1
    # the report file and the markers keep 5000 cuts, the ones with room first: 5002 lines with one Via1 each
    # (no room), then 3 with room
    def many_cuts(c, ly):
        for k in range(5005):
            y = k * 1.0
            wide = k >= 5002
            box(c, ly, M1, 0, y, 4, y + 0.5)
            box(c, ly, M2, 3.0 if wide else 3.5, y, 4, y + 5 if k % 2 else y + 0.5)
            via(c, ly, 3.5 if wide else 3.75, y + 0.25)
            label(c, ly, M1_TEXT, f"N{k}", 0.25, y + 0.25)
            box(c, ly, M2, 3.0 if wide else 3.5, y, 8, y + 0.5)
            label(c, ly, M2_TEXT, f"N{k}", 7.75, y + 0.25)
    path = case(out, "many_cuts", many_cuts)
    code, stdout, _e = run(["--json", "-t", "ihp-sg13g2", "-w", out, path])
    body = json.loads(stdout) if stdout else {}
    with open(os.path.join(out, "many_cuts_via_redundancy.rpt"), encoding="utf-8") as fh:
        text = fh.read()
    listed = [ln for ln in text.splitlines() if ln.startswith("  Via1 at")]
    if body.get("opening_cuts") != 5005 or "Cuts (5000 of 5005, the ones with room first):" not in text \
            or len(listed) != 5000 or not all("room for a second cut" in ln for ln in listed[:3]):
        print(f"[ERROR] many_cuts: {body.get('opening_cuts')} cuts, {len(listed)} listed, first {listed[:1]}")
        errors += 1
    # --strict fails on a cut with room, and only then
    code, _o, _e = run(["--strict", "-t", "ihp-sg13g2", "-w", out, os.path.join(out, "single_room.gds")])
    if code != 1:
        print(f"[ERROR] --strict on single_room: exit {code}, want 1")
        errors += 1
    code, _o, _e = run(["--strict", "-t", "ihp-sg13g2", "-w", out, os.path.join(out, "single_no_room.gds")])
    if code != 0:
        print(f"[ERROR] --strict on single_no_room: exit {code}, want 0")
        errors += 1
    # -n keeps only the nets with a matching label
    code, stdout, _e = run(["--json", "-n", "nomatch", "-t", "ihp-sg13g2", "-w", out,
                            os.path.join(out, "single_room.gds")])
    body = json.loads(stdout) if stdout else {}
    if code != 0 or body.get("nets_checked") != 0 or body.get("opening_cuts") != 0:
        print(f"[ERROR] -n nomatch: exit {code}, {body.get('nets_checked')} nets, {body.get('opening_cuts')} cuts")
        errors += 1
    # a PDK without a metal stack is a usage error
    code, _o, _e = run(["-t", "asap7", "-w", out, os.path.join(out, "loop.gds")])
    if code != 3:
        print(f"[ERROR] PDK without a metal stack: exit {code}, want 3")
        errors += 1
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
