#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Make the emitter length el of the SG13G2 HBTs settable in VACASK.

The ngspice subcircuits of the HBTs take the emitter length as le in m or as
El in um, with the default El=le*1e6. VACASK does not let an instance set a
parameter whose default depends on another one (docs/cir-subckt.md), so every
netlist with npn13G2l or npn13G2v from xschem, which writes el, stops with

    Parameter 'el' not found.

This helper edits the converted model file. In each subcircuit with that
default, el becomes a constant 0, which stands for "not given", and the model
reads the derived parameter el_um:

    parameters nx=1 le=2.50e-6 ... el=0 ...
    parameters el_um=(el>0?el:le*1e6)

So both el and le work, as in ngspice. Without a default that depends on le
there is nothing to change, so this is a no-op once the PDK or VACASK's
converter avoids it, and it is idempotent. Regression test 036 sets both.
"""

import re
import sys

DEFAULT = re.compile(r'\bel=(le\*1e6)(?=\s|$)')
EL = re.compile(r'\bel\b')


def fix(lines: list) -> tuple:
    """Return the new lines and the names of the changed subcircuits."""
    out, changed = [], []
    name, active = None, False
    for line in lines:
        start = re.match(r'subckt\s+(\w+)', line)
        default = DEFAULT.search(line) if line.startswith("parameters") else None
        if start:
            name, active = start.group(1), False
        elif re.match(r'ends\b', line):
            active = False
        if default:
            out.append(DEFAULT.sub("el=0", line))
            out.append("parameters el_um=(el>0?el:%s)\n" % default.group(1))
            changed.append(name)
            active = True
        elif active and not line.startswith("//"):
            out.append(EL.sub("el_um", line))
        else:
            out.append(line)
    return out, changed


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: %s <converted sg13g2_hbt_mod.lib>" % sys.argv[0], file=sys.stderr)
        return 2
    path = sys.argv[1]
    # latin-1 keeps every byte, the PDK comments are not all UTF-8
    with open(path, 'r', encoding='latin-1', newline='') as f:
        lines = f.readlines()
    lines, changed = fix(lines)
    if not changed:
        print("[INFO] No HBT in %s derives el from le, nothing to change." % path)
        return 0
    with open(path, 'w', encoding='latin-1', newline='') as f:
        f.writelines(lines)
    print("[INFO] Made el settable in VACASK for %s." % ", ".join(changed))
    return 0


if __name__ == "__main__":
    sys.exit(main())
