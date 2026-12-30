# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""A failing and a passing structure for the rules of nangate45.drc.

    drc_rules.py write <out.gds> <cases.txt>
    drc_rules.py check <report.lyrdb> <cases.txt>

The failing structure misses the rule by one grid step (5 nm) where possible.
"""

import sys

import klayout.db as db
import klayout.rdb as rdb

LAYERS = dict(active=1, pwell=2, nwell=3, nplus=4, pplus=5, vtg=6, vth=7, thkox=8, poly=9, cont=10)
LAYERS.update({f"m{n}": 9 + 2 * n for n in range(1, 11)})
LAYERS.update({f"v{n}": 10 + 2 * n for n in range(1, 10)})
PITCH, COLUMNS = 60, 16
D = 0.005

# Every case is (rule, failing shapes, passing shapes), a shape is (layer, x1, y1, x2, y2).
CASES = []


def case(rule, bad, good):
    CASES.append((rule, bad, good))


def pair(layer, width, space, height=1.0):
    return [(layer, 0, 0, width, height), (layer, width + space, 0, 2 * width + space, height)]


def cut(x, y, layer="cont", size=0.065):
    return (layer, x, y, x + size, y + size)


NWELL = ("nwell", -2, -2, 4, 4)


def wells_and_devices():
    case("WELL.1", [("nwell", 0, 0, 1, 1), ("pwell", 0.9, 0, 2, 1)], [("nwell", 0, 0, 1, 1), ("pwell", 1, 0, 2, 1)])
    for well in ("nwell", "pwell"):
        case("WELL.3", pair(well, 0.5, 0.13), pair(well, 0.5, 0.135))
        case("WELL.4", [(well, 0, 0, 0.195, 1)], [(well, 0, 0, 0.2, 1)])
    case("VT.1", [("vth", 0, 0, 1, 1)], [("vth", 0, 0, 1, 1), ("nwell", 0, 0, 1, 1)])

    def fet(space, left, right=0.1):
        """Two gates of 50 nm on active that extends by left and right."""
        x2 = left + 0.05 + space
        return [NWELL, ("pplus", -1, -1, 2, 2), ("active", 0, 0, x2 + 0.05 + right, 0.3),
                ("poly", left, -0.1, left + 0.05, 0.4), ("poly", x2, -0.1, x2 + 0.05, 0.4)]

    case("POLY.1", [("poly", 0, 0, 0.045, 1)], [("poly", 0, 0, 0.05, 1)])
    case("POLY.2", fet(0.135, 0.1), fet(0.14, 0.1))
    for left in (0.065, 0.005, 0):
        case("POLY.4", fet(0.2, left), fet(0.2, 0.07))
    active = [NWELL, ("active", 0, 0, 0.3, 0.3)]
    gate = [("poly", 0.1, -0.1, 0.15, 0.5), ("poly", 0.1, 0.4, 0.5, 0.5)]
    case("POLY.5", active + gate + [("poly", 0.345, 0, 0.5, 0.5)], active + gate + [("poly", 0.35, 0, 0.5, 0.5)])
    case("POLY.5", active + [("poly", 0.3, 0, 0.5, 0.3)], active + [("poly", 0.35, 0, 0.5, 0.3)])
    case("POLY.6", pair("poly", 0.1, 0.07), pair("poly", 0.1, 0.075))
    case("POLY.7", active + [("poly", 0.33, 0, 0.5, 0.3)], active + [("poly", 0.335, 0, 0.5, 0.3)])

    case("ACTIVE.1", [NWELL, ("active", 0, 0, 0.085, 1)], [NWELL, ("active", 0, 0, 0.09, 1)])
    case("ACTIVE.2", [NWELL] + pair("active", 0.2, 0.075), [NWELL] + pair("active", 0.2, 0.08))
    case("ACTIVE.3", [("nwell", 0, 0, 1, 1), ("active", 0.05, 0.2, 0.5, 0.5)],
         [("nwell", 0, 0, 1, 1), ("active", 0.055, 0.2, 0.5, 0.5)])
    case("ACTIVE.4", [("active", 0, 0, 0.5, 0.5)], [NWELL, ("active", 0, 0, 0.5, 0.5)])

    channel = [NWELL, ("active", 0, 0, 0.4, 0.3), ("poly", 0.175, -0.1, 0.225, 0.4)]
    case("IMPLANT.1", channel + [("pplus", 0.29, -0.1, 0.8, 0.4)], channel + [("pplus", 0.295, -0.1, 0.8, 0.4)])
    # The channel starts in one implant and is too close to the next one
    partly = channel + [("pplus", -0.2, -0.1, 0.18, 0.4)]
    case("IMPLANT.1", partly + [("pplus", 0.29, -0.1, 0.8, 0.4)], partly + [("pplus", 0.295, -0.1, 0.8, 0.4)])
    contact = [NWELL, ("active", 0, 0, 0.4, 0.4), ("m1", 0, 0, 0.4, 0.4), cut(0.1, 0.1)]
    case("IMPLANT.2", contact + [("pplus", 0.185, -0.1, 0.8, 0.6)], contact + [("pplus", 0.19, -0.1, 0.8, 0.6)])
    for implant in ("nplus", "pplus"):
        case("IMPLANT.3", [(implant, 0, 0, 0.04, 1)], [(implant, 0, 0, 0.045, 1)])
        case("IMPLANT.4", pair(implant, 0.2, 0.04), pair(implant, 0.2, 0.045))
    case("IMPLANT.5", [("nplus", 0, 0, 1, 1), ("pplus", 0.9, 0, 2, 1)], [("nplus", 0, 0, 1, 1), ("pplus", 1, 0, 2, 1)])


def contacts():
    active = [NWELL, ("active", 0, 0, 1, 1), ("m1", 0, 0, 1, 1)]
    case("CONTACT.1", active + [("cont", 0.2, 0.2, 0.27, 0.265)], active + [cut(0.2, 0.2)])
    case("CONTACT.1", active + [("cont", 0.2, 0.2, 0.26, 0.265)], active + [cut(0.2, 0.2)])
    case("CONTACT.2", active + [cut(0.2, 0.2), cut(0.335, 0.2)], active + [cut(0.2, 0.2), cut(0.34, 0.2)])
    case("CONTACT.3", [("m1", 0, 0, 1, 1), cut(0.2, 0.2)], active + [cut(0.2, 0.2)])
    case("CONTACT.4", active + [cut(0.0025, 0.2)], active + [cut(0.005, 0.2), ("m1", -0.1, 0, 1, 1)])
    poly = [("poly", 0, 0, 1, 1), ("m1", -0.1, -0.1, 1.1, 1.1)]
    case("CONTACT.5", poly + [cut(0.0025, 0.2)], poly + [cut(0.005, 0.2)])
    case("CONTACT.6", active + [cut(0.2, 0.2), ("poly", 0.2975, -0.1, 0.35, 1.1)],
         active + [cut(0.2, 0.2), ("poly", 0.3, -0.1, 0.35, 1.1)])


VIAS = {1: (0.065, 0.075), 2: (0.07, 0.085), 3: (0.07, 0.085), 4: (0.14, 0.16), 5: (0.14, 0.16), 6: (0.14, 0.16),
        7: (0.4, 0.44), 8: (0.4, 0.44), 9: (0.8, 0.88)}
# rule: (wider than, longer than, spacing)
WIDE = {5: (0.09, 0.9, 0.09), 6: (0.27, 0.3, 0.27), 7: (0.5, 1.8, 0.5), 8: (0.9, 2.7, 0.9), 9: (1.5, 4, 1.5)}
METALS = {1: (0.065, range(5, 10)), 2: (0.07, range(5, 10)), 3: (0.07, range(5, 10)), 4: (0.14, range(6, 9)),
          5: (0.14, range(6, 9)), 6: (0.14, range(6, 9)), 7: (0.4, range(7, 10)), 8: (0.4, range(7, 10)),
          9: (0.8, range(8, 10)), 10: (0.8, range(8, 10))}


def metals():
    def around(lower, size, enclosure, metal, other):
        return [(other, -1, -1, 1 + size, 1 + size), (lower, 0, 0, size, size), (metal, -enclosure, 0, size + enclosure, size)]

    active = [NWELL, ("active", -0.5, -0.5, 0.5, 0.5), cut(0, 0)]
    case("METAL1.3", active + [("m1", -0.03, 0, 0.095, 0.065)], active + [("m1", -0.035, 0, 0.1, 0.065)])
    # Enclosed on two sides that are not opposite
    case("METAL1.3", active + [("m1", 0, 0, 0.2, 0.2)], active + [("m1", 0, -0.035, 0.2, 0.1)])
    for n in range(1, 4):
        size = VIAS[n][0]
        case(f"METAL{n}.4", around(f"v{n}", size, 0.03, f"m{n}", f"m{n + 1}"), around(f"v{n}", size, 0.035, f"m{n}", f"m{n + 1}"))
        if n < 3:
            case(f"METAL{n + 1}.3", around(f"v{n}", size, 0.03, f"m{n + 1}", f"m{n}"),
                 around(f"v{n}", size, 0.035, f"m{n + 1}", f"m{n}"))
    for n, (size, space) in VIAS.items():
        lower, upper, via = (f"m{n}", -1, -1, 6, 6), (f"m{n + 1}", -1, -1, 6, 6), f"v{n}"
        good = [lower, upper, cut(0, 0, via, size)]
        for width in (size + D, size - D):
            case(f"VIA{n}.1", [lower, upper, (via, 0, 0, width, size)], good)
        case(f"VIA{n}.2", good + [cut(size + space - D, 0, via, size)], good + [cut(size + space, 0, via, size)])
        case(f"VIA{n}.3", good[1:], good)
        case(f"VIA{n}.4", [good[0], good[2]], good)
    # The tech LEF has 70 nm for via1
    plates = [("m1", -1, -1, 6, 6), ("m2", -1, -1, 6, 6)]
    case("VIA1.1", plates + [cut(0, 0, "v1", 0.075)], plates + [cut(0, 0, "v1", 0.07)])

    for n, (least, rules) in METALS.items():
        metal = f"m{n}"
        case(f"METAL{n}.1", [(metal, 0, 0, least - D, 3)], [(metal, 0, 0, least, 3)])
        case(f"METAL{n}.2", pair(metal, least, least - D, 0.29), pair(metal, least, least, 0.29))
        for r in rules:
            width, length, space = WIDE[r]

            def lines(w, h, s):
                return pair(metal, w, s, h)

            bad = lines(width + D, length + D, space - D)
            case(f"METAL{n}.{r}", bad, lines(width + D, length + D, space))
            if space - D >= least:
                case(f"METAL{n}.{r}", bad, lines(max(width, least), length + D, space - D))
                case(f"METAL{n}.{r}", bad, lines(width + D, length, space - D))


def grid():
    for layer in LAYERS:
        if layer != "cont" and not layer.startswith("v") or layer in ("vtg", "vth"):
            case("GRID", [(layer, 0, 0, 1.001, 1)], [(layer, 0, 0, 1.0025, 1)])
    case("GRID", [("m1", 0.006, 0, 0.306, 0.3)], [("m1", 0.005, 0, 0.305, 0.3)])


def antennas():
    def net(n, ratio, diode=False):
        """A gate of 0.005 um2 with this ratio of metal n on top of a via stack."""
        out = [("pwell", -9, -9, 50, 9), ("nplus", -0.5, -0.5, 0.6, 0.6), ("active", 0, 0, 0.25, 0.1),
               ("poly", 0.1, -0.4, 0.15, 0.2), ("poly", 0.05, -0.55, 0.2, -0.4), ("cont", 0.0925, -0.5075, 0.1575, -0.4425)]
        if diode:
            out += [("active", 3, -0.6, 3.3, -0.3), ("nplus", 2.9, -0.7, 3.4, -0.2), cut(3.1, -0.5)]
        for i in range(1, n + 1):
            if i == n:
                y, height = (-0.8, 0.5) if i < 7 else (-1.2, 1.6)
                out.append((f"m{i}", -0.02, y, -0.02 + 0.005 * ratio / height, y + height))
            elif i < 7:
                out.append((f"m{i}", -0.5 if i > 5 else -0.02, -0.8, 0.5, -0.3))
            else:
                out.append((f"m{i}", -0.5, -0.8, 1, 0.2))
            if i < n:
                out.append(cut(0.1, -0.6, f"v{i}", VIAS[i][0]))
        return out

    gate = [("pwell", -9, -9, 50, 9), ("active", 0, 0, 0.25, 0.1), ("poly", 0.1, -0.4, 0.15, 0.2)]
    case("POLY_ANTENNA", gate + [("poly", 0, -1.4, 1.51, -0.4)], gate + [("poly", 0, -1.4, 1.45, -0.4)])
    for n in range(1, 11):
        case(f"METAL{n}_ANTENNA", net(n, 610), net(n, 290))
    # A diffusion on the net protects the gate
    case("METAL1_ANTENNA", net(1, 1400), net(1, 1400, True))
    # but not on metal2 when it is connected with metal3 only
    diode = [("active", 20, -0.6, 20.3, -0.3), ("nplus", 19.9, -0.7, 20.4, -0.2), cut(20.1, -0.5),
             ("m1", 20, -0.6, 20.3, -0.3), cut(20.1, -0.5, "v1")]
    late = [("m2", 20, -0.6, 20.3, -0.3), cut(20.2, -0.5, "v2", 0.07), cut(2, -0.5, "v2", 0.07), ("m3", 1.9, -0.6, 20.35, -0.3)]
    case("METAL2_ANTENNA", net(2, 1400) + diode + late, net(2, 1400) + diode + [("m2", 13, -0.6, 20.3, -0.3)])


def write(gds, listing, layers=LAYERS, datatype=0, sections=(wells_and_devices, contacts, metals, grid, antennas)):
    for add in sections:
        add()
    layout = db.Layout()
    layout.dbu = 0.0005
    top = layout.create_cell("TOP")
    names = []
    for rule, bad, good in CASES:
        for kind, shapes in (("bad", bad), ("good", good)):
            n = len(names)
            cell = layout.create_cell(f"case__{n}")
            for layer, *box in shapes:
                cell.shapes(layout.layer(layers[layer], datatype)).insert(db.DBox(*box))
            top.insert(db.DCellInstArray(cell.cell_index(), db.DTrans(db.DVector(n % COLUMNS * PITCH, n // COLUMNS * PITCH))))
            names.append(f"{rule} {kind}\n")
    layout.write(gds)
    open(listing, "w").writelines(names)


def check(report, listing, all_rules=True):
    cases = [line.split() for line in open(listing)]
    database = rdb.ReportDatabase("")
    database.load(report)
    found = [set() for _ in cases]
    for item in database.each_item():
        cell = database.cell_by_id(item.cell_id()).name()
        category = database.category_by_id(item.category_id()).name()
        if cell != "TOP":
            found[int(cell.split("__")[1])].add(category)
            continue
        for value in item.each_value():
            shape = (value.polygon() if value.is_polygon() else value.edge_pair() if value.is_edge_pair()
                     else value.edge() if value.is_edge() else None)
            if shape is not None:
                center = shape.bbox().center()
                found[int((center.x + 9) // PITCH) + COLUMNS * int((center.y + 9) // PITCH)].add(category)
                break
    wrong = 0
    for n, (rule, kind) in enumerate(cases):
        if (rule in found[n]) != (kind == "bad"):
            print(f"[ERROR] Structure {n}, {kind} for {rule}: found {sorted(found[n])}")
            wrong += 1
    rules = {c.name() for c in database.each_category()}
    tested = {rule for rule, _ in cases}
    untested = sorted(rules ^ tested if all_rules else tested - rules)
    if untested:
        print(f"[ERROR] Rules without a structure or not in the deck: {untested}")
    print(f"{len(cases)} structures, {len(rules)} rules, {wrong} wrong")
    sys.exit(1 if wrong or untested or not cases else 0)


if __name__ == "__main__":
    {"write": write, "check": check}[sys.argv[1]](*sys.argv[2:])
