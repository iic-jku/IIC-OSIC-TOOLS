#!/usr/bin/env python3
# ========================================================================
# Submission metadata (info.json) of a chip for the IHP Open-Silicon MPW
#
# SPDX-FileCopyrightText: 2026 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# SPDX-License-Identifier: Apache-2.0
#
# Usage: sak-ihp-info-json.py --name <name> --design-type <A|D|M|R|P>
#                             --license <spdx> --repository <url> [options]
#                             <chip.gds[.gz]>
#
# This script uses KLayout (https://www.klayout.de).
# ========================================================================

"""Write the info.json that IHP asks for beside the GDS of an MPW chip.

The format is the one ``gen_structure.py`` of IHP-GmbH/Open-Silicon-MPW
writes into ``doc/info.json``. The generator fills most fields with
placeholders (a seal ring of 1 um, an empty PDK version, process
``SG13CMOS`` for every PDK), and those are the fields IHP's review checks.
This command takes them from the layout and the container instead:

  - ``top_cell_name``: the top cell of the GDS (``-c`` selects one).
  - ``sealring_x``, ``sealring_y``: the die size in um, the extent of
    ``prBoundary`` (189/4) in the top cell. The seal ring ``EdgeSeal``
    (39/0) has to lie inside it with the same distance on all four sides,
    so that a moved or missing ring cannot ship with the size of the die.
  - ``pdk_version`` and the ``IHP-Open-PDK`` dependency: the commit in
    ``$PDK_ROOT/$PDK/COMMIT`` (``--pdk-commit`` overrides it).
  - ``process``: ``SG13G2`` for ``ihp-sg13g2``, ``SG13CMOS5L`` for
    ``ihp-sg13cmos5l`` (``--process`` overrides it).
  - ``tools``: the container tag (``$IIC_OSIC_TOOLS_VERSION``) and the
    KLayout version, plus ``--tool``.

Run it in the image the chip was signed off in, since the PDK commit and the
tools are read from the running container. Name, design type, license and
repository have no default, so that no placeholder reaches the file.

Exit codes: see ``EXIT_CODES``.
"""

import argparse
import json
import os
import re
import sys

EXIT_CODES = ("Exit codes: 0 written, 1 the layout fails a check (no prBoundary, no seal ring or "
              "one off center), nothing written, 2 a file is missing or unreadable, 3 wrong usage.")

PROCESS = {"ihp-sg13g2": "SG13G2", "ihp-sg13cmos5l": "SG13CMOS5L"}
DESIGN_TYPES = ("A", "D", "M", "R", "P")
PR_BOUNDARY = (189, 4)
EDGE_SEAL = (39, 0)

# KLayout provides the same API as the module 'pya' (inside the application)
# and as 'klayout.db' (standalone).
try:
    import pya
except ImportError:
    try:
        import klayout.db as pya
    except ImportError:
        print("[ERROR] KLayout Python module not found (tried 'pya' and 'klayout.db')",
              file=sys.stderr)
        sys.exit(2)


class ArgumentParser(argparse.ArgumentParser):
    """ArgumentParser that keeps exit code 2 for input errors."""

    def error(self, message):
        self.print_usage(sys.stderr)
        print(f"[ERROR] {message}", file=sys.stderr)
        sys.exit(3)


class CheckError(Exception):
    """The layout fails a check, exit code 1."""


def um(value):
    """A length in um without floating point noise of the database unit."""
    return round(value, 6)


def die_and_seal(path, cell_name):
    """Return the top cell name, the die size and the seal ring distance in um."""
    layout = pya.Layout()
    layout.read(path)
    if cell_name:
        cell = layout.cell(cell_name)
        if cell is None:
            raise ValueError(f"{path} has no cell '{cell_name}'")
    else:
        tops = layout.top_cells()
        if len(tops) != 1:
            names = ", ".join(c.name for c in tops)
            raise ValueError(f"{path} has {len(tops)} top cells ({names}), select one with -c")
        cell = tops[0]

    def extent(layer):
        index = layout.find_layer(*layer)
        if index is None:
            return None
        region = pya.Region(cell.begin_shapes_rec(index))
        return None if region.is_empty() else region.bbox().to_dtype(layout.dbu)

    die = extent(PR_BOUNDARY)
    if die is None:
        raise CheckError(f"cell '{cell.name}' has no prBoundary ({PR_BOUNDARY[0]}/{PR_BOUNDARY[1]}), "
                         f"so the die size is unknown")
    seal = extent(EDGE_SEAL)
    if seal is None:
        raise CheckError(f"cell '{cell.name}' has no seal ring (EdgeSeal, "
                         f"{EDGE_SEAL[0]}/{EDGE_SEAL[1]})")
    sides = [um(seal.left - die.left), um(seal.bottom - die.bottom),
             um(die.right - seal.right), um(die.top - seal.top)]
    if min(sides) < 0 or max(sides) - min(sides) > 1e-3:
        raise CheckError(f"the seal ring of cell '{cell.name}' is not centered in its prBoundary: "
                         f"{sides[0]}, {sides[1]}, {sides[2]} and {sides[3]} um from the left, "
                         f"bottom, right and top edge")
    return cell.name, um(die.width()), um(die.height()), sides[0]


