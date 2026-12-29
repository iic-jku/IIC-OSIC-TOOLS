#!/usr/bin/env python3
# ========================================================================
# Schematic drawing script (HDL code, SPICE, CDL and Spectre netlists to SVG)
#
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl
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
# sak-net2svg.py --help lists the options.
#
# This script uses netlistsvg (https://github.com/iic-jku/netlistsvg), and for HDL
# code Yosys (https://github.com/YosysHQ/yosys) with its slang and ghdl plugins.
# ========================================================================

"""Draw HDL code or a netlist as an SVG schematic."""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from typing import NoReturn

# also with PYTHONSAFEPATH set, and before another copy of the modules in PYTHONPATH
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))

from sak_common import TEXT, SakError, error, need_tools, run_command  # pylint: disable=wrong-import-position

ERR_NO_PARAM = 1
ERR_CMD_NOT_FOUND = 2
ERR_FILE_NOT_FOUND = 3
ERR_WRONG_TYPE = 4
ERR_CONVERSION = 5

HDL_TYPES = {".v": "verilog", ".sv": "systemverilog", ".vhd": "vhdl", ".vhdl": "vhdl"}
LINK_NAMES = {"verilog": "in.v", "systemverilog": "in.sv", "vhdl": "in.vhd"}

SIMPLIFY = "opt -undriven; wreduce; peepopt; opt_clean; memory_collect; opt -mux_undef; clean;"

# The network simplex layout has fewer crossings and shorter wires than the default
# one, but it gets slow and then runs out of stack on large or deep netlists. Then the
# default layout is used.
BETTER_LAYOUT = ("--elk", "layered.layering.strategy=NETWORK_SIMPLEX",
                 "--elk", "layered.nodePlacement.strategy=NETWORK_SIMPLEX",
                 "--elk", "layered.thoroughness=30")
MAX_CELLS = 300
MAX_SECONDS = 15

DESCRIPTION = """\
Draws the schematic of HDL code or of a netlist as SVG.

HDL code (.v, .sv, .vhd, .vhdl) is read with Yosys. The top module is drawn, with
the modules below it as boxes. The netlist is simplified for the drawing: unused
bits and don't-care values are removed, and the ports of a memory are collected in
one box.

Every other file is a netlist: SPICE, CDL or Spectre, drawn like in an analog
textbook, or the JSON netlist of Yosys, drawn as it is.
"""

EPILOG = """\
Options after -- go to netlistsvg (netlistsvg --help lists them), for example:
  HDL code:        --expand all, --hide clk,rst_n
  analog netlists: --flatten all, --no-values, --no-dummies, --label vb1,vb2
"""


class Parser(argparse.ArgumentParser):
    """Ends with the error message format and the exit code of this script."""

    def error(self, message: str) -> NoReturn:
        self.print_usage(sys.stdout)
        error(ERR_NO_PARAM, f"{message[:1].upper()}{message[1:]}!")


def parse_arguments(args: list[str], prog: str) -> tuple[argparse.Namespace, list[str]]:
    """The arguments of this script, and those behind -- for netlistsvg."""
    parser = Parser(prog=os.path.basename(prog), description=DESCRIPTION, epilog=EPILOG, allow_abbrev=False,
                    formatter_class=argparse.RawDescriptionHelpFormatter,
                    usage="%(prog)s [-r] [-t <type>] <input> <output.svg> [<top>] [-- <netlistsvg options>]")
    parser.add_argument("-r", "--raw", action="store_true", help="draw HDL code as read, without simplifying the netlist")
    parser.add_argument("-t", "--type", choices=(*LINK_NAMES, "netlist"), metavar="<type>",
                        help="verilog, systemverilog, vhdl or netlist (default: from the file extension)")
    parser.add_argument("input", metavar="<input>", help="HDL code or netlist")
    parser.add_argument("output", metavar="<output.svg>", help="drawing")
    parser.add_argument("top", metavar="<top>", nargs="?", default="",
                        help="module or subcircuit to draw (default: the one that no other one uses)")
    if not args:
        parser.print_help()
        raise SakError(ERR_NO_PARAM, "No arguments given")
    split = args.index("--") if "--" in args else len(args)
    options = parser.parse_args(args[:split])
    if not options.type:
        options.type = HDL_TYPES.get(os.path.splitext(options.input)[1].lower(), "netlist")
    if options.raw and options.type == "netlist":
        parser.error("option -r is only for HDL code")
    return options, args[split + 1:]


def show_log(path: str) -> None:
    """Print the output of a tool."""
    with open(path, **TEXT) as log:
        sys.stdout.write(log.read())


def run_tool(command: list[str], log: str, seconds: float | None = None, cwd: str | None = None) -> bool:
    """Run a tool with its output in the file ``log``, in the directory ``cwd``. False if it fails or takes longer than ``seconds``."""
    with open(log, "wb") as out:
        try:
            return subprocess.run(command, stdout=out, stderr=subprocess.STDOUT, timeout=seconds, cwd=cwd, check=False).returncode == 0
        except subprocess.TimeoutExpired:
            return False


