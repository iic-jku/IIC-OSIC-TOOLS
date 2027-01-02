#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
"""Repair three values and names VACASK's IHP converters get wrong.

VACASK's converters (sg13g2tovc.py and sg13cmos5ltovc.py) translate the ngspice
models and the xschem symbols of the IHP PDKs. Three things are lost there:

- level=3 of the diode cards. ng2vclib/m_masters.py reads "level" and never
  puts it back, also where its type_map says that it stays. Without it the
  breakdown current IBV is not scaled with the area (IHP-GmbH/IHP-Open-PDK#1307):
  a dpantenna of 5 um x 5 um has 4 % of its current at -12 V, without a message.

- GND. ngspice takes it for node 0, VACASK for a normal node. The MOS symbols
  with three pins have body=GND, so their bulk floats, without a message. The
  common include now has "ground 0 GND".

- lvsres. Its symbol writes a SPICE resistor, name, nodes and value, while an
  instance needs a model and a parameter name in VACASK. The symbol now writes
  "lvsres r=<value>", and the common include has this model.

Shared by install_ihp.sh and install_ihp_cmos5l.sh, and run before the converter.
Each change is skipped if it is there already. If its place is not found, this
fails instead of silently doing nothing: upstream restructured the converter,
and this helper needs a look.

The place can still be there after upstream repaired the same thing in another
way. So the helper runs again after the converter, with --check, and looks at the
converted files: one ground line, one lvsres model, all level=3 cards and the
model name in the symbol lvsres.

usage: fix_vacask_netlists.py <converter.py>
       fix_vacask_netlists.py --check <pdk_dir>
"""

import glob
import os
import re
import sys

MASTERS_OLD = """\
                                        continue
                                else:
                                    pnew.append((pname, pval))
                            params = pnew
"""
MASTERS_NEW = """\
                                        continue
                                pnew.append((pname, pval))
                            params = pnew
"""

COMMON_OLD = """\
    common_include = os.path.join(tech_src,"""
COMMON_NEW = """\
    txt += "\\n// Resistor of the xschem symbol lvsres\\nmodel lvsres sp_resistor\\n"
    txt += "\\n// GND is node 0, as in ngspice\\nground 0 GND\\n"

    common_include = os.path.join(tech_src,"""

SYMBOL_OLD = """\
    return line.replace("format=", "spectre_format=")

patches = {"""
SYMBOL_NEW = """\
    elif "lvsres" in line:
        # SPICE resistor without a model name
        line = line.replace("( @pinlist )", "( @pinlist ) lvsres r=")

    return line.replace("format=", "spectre_format=")

patches = {"""


def patch(path: str, changes: list) -> bool:
    """Apply (what, old, new) to the file, False if one of them has no place."""
    with open(path, 'r') as f:
        content = f.read()
    for what, old, new in changes:
        if new in content:
            print("[INFO] VACASK converter, %s: nothing to change." % what)
        elif content.count(old) == 1:
            content = content.replace(old, new)
            print("[INFO] VACASK converter, %s: patched." % what)
        else:
            print("[ERROR] VACASK converter, %s: place not found in %s, "
                  "fix_vacask_netlists.py needs updating." % (what, path),
                  file=sys.stderr)
            return False
    with open(path, 'w') as f:
        f.write(content)
    return True


def read(path: str) -> str:
    with open(path, 'r') as f:
        return f.read()


def check(pdk_dir: str) -> bool:
    """Look at the converted files of a PDK, False if a repair is not in them."""
    tech = os.path.join(pdk_dir, "libs.tech")
    errors = []

    def expect(what: str, got: int, want: int) -> None:
        if got != want:
            errors.append("%s: %d instead of %d" % (what, got, want))

    common = glob.glob(os.path.join(tech, "vacask", "models", "*_vacask_common.lib"))
    expect("common files", len(common), 1)
    for path in common:
        text = read(path)
        expect("ground lines with GND", len(re.findall(r"^\s*ground\b.*\bGND\b", text, re.M)), 1)
        expect("models lvsres", len(re.findall(r"^\s*model\s+lvsres\b", text, re.M)), 1)

    level3 = []
    for sim in ("vacask", "ngspice"):
        text = read(os.path.join(tech, sim, "models", "diodes.lib"))
        level3.append(len(re.findall(r"\blevel\s*=\s*3\b", text, re.I)))
    expect("level=3 cards in diodes.lib", *level3)

    paths = glob.glob(os.path.join(tech, "xschem", "*_pr", "lvsres.sym"))
    if not paths:
        errors.append("no symbol lvsres")
    for path in paths:
        line = "".join(re.findall(r"^spectre_format=.*", read(path), re.M))
        expect("model name in %s" % path, len(re.findall(r"\) lvsres r=", line)), 1)

    for error in errors:
        print("[ERROR] VACASK conversion of %s, %s." % (pdk_dir, error), file=sys.stderr)
    if not errors:
        print("[INFO] VACASK conversion of %s: all repairs are in the result." % pdk_dir)
    return not errors


def main() -> int:
    if len(sys.argv) == 3 and sys.argv[1] == "--check":
        return 0 if check(sys.argv[2]) else 1
    if len(sys.argv) != 2:
        print("usage: %s <converter.py> | --check <pdk_dir>" % sys.argv[0], file=sys.stderr)
        return 2
    converter = sys.argv[1]
    masters = os.path.join(os.path.dirname(converter), "ng2vclib", "m_masters.py")
    if not patch(masters, [("level of the diodes", MASTERS_OLD, MASTERS_NEW)]):
        return 1
    if not patch(converter, [("ground and lvsres model", COMMON_OLD, COMMON_NEW),
                             ("lvsres symbol", SYMBOL_OLD, SYMBOL_NEW)]):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