def klayout_version():
    try:
        import klayout
        return klayout.__version__
    except (ImportError, AttributeError):
        return getattr(pya, "__version__", "unknown")


def key_values(pairs, option):
    """Return a dict of KEY=VALUE arguments."""
    out = {}
    for pair in pairs:
        key, sep, value = pair.partition("=")
        if not sep or not key:
            raise argparse.ArgumentTypeError(f"{option} needs KEY=VALUE, not '{pair}'")
        out[key] = value
    return out


def main():
    parser = ArgumentParser(
        description="Write the info.json of an IHP Open-Silicon MPW chip from its GDS and the "
                    "PDK of the container.",
        epilog=EXIT_CODES)
    parser.add_argument("gds", help="GDS or OASIS of the chip, gzipped or not")
    parser.add_argument("-o", "--output", default="info.json", help="file to write "
                        "(default: info.json, - for standard output)")
    parser.add_argument("-c", "--cell", help="top cell (default: the single top cell)")
    parser.add_argument("--name", required=True, help="name of the design")
    parser.add_argument("--design-type", required=True, choices=DESIGN_TYPES,
                        help="A analog, D digital, M mixed signal, R RF, P photonics")
    parser.add_argument("--license", required=True, help="SPDX license expression")
    parser.add_argument("--repository", required=True, help="URL of the design repository")
    parser.add_argument("--unique-id", help="ID that IHP assigned, if any")
    parser.add_argument("--trl", type=int, help="technology readiness level, if any")
    parser.add_argument("--process", help="process name (default: from $PDK)")
    parser.add_argument("--pdk-commit", help="commit of the IHP-Open-PDK (default: "
                        "$PDK_ROOT/$PDK/COMMIT)")
    parser.add_argument("--release-version", help="version of the release, for the release "
                        "block")
    parser.add_argument("--release-gds", help="path of the released GDS in the repository "
                        "(default: the GDS argument)")
    parser.add_argument("--release-netlist", help="path of the released netlist")
    parser.add_argument("--release-doc", help="path of the documentation")
    parser.add_argument("--dependency", action="append", default=[], metavar="KEY=VALUE",
                        help="further entry of the dependencies block (repeatable)")
    parser.add_argument("--tool", action="append", default=[], metavar="KEY=VALUE",
                        help="further entry of the tools block, for example librelane=3.1.0 "
                             "(repeatable)")
    args = parser.parse_args()

    for option, value in (("--name", args.name), ("--license", args.license)):
        if not value.strip():
            parser.error(f"{option} is empty")
    if not re.match(r"https?://\S+$", args.repository):
        parser.error(f"--repository needs a URL, not '{args.repository}'")
    try:
        dependencies = key_values(args.dependency, "--dependency")
        tools = key_values(args.tool, "--tool")
    except argparse.ArgumentTypeError as e:
        parser.error(str(e))

    pdk = os.environ.get("PDK", "")
    process = args.process or PROCESS.get(pdk)
    if not process:
        parser.error(f"PDK is '{pdk}', not an IHP PDK ({', '.join(PROCESS)}), give --process")
    commit = args.pdk_commit
    if not commit:
        path = os.path.join(os.environ.get("PDK_ROOT", ""), pdk, "COMMIT")
        try:
            with open(path, encoding="utf-8") as f:
                commit = f.read().strip()
        except OSError as e:
            print(f"[ERROR] PDK commit not found ({e}), give --pdk-commit", file=sys.stderr)
            return 2
    if not re.fullmatch(r"[0-9a-f]{7,40}", commit):
        print(f"[ERROR] '{commit}' is no git commit", file=sys.stderr)
        return 2

    try:
        top, width, height, inset = die_and_seal(args.gds, args.cell)
    except CheckError as e:
        print(f"[ERROR] {e}", file=sys.stderr)
        return 1
    except (OSError, RuntimeError, ValueError) as e:
        print(f"[ERROR] {e}", file=sys.stderr)
        return 2
    print(f"[INFO] {args.gds}: top cell '{top}', die {width} x {height} um, seal ring {inset} um "
          f"inside", file=sys.stderr)

    container = os.environ.get("IIC_OSIC_TOOLS_VERSION")
    base_tools = {}
    if container:
        base_tools["container"] = f"IIC-OSIC-TOOLS {container}"
    base_tools["klayout"] = klayout_version()
    info = {
        "name": args.name,
        "design_type": args.design_type,
        "technology": "IHP",
    }
    if args.unique_id:
        info["unique_id"] = args.unique_id
    info["license"] = args.license
    if args.trl is not None:
        info["trl"] = args.trl
    info.update({
        "sealring_x": width,
        "sealring_y": height,
        "repository": args.repository,
        "pdk_version": commit,
        "process": process,
        "dependencies": {"IHP-Open-PDK": commit, **dependencies},
        "tools": {**base_tools, **tools},
        "top_cell_name": top,
    })
    release = {}
    if args.release_version:
        release["version"] = args.release_version
    release["gds"] = args.release_gds or args.gds
    if args.release_netlist:
        release["netlist"] = args.release_netlist
    if args.release_doc:
        release["doc"] = args.release_doc
    info["release"] = release

    text = json.dumps(info, indent=2) + "\n"
    if args.output == "-":
        sys.stdout.write(text)
    else:
        with open(args.output, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"[INFO] Written {args.output}.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
