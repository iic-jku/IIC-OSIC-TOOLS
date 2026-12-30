#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Keep the router away from the dense line ends inside the cells of ics55.

    ics55_line_ends.py <cell.lef>...

Rule MET1_S_5: beside a line end (narrower than 0.11 um) that has other metal
closer than 0.11 um in front of it, the metal needs 0.11 um of space, not 0.09,
for the last 0.11 um of the line. Many cells have two such line ends that face
each other. The cells alone are clean, but the metal of a via on a pin nearby can
come as close as 0.09 um. LEF cannot express this: for the router the two line
ends are fixed shapes of the cell, which it does not check against each other.

So each such side gets an obstruction, 0.02 um thick, right beside the line. The
router keeps its 0.09 um to it, which makes 0.11 um to the line.
"""

import re
import sys

SPACE = 110  # nm, space at the side and in front of a dense line end
WIDTH = 110  # a line end is narrower than this
SIDE = 90    # the rule leaves out jogs, whose side is shorter
THICK = 20   # SPACE minus the minimum spacing


def met1_rects(macro):
    rects, layer = [], None
    for line in macro.splitlines():
        w = line.split()
        if w[:1] == ["LAYER"]:
            layer = w[1]
        elif w[:1] == ["END"]:
            layer = None
        elif w[:1] == ["RECT"] and layer == "MET1":
            rects.append(tuple(round(float(v) * 1000) for v in w[1:5]))
        elif w[:1] == ["POLYGON"] and layer == "MET1":
            sys.exit("[ERROR] A MET1 shape is not a rectangle: " + line)
    return rects


def guards(rects):
    """The strips (x1, y1, x2, y2) beside the dense line ends of the merged rectangles."""
    found = set()
    for swap in (False, True):  # the line ends in x, then with x and y swapped those in y
        shapes = [(b, a, d, c) if swap else (a, b, c, d) for a, b, c, d in rects]
        xs = sorted({v for s in shapes for v in (s[0], s[2])})
        ys = sorted({v for s in shapes for v in (s[1], s[3])})
        xi, yi = ({v: i for i, v in enumerate(vs)} for vs in (xs, ys))
        # The fields of the grid that all edges span, with metal or without
        metal = {(i, j) for x1, y1, x2, y2 in shapes for i in range(xi[x1], xi[x2]) for j in range(yi[y1], yi[y2])}
        for step in (1, -1):  # ends to the right, to the left
            for i, j in metal:
                # j is the lowest field of an edge that has no metal in front of it
                if (i + step, j) in metal or ((i, j - 1) in metal and (i + step, j - 1) not in metal):
                    continue
                top = j
                while (i, top + 1) in metal and (i + step, top + 1) not in metal:
                    top += 1
                convex = not {(i, j - 1), (i, top + 1), (i + step, j - 1), (i + step, top + 1)} & metal
                x, y1, y2 = xs[i + (step == 1)], ys[j], ys[top + 1]
                if not convex or y2 - y1 >= WIDTH:
                    continue
                if not any(s[1] < y2 and s[3] > y1 and 0 < (s[0] - x if step == 1 else x - s[2]) < SPACE for s in shapes):
                    continue
                for row, y, out in ((top, y2, 1), (j, y1, -1)):
                    n = i  # the straight part of the side from the corner
                    while (n - step, row) in metal and (n - step, row + out) not in metal:
                        n -= step
                    length = abs(x - xs[n + (step == -1)])
                    if length >= SIDE:
                        far = x - step * min(length, SPACE)
                        strip = (min(x, far), min(y, y + out * THICK), max(x, far), max(y, y + out * THICK))
                        found.add((strip[1], strip[0], strip[3], strip[2]) if swap else strip)
    return sorted(found)


def main(name):
    count = [0, 0]

    def add(macro):
        strips = guards(met1_rects(macro.group()))
        if not strips:
            return macro.group()
        count[0] += 1
        count[1] += len(strips)
        lines = "    LAYER MET1 ;\n" + "".join("      RECT %g %g %g %g ;\n" % tuple(v / 1000 for v in s) for s in strips)
        text = macro.group()
        if text.count("\n  OBS\n") == 1:
            return text.replace("\n  OBS\n", "\n  OBS\n" + lines)
        if re.search(r"^\s*OBS\b", text, re.M):
            sys.exit(f"[ERROR] {name}: {macro.group(1)} has obstructions of an unknown form.")
        end = text.rindex("END " + macro.group(1))
        return text[:end] + "  OBS\n" + lines + "  END\n" + text[end:]

    text = re.sub(r"^MACRO (\S+)\n.*?^END \1$", add, open(name).read(), flags=re.S | re.M)
    if not count[0]:
        sys.exit(f"[ERROR] {name}: no dense line ends found.")
    open(name, "w").write(text)
    print(f"[INFO] {name}: {count[1]} obstructions beside dense line ends in {count[0]} cells.")


if len(sys.argv) < 2:
    sys.exit(__doc__)
for lef in sys.argv[1:]:
    main(lef)