def read_hdl(options: argparse.Namespace, work: str) -> str:
    """Convert HDL code with Yosys, returns the path of the JSON netlist."""
    # The Yosys commands do not all accept a path with spaces, so they get a link.
    # Files included by the input are searched next to it. Yosys writes the path into
    # names that are in the drawing, so it is relative: the same input gives the same drawing.
    source = os.path.abspath(options.input)
    link = LINK_NAMES[options.type]
    os.symlink(source, os.path.join(work, link))
    os.symlink(os.path.dirname(source), os.path.join(work, "dir"))
    top = options.top
    cwd: str | None = work
    if options.type == "verilog":
        read = f"read_verilog -Idir {link}"
    elif options.type == "systemverilog":
        # slang knows more of SystemVerilog than read_verilog -sv
        read = f"read_slang --best-effort-hierarchy --allow-toplevel-iface-ports -I {work}/dir {f'--top {top}' if top else ''} {work}/{link}"
        # its messages name the files relative to the current directory
        cwd = None
    else:
        read = f"ghdl --std=08 --workdir=. {link} -e {top}"
        # ghdl names the top module in lower case
        top = top.lower()
    hierarchy = f"-top {top}" if top else "-auto-top"
    simplify = "" if options.raw else SIMPLIFY
    netlist = os.path.join(work, "out.json")
    log = os.path.join(work, "yosys.log")
    # opt is optional, makes nicer looking schematic
    if not run_tool(["yosys", "-q", "-p", f"{read}; hierarchy {hierarchy}; proc; opt; {simplify} write_json {netlist}"], log, cwd=cwd):
        show_log(log)
        error(ERR_CONVERSION, f"Yosys could not read {options.input}!")
    return netlist


def check_netlist(path: str) -> None:
    """Refuse files that would be read as a SPICE netlist, although they are none."""
    with open(path, **TEXT) as file:
        text = file.read()
    if text.lstrip("\ufeff \t\r\n").startswith("<"):
        error(ERR_WRONG_TYPE, f"{path} is neither HDL code nor a netlist!")
    if re.search(r"^\s*(endmodule\b|architecture\s+\w+\s+of\b)", text, re.IGNORECASE | re.MULTILINE):
        error(ERR_WRONG_TYPE, f"{path} looks like HDL code, --type tells its language!")


def count_cells(netlist: str, top: str) -> int | None:
    """The number of cells in the top module of a Yosys netlist, None for a SPICE or Spectre netlist."""
    with open(netlist, **TEXT) as file:
        if not file.read(100).lstrip().startswith("{"):
            return None
        file.seek(0)
        try:
            modules = json.load(file)["modules"]
            if top in modules:
                return len(modules[top]["cells"])
            tops = [m for m in modules.values() if int(m.get("attributes", {}).get("top", "0"), 2)]
            return max(len(m["cells"]) for m in tops or modules.values())
        except (ValueError, KeyError, TypeError, AttributeError):
            # netlistsvg says what is wrong with the file
            return MAX_CELLS + 1


def draw(netlist: str, top: str, extra: list[str], work: str) -> str | None:
    """Draw a netlist, returns the path of the SVG file or None."""
    drawing = os.path.join(work, "out.svg")
    log = os.path.join(work, "netlistsvg.log")
    # a relative path keeps its name in the messages, but must not look like an option
    command = ["netlistsvg", f"./{netlist}" if netlist.startswith("-") else netlist, "-o", drawing]
    if top:
        command += ["--top", top]

    def attempt(layout: tuple[str, ...] = (), seconds: float | None = None) -> bool:
        if os.path.exists(drawing):
            os.remove(drawing)
        return run_tool([*command, *layout, *extra], log, seconds) and os.path.exists(drawing) and os.path.getsize(drawing) > 0

    cells = count_cells(netlist, top)
    better = cells is not None and cells <= MAX_CELLS
    if not (better and attempt(BETTER_LAYOUT, MAX_SECONDS)) and not attempt():
        show_log(log)
        return None
    # Skipped lines and devices that are not drawn
    with open(log, **TEXT) as file:
        for line in file:
            print(line.rstrip("\n").replace("netlistsvg:", "[WARNING]", 1))
    return drawing


def run(args: list[str], prog: str) -> str:
    """Draw the input, returns the path of the drawing."""
    options, extra = parse_arguments(args, prog)
    hdl = options.type != "netlist"
    if hdl:
        need_tools(ERR_CMD_NOT_FOUND, ("yosys", "yosys"))
    need_tools(ERR_CMD_NOT_FOUND, ("netlistsvg", "netlistsvg"))
    if not os.path.isfile(options.input):
        error(ERR_FILE_NOT_FOUND, f"File {options.input} not found!")
    if not hdl:
        check_netlist(options.input)
    print(f"[INFO] Reading {options.input}")
    with tempfile.TemporaryDirectory() as work:
        if hdl:
            # Yosys marks the top module in the netlist
            drawing = draw(read_hdl(options, work), "", extra, work)
        else:
            drawing = draw(options.input, options.top, extra, work)
        if not drawing:
            error(ERR_CONVERSION, f"netlistsvg could not draw {options.input}!")
        with open(drawing, "rb") as file:
            svg = file.read()
    try:
        with open(options.output, "wb") as file:
            file.write(svg)
    except OSError as exc:
        error(ERR_CONVERSION, f"Could not write {options.output}: {exc.strerror}!")
    return options.output


def finish(output: str, _result: None) -> tuple[int, str]:
    """The end of a successful run."""
    print(f"[DONE] Schematic written to {output}")
    return 0, ""


if __name__ == "__main__":
    run_command("sak-net2svg", "", run, finish, ERR_CONVERSION)
