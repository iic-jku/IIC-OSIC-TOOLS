# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""A failing and a passing structure for the main rules of ics55.drc.

    drc_rules_ics55.py write <out.gds> <cases.txt>
    drc_rules_ics55.py check <report.lyrdb> <cases.txt>

The values are the ones of the rule texts in the deck. The failing structure
misses the rule by 5 nm where possible.
"""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "107"))
from drc_rules import D, case, check, pair, write  # noqa: E402

LAYERS = dict(active=2, nwell=9, poly=41, nplus=52, pplus=53, cont=72, t4m2=103, t4v2=113)
LAYERS.update({f"m{n}": 80 + n for n in range(1, 6)})
LAYERS.update({f"v{n}": 90 + n for n in range(1, 5)})


def ring(layer, side, width=0.5):
    """A frame around a square hole."""
    a, b = -width, side + width
    return [(layer, a, a, b, 0), (layer, a, side, b, b), (layer, a, 0, 0, side), (layer, side, 0, b, side)]


def cut(x, y, layer="cont", size=0.09):
    return (layer, x, y, x + size, y + size)


def grow(layer, dx, dy, size=0.09):
    """A shape around the cut at the origin with these enclosures."""
    return (layer, -dx, -dy, size + dx, size + dy)


def array(layer, size, space, count=3):
    step = size + space
    return [cut(x * step, y * step, layer, size) for x in range(count) for y in range(count)]


def wells():
    case("NW1_W_1", [("nwell", 0, 0, 0.465, 1)], [("nwell", 0, 0, 0.47, 1)])
    case("NW1_S_1", pair("nwell", 0.5, 0.465), pair("nwell", 0.5, 0.47))
    case("NW1_S_2", pair("nwell", 0.5, 0.995), pair("nwell", 0.5, 1.0))
    case("NW1_A_1", [("nwell", 0, 0, 0.47, 0.635)], [("nwell", 0, 0, 0.47, 0.64)])
    case("NW1_A_2", ring("nwell", 0.545), ring("nwell", 0.55))
    tap = [("nwell", 0, 0, 1, 1), ("active", 0.3, 0.3, 0.7, 0.7), ("nplus", 0.2, 0.2, 0.8, 0.8)]
    case("NW1_R_1", tap, tap + [cut(0.45, 0.45)])
    for implant, other, name in (("nplus", "pplus", "NP"), ("pplus", "nplus", "PP")):
        case(f"{name}_W_1", [(implant, 0, 0, 0.175, 1)], [(implant, 0, 0, 0.18, 1)])
        case(f"{name}_S_1", pair(implant, 0.5, 0.175), pair(implant, 0.5, 0.18))
        case(f"{name}_A_1", [(implant, 0, 0, 0.34, 0.35)], [(implant, 0, 0, 0.345, 0.35)])
        case(f"{name}_A_2", ring(implant, 0.345), ring(implant, 0.35))
        # The source and drain active of a transistor in the other implant
        well = [("nwell", -2, -2, 0.7, 2)] if implant == "nplus" else []
        device = well + [("active", 0, 0, 0.4, 0.4), (other, -0.12, -0.12, 0.45, 0.52)]
        case(f"{name}_S_2", device + [(implant, 0.515, -0.2, 1, 0.6)], device + [(implant, 0.52, -0.2, 1, 0.6)])
        well = [] if implant == "nplus" else [("nwell", -2, -2, 2, 2)]
        active = well + [("active", 0, 0, 0.4, 0.4)]
        case(f"{name}_EN_2", active + [(implant, -0.115, -0.2, 0.6, 0.6)], active + [(implant, -0.12, -0.2, 0.6, 0.6)])
        # The tap in the well of its own type needs less
        well = [("nwell", -2, -2, 2, 2)] if implant == "nplus" else []
        active = well + [("active", 0, 0, 0.4, 0.4)]
        case(f"{name}_EN_1", active + [(implant, -0.015, -0.2, 0.6, 0.6)], active + [(implant, -0.02, -0.2, 0.6, 0.6)])
    case("PP_R_1", [("nplus", 0, 0, 1, 1), ("pplus", 0.9, 0, 2, 1)], [("nplus", 0, 0, 1, 1), ("pplus", 1, 0, 2, 1)])


def devices():
    def active(width, height, implant="nplus"):
        return [("active", 0, 0, width, height), (implant, -0.2, -0.2, width + 0.2, height + 0.2)]

    case("ACT_W_1", active(0.075, 1), active(0.08, 1))
    case("ACT_S_1", pair("active", 0.1, 0.105), pair("active", 0.1, 0.11))
    case("ACT_S_2", pair("active", 0.3, 0.12), pair("active", 0.3, 0.125))
    # Narrow active and a short parallel run are exempt
    case("ACT_S_2", pair("active", 0.205, 0.12, 0.3), pair("active", 0.2, 0.12))
    case("ACT_S_2", pair("active", 0.3, 0.12, 0.3), pair("active", 0.3, 0.12, 0.295))
    case("ACT_A_1", active(0.19, 0.2), active(0.195, 0.2))
    case("ACT_A_2", ring("active", 0.28), ring("active", 0.285))
    case("ACT_R_1", [("active", 0, 0, 0.5, 0.5)], active(0.5, 0.5))
    for rule, implant in (("ACT_S_5", "nplus"), ("ACT_S_8", "pplus")):
        case(rule, active(0.4, 0.4, implant) + [("nwell", 0.545, -1, 2, 1)], active(0.4, 0.4, implant) + [("nwell", 0.55, -1, 2, 1)])
    for rule, implant in (("ACT_EN_1", "nplus"), ("ACT_EN_2", "pplus")):
        case(rule, active(0.4, 0.4, implant) + [("nwell", -0.145, -1, 2, 1)], active(0.4, 0.4, implant) + [("nwell", -0.15, -1, 2, 1)])

    def fet(length=0.06, width=0.3, drain=0.2, cap=0.2):
        """An NMOS, the drain and the lower end cap have these extensions.

        The deck takes poly over active as a gate when source and drain have a contact.
        """
        return [("active", 0, 0, 0.2 + length + drain, width), ("nplus", -0.5, -0.5, 1, width + 0.5),
                ("poly", 0.2, -cap, 0.2 + length, width + 0.2), cut(0.04, 0.015), cut(0.27 + length, 0.015)]

    case("ACT_W_3a", fet(width=0.115), fet(width=0.12))
    case("PO_W_1", [("poly", 0, 0, 0.055, 1)], [("poly", 0, 0, 0.06, 1)])
    case("PO_W_2a", fet(0.055), fet(0.06))
    case("PO_S_1", pair("poly", 0.1, 0.115), pair("poly", 0.1, 0.12))
    case("PO_S_2", pair("poly", 0.135, 0.175), pair("poly", 0.135, 0.18))
    case("PO_S_2", pair("poly", 0.135, 0.175, 0.185), pair("poly", 0.135, 0.175, 0.18))
    case("PO_S_2", pair("poly", 0.135, 0.175), pair("poly", 0.13, 0.175))
    base = [("active", 0, 0, 0.8, 0.3), ("nplus", -0.5, -0.5, 1.5, 0.8), ("poly", 0.2, -0.2, 0.26, 0.5)]
    case("PO_S_3", base + [("poly", 0.385, -0.2, 0.445, 0.5)], base + [("poly", 0.39, -0.2, 0.45, 0.5)])
    case("PO_S_11", active(0.4, 0.4) + [("poly", 0.445, 0, 0.6, 0.5)], active(0.4, 0.4) + [("poly", 0.45, 0, 0.6, 0.5)])
    case("PO_EX_1", fet(drain=0.105), fet(drain=0.11))
    case("PO_EX_2", fet(cap=0.135), fet(cap=0.14))
    case("PO_A_1", [("poly", 0, 0, 0.1, 0.395)], [("poly", 0, 0, 0.1, 0.4)])
    case("PO_A_2", ring("poly", 0.295), ring("poly", 0.3))
    case("PO_R_1", fet() + [("poly", 0.2, 0.1, 0.35, 0.2)], fet())
    line = [("poly", 0, 0, 0.3, 0.3), cut(0.1, 0.1), ("m1", 0, 0, 0.3, 0.3)]
    case("PO_R_2", line, line + [("nplus", -0.2, -0.2, 0.5, 0.5)])


def contacts():
    plate = [("active", -0.5, -0.5, 2, 2), ("nplus", -0.7, -0.7, 2.2, 2.2), ("m1", -0.5, -0.5, 2, 2)]
    for size in (0.085, 0.095):
        case("CT_W_1", plate + [("cont", 0, 0, size, 0.09)], plate + [cut(0, 0)])
    case("CT_S_1", plate + [cut(0, 0), cut(0.195, 0)], plate + [cut(0, 0), cut(0.2, 0)])
    case("CT_S_1a", plate + array("cont", 0.09, 0.135), plate + array("cont", 0.09, 0.14))
    nets = [cut(0, 0), grow("m1", 0, 0.04)]
    case("CT_S_2", nets + [cut(0.205, 0), ("m1", 0.205, -0.04, 0.295, 0.13)],
         nets + [cut(0.21, 0), ("m1", 0.21, -0.04, 0.3, 0.13)])
    case("CT_S_2", nets + [cut(0.205, 0), ("m1", 0.205, -0.04, 0.295, 0.13)], plate + [cut(0, 0), cut(0.205, 0)])
    gate = [("active", 0, 0, 0.5, 0.3), ("nplus", -0.5, -0.8, 1, 0.8), ("poly", 0.2, -0.6, 0.26, 0.5), cut(0.04, 0.1)]
    pad = gate + [("poly", 0.15, -0.5, 0.31, -0.05), ("m1", 0, -0.6, 0.5, 0)]
    case("CT_S_3", pad + [cut(0.185, -0.15)], pad + [cut(0.185, -0.155)])
    source = gate + [("m1", 0.26, 0, 0.6, 0.3)]
    case("CT_S_4", source + [cut(0.31, 0.1)], source + [cut(0.315, 0.1)])
    wide = [("active", 0, 0, 1, 0.5), ("poly", 0.3, -0.5, 0.6, 1), cut(0.1, 0.2), cut(0.8, 0.2)]
    case("CT_R_1", wide + [cut(0.4, 0.2)], wide + [cut(0.4, -0.3)])
    case("CT_EN_1", plate[:2] + [cut(0, 0)], plate + [cut(0, 0)])
    case("CT_EN_1", [plate[2], cut(0, 0)], plate + [cut(0, 0)])
    active = plate[1:] + [cut(0, 0)]
    case("CT_EN_2a", active + [grow("active", 0.04, 0.01)], active + [grow("active", 0.04, 0.015)])
    case("CT_EN_2b", active + [grow("active", 0.025, 0.025)], active + [grow("active", 0.03, 0.015)])
    poly = [("m1", -1, -1, 1, 1), cut(0, 0)]
    case("CT_EN_3a_3b_3c", poly + [grow("poly", 0.05, 0.005)], poly + [grow("poly", 0.04, 0.01)])
    case("CT_EN_3a_3b_3c", poly + [grow("poly", 0.035, 0.015)], poly + [grow("poly", 0.025, 0.025)])
    metal = plate[:2] + [cut(0, 0)]
    case("CT_EN_4a_4b_4c", metal + [grow("m1", 0.035, 0)], metal + [grow("m1", 0.04, 0)])
    case("CT_EN_4a_4b_4c", metal + [grow("m1", 0.02, 0.02)], metal + [grow("m1", 0.025, 0.025)])


def metals():
    def line_end(metal, width, side, end):
        """The end of a line with a neighbor at its side and one in front."""
        return [(metal, 0, 0, width, 1), (metal, width + side, 0, 2 * width + side, 2), (metal, -1, 1 + end, width, 1.5 + end)]

    # metal: (width and space, line end, area, name)
    for n in range(1, 6):
        metal, name = f"m{n}", "MET1" if n == 1 else f"M{n}"
        least, end = (0.09, 0.11) if n == 1 else (0.1, 0.12)
        case(f"{name}_W_1" + "a" * (n > 1), [(metal, 0, 0, least - D, 3)], [(metal, 0, 0, least, 3)])
        case(f"{name}_W_1" + "b" * (n > 1), [(metal, 0, 0, 12.005, 13)], [(metal, 0, 0, 12, 13)])
        case(f"{name}_S_1", pair(metal, least, least - D), pair(metal, least, least))
        for rule, width, space in (("S_2", 0.42, 0.15), ("S_3", 1.5, 0.5)):
            bad = pair(metal, width, space - D, width)
            case(f"{name}_{rule}", bad, pair(metal, width, space, width))
            case(f"{name}_{rule}", bad, pair(metal, width - D, space - D, 2))
            case(f"{name}_{rule}", bad, pair(metal, width, space - D, width - D))
        case(f"{name}_S_5", line_end(metal, 0.1, end - D, end - D), line_end(metal, 0.1, end - D, end))
        case(f"{name}_S_5", line_end(metal, 0.1, end - D, end - D), line_end(metal, 0.1, end, end - D))
        case(f"{name}_S_5", line_end(metal, 0.1, end - D, end - D), line_end(metal, end, end - D, end - D))
        case(f"{name}_A_1", [(metal, 0, 0, 0.2, 0.205 if n == 1 else 0.255)], [(metal, 0, 0, 0.2, 0.21 if n == 1 else 0.26)])
        case(f"{name}_A_2", ring(metal, 0.42), ring(metal, 0.425))
    case("T4M2_W_1", [("t4m2", 0, 0, 0.395, 3)], [("t4m2", 0, 0, 0.4, 3)])
    case("T4M2_W_1", [("t4m2", 0, 0, 20.005, 21)], [("t4m2", 0, 0, 20, 21)])
    case("T4M2_S_1", pair("t4m2", 0.5, 0.395), pair("t4m2", 0.5, 0.4))
    case("T4M2_S_2", pair("t4m2", 2, 0.495, 2), pair("t4m2", 2, 0.5, 2))
    case("T4M2_A_1", [("t4m2", 0, 0, 0.4, 0.995)], [("t4m2", 0, 0, 0.4, 1)])
    case("T4M2_A_2", ring("t4m2", 0.77), ring("t4m2", 0.775))


def vias():
    for n in range(1, 5):
        via, lower, upper = f"v{n}", f"m{n}", f"m{n + 1}"
        plate = [(lower, -0.5, -0.5, 2, 2), (upper, -0.5, -0.5, 2, 2)]
        for size in (0.085, 0.095):
            case(f"V{n}_W_1", plate + [(via, 0, 0, size, 0.09)], plate + [cut(0, 0, via)])
        case(f"V{n}_S_1", plate + [cut(0, 0, via), cut(0.195, 0, via)], plate + [cut(0, 0, via), cut(0.2, 0, via)])
        case(f"V{n}_S_2", plate + array(via, 0.09, 0.125), plate + array(via, 0.09, 0.13))

        def nets(space, metal):
            x = 0.09 + space
            return [cut(0, 0, via), cut(x, 0, via)] + [(m, a, -0.05, a + 0.09, 0.14) for m in metal for a in (0, x)]

        case(f"V{n}_S_3", nets(0.125, (lower, upper)), nets(0.13, (lower, upper)))
        # One net from the metal above
        case(f"V{n}_S_3", nets(0.125, (lower, upper)), nets(0.125, (lower,)) + [plate[1]])
        below, above = [plate[1], cut(0, 0, via)], [plate[0], cut(0, 0, via)]
        case(f"V{n}_EN_2a_2b_2c", below + [grow(lower, 0.035, 0)], below + [grow(lower, 0.04, 0)])
        case(f"V{n}_EN_2a_2b_2c", below + [grow(lower, 0.025, 0.025)], below + [grow(lower, 0.03, 0.03)])
        case(f"V{n}_EN_2a_2b_2c", below, below + [plate[0]])
        case(f"V{n}_EN_5a_5b", above + [grow(upper, 0.05, 0)], above + [grow(upper, 0.05, 0.005)])
        case(f"V{n}_EN_5a_5b", above + [grow(upper, 0.015, 0.015)], above + [grow(upper, 0.02, 0.005)])
        case(f"V{n}_EN_5a_5b", above, above + [plate[1]])
    plate = [("m5", -1, -1, 4, 4), ("t4m2", -1, -1, 4, 4)]
    for size in (0.355, 0.365):
        case("T4V2_W_1", plate + [("t4v2", 0, 0, size, 0.36)], plate + [cut(0, 0, "t4v2", 0.36)])
    case("T4V2_S_1", plate + array("t4v2", 0.36, 0.335, 2), plate + array("t4v2", 0.36, 0.34, 2))
    via = [cut(0, 0, "t4v2", 0.36)]
    case("T4V2_EN_5_EN_6", via + [plate[0], grow("t4m2", 0.015, 0.1, 0.36)], via + [plate[0], grow("t4m2", 0.02, 0.1, 0.36)])
    case("T4V2_EN_2_EN_3", via + [plate[1], grow("m5", 0.005, 0.1, 0.36)], via + [plate[1], grow("m5", 0.01, 0.1, 0.36)])


if __name__ == "__main__":
    if sys.argv[1] == "write":
        write(*sys.argv[2:], layers=LAYERS, datatype=1, sections=(wells, devices, contacts, metals, vias))
    else:
        # A structure that gets lost would not be noticed otherwise.
        cases = [line.split()[0] for line in open(sys.argv[3])]
        if (len(cases), len(set(cases))) != (388, 128):
            sys.exit(f"[ERROR] {len(cases)} structures for {len(set(cases))} rules instead of 388 for 128.")
        check(*sys.argv[2:], all_rules=False)
