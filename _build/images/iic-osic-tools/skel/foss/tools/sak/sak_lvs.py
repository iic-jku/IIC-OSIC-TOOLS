#!/usr/bin/env python3
# ========================================================================
# LVS (Layout-vs-Schematic) for Open-Source IC Design
#
# SPDX-FileCopyrightText: 2021-2027 Harald Pretl and Simon Dorrer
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
# The code of the command sak-lvs.py (sak-lvs.sh), also for import by other Python programs.
# ========================================================================

"""LVS with Magic+Netgen and KLayout.

The command is sak-lvs.py, or sak-lvs.sh as before. In a Python program:

    import sak_lvs
    result = sak_lvs.run(["-m", "-w", "out", "inv"])

run() takes the arguments of the command, returns the result and raises sak_common.SakError if there is none.
"""

import glob
import itertools
import os
import re
import sys

from sak_common import (
    ERR_NO_PARAM, IHP, MAG_EXT, NO_MAGIC, TEXT, Debug, Jobs, JsonResult, Option, Result,
    check_top_cell, count_text, current_dir, decompress, error, files_below, find_view, glob_match, has_line, magic_command, need_tools, new_dir,
    option_error, os_errors, parse_options, pdk_environment, pdk_family, finish_check, read_text, remove, remove_matching,
    result_dir, run_command, tcl_flatten, tcl_read_gds, write_lines, write_text)

ERR_LVS_MISMATCH = 1
ERR_FILE_NOT_FOUND = 2
ERR_NO_VAR = 4
ERR_NO_RESULT = 5
ERR_PDK_NOT_SUPPORTED = 6
ERR_UNKNOWN_FILE = 7
ERR_CMD_NOT_FOUND = 8

# the error texts of the --json object, the full message is on stderr
JSON_REASONS = {
    ERR_LVS_MISMATCH: "LVS mismatch",
    ERR_FILE_NOT_FOUND: "input file not found",
    ERR_NO_PARAM: "wrong usage or missing parameter",
    ERR_NO_VAR: "parameter or PDK environment variable not set",
    ERR_NO_RESULT: "an LVS run failed or produced no result",
    ERR_PDK_NOT_SUPPORTED: "PDK not supported",
    ERR_UNKNOWN_FILE: "unsupported file format",
    ERR_CMD_NOT_FOUND: "a required tool was not found",
}

USAGE = """
LVS script for Magic+Netgen and KLayout (ICD@JKU)

Usage: {prog} [--json] [-d] [-m|-k|-b] [-H] [-F <cells>] [-B <cells>] [-D <models>] [-N <file>] [-J <nets>]... [-W] [-w <workdir>] [-s <schematic>|<netlist> -l <layout> -c <cellname> | <cellname>]

       Specify <cellname> to use for schematic and layout, resolved against the
       current dir using default name prefixes (.sch|.spice|.spc|.cdl|.v|.mag|
       .mag.gz|.gds|.gds.gz|.klay.gds). When no <cellname> is specified use -s,
       -l, and -c to point to the corresponding files and name the topcell.

       -m, --engine magic: Run Magic+Netgen LVS (default, not for ics55, asap7, nangate45 and TR-1um, which have no Magic technology)
       -k, --engine klayout: Run KLayout LVS. A port whose label in the layout is on another net fails the run, and a
          port whose net has no label in the top cell passes with a warning on sky130A and gf180mcuD
       -b, --engine magic,klayout: Run Magic+Netgen and KLayout LVS
       -H, --hierarchical: Magic+Netgen: extract the layout hierarchically, so that Netgen compares cell by cell.
          Under a top cell without ports (a fill wrapper) Netgen matches the pins of the design cell
          by their connections, so swapped pin names pass there: check the design cell itself too
       -F, --flatten <cells>: Magic+Netgen: comma-separated GDS <cells> that Magic reads flat into their parents, for cells
          that take an implant or well from outside (the flat mode alone does not fix those)
       -B, --black-box <cells>: Magic+Netgen with -H: comma-separated <cells> that Netgen compares by their pins only, for
          a cell Magic cannot extract (a black box), repeatable. Their subcircuits are emptied in the
          layout netlist and in a copy of the netlist (not in files it includes), and Netgen runs
          with -blackbox. Against a SPICE netlist or a schematic, a cell that is empty in one netlist
          only fails the run unless -B lists it. A cell without a device, such as a coil, needs an empty
          subcircuit in the netlist and a pin shape with a label at each terminal in the cell itself. A net
          that touches it more than one grid step beside the pin shapes fails the run, and so do two such
          cells that touch or overlap each other. Such a cell inside of another one is part of its inside.
          List both, since an empty subcircuit in the netlist of such a cell counts as a missing device unless
          -B lists it and the layout has it without a device, and so does a file that Netgen does not read.
          A pin of a black box that only one netlist has passes if nothing else is on its net.
          The inside of a black box is not checked
       -D, --diode-models <models>: Magic+Netgen: comma-separated diode <models> that get their longer side as w in both
          netlists, since Magic writes w and l of a diode in the order of its orientation, repeatable
       -N, --netgen-setup <file>: Magic+Netgen: a Tcl <file> that Netgen sources after the PDK setup, for extra setup lines.
          An error in the setup fails the run, and -N can be given once
       -J, --join-nets <nets>: KLayout: comma-separated <nets> that the netlist joins into its first one (repeatable),
          their port mismatch on the layout net that carries all their labels is accepted
       -W, --wrapper: KLayout: the layout top cell is a wrapper without labels around the design, the port
          mismatches of its unnamed nets and of pad nets named <instance>.<label> are accepted.
          The labels of unnamed nets, such as a pad without its label or a supply that runs in the
          wrapper itself, are not compared, so check the design cell itself too
       --klayout-black-box <expressions>: KLayout with ics55: the deck compares the cells whose whole name matches
          one of these blank-separated regular expressions by their pins only, for the IO cells and for
          a macro without devices in the netlist (see the README of ics55), repeatable
       -H, -F, -B, -D, -N, -J and -W of an engine that -b drops are ignored with a warning
       -s, --schematic <schematic>: Use this <schematic> (xschem .sch schematic, SPICE/CDL netlist, or Verilog netlist)
       -l, --layout <layout>: Use this <layout> view
       -c, --cell <cellname>: Name of <topcell>
       -w, --workdir <workdir>: Use <workdir> to store result files (default current dir)
       -d, --debug: Enable debug information
       --json: Print one JSON object with the result on stdout, all messages go to stderr
       --help: Print this text
       A long option takes its value as --name value or --name=value
"""

# a new option gets a long name only, the letters stay for compatibility
OPTIONS = [
    Option("engine", value=True),
    Option(letter="m"),
    Option(letter="k"),
    Option(letter="b"),
    Option("hierarchical", "H"),
    Option("flatten", "F", True),
    Option("black-box", "B", True),
    Option("diode-models", "D", True),
    Option("netgen-setup", "N", True),
    Option("join-nets", "J", True),
    Option("wrapper", "W"),
    Option("klayout-black-box", value=True),
    Option("schematic", "s", True),
    Option("layout", "l", True),
    Option("cell", "c", True),
    Option("workdir", "w", True),
    Option("debug", "d"),
]
# the engines as (Magic+Netgen, KLayout)
ENGINES = {
    "magic": (True, False),
    "klayout": (False, True),
    "magic,klayout": (True, True),
    "klayout,magic": (True, True),
}
ENGINE_LETTERS = {"m": "magic", "k": "klayout", "b": "magic,klayout"}

# The kinds of a schematic by extension. A netlist fits one engine only: Magic+Netgen needs SPICE, KLayout needs CDL (xschem writes them with different flags, they are not interchangeable).
# An xschem schematic fits both, since the matching netlist is generated on the fly.
SCHEMATIC_KINDS = {".sch": "xschem", ".spice": "spice", ".spc": "spice", ".cdl": "cdl", ".v": "verilog"}
# the lookup order for a cell name
SCHEMATIC_VIEWS = (".v", ".sch", ".spice", ".spc", ".cdl")

BLACK_BOX_LIST = "The following subcircuits were treated as black boxes"

# A -B cell without a device, such as a coil, is plain wire for Magic: ext2spice writes no subcircuit for it, and all its pins are one net. So its geometry is
# cut in two parts, in memory only, and the whole layout is extracted with each of them, so that no contact with the cell gets lost:
# - "inside" is everything but the metal of the pins. Whatever the layout connects to it touches the cell beside its pins.
# - "pins" is the rest, as an abstract view, which "ext2spice blackbox on" writes as a subcircuit.
# A pin is the rectangle of its label, which Magic takes from the drawn pin shape, and one grid step around it, since a wire may end flush with the pin.
# Magic ties every p tap to the one substrate, which is no wire, so both parts come without taps, and a net of the cell with a tap needs a pin.
# Two cells that are cut this way must not touch each other, since a contact of one cell's pin with the other one is in neither part, see Lvs._box_overlaps().
# The findings go line by line to a file, which Lvs._abstract_boxes() reads, with the bounding box of each cell and the size of the grid in um.
BLACK_BOX_TCL = r"""
proc sak_black_boxes {part cells found} {
    set fp [open $found w]
    set boxes {}
    foreach cell [cellname list allcells] {
        if {[string tolower $cell] in $cells} {lappend boxes $cell}
    }
    foreach cell $cells {
        if {$cell ni [string tolower $boxes]} {error "$cell is not read"}
    }
    # a name for the flat copy that no cell has
    set flat sak_flat
    while {$flat in [cellname list allcells]} {append flat _}
    # all of them become flat before the first one is cut, since one can hold another one
    foreach cell $boxes {
        # Magic reads a read-only cell (a .mag that is write-protected or locked) as not editable, also after it is made writeable, until it is loaded again
        load $cell
        cellname writeable $cell true
        load $cell
        # by way of a flat copy, since "flatten -doinplace" on a selected column of cells does not come back, and with the use as "cellname list childinst" names it, it leaves an array as it is
        if {[llength [cellname list childinst $cell]]} {
            select top cell
            flatten -nolabels $flat
            foreach use [cellname list childinst $cell] {
                # an array is listed as name\[0\]
                select cell [regsub {\\\[.*} $use {}]
                delete
            }
            getcell $flat child 0 0 parent 0 0
            select cell [cellname list childinst $cell]
            flatten -nolabels -doinplace
            cellname delete $flat -noprompt
        }
        if {[llength [cellname list childinst $cell]]} {error "cannot flatten $cell"}
    }
    foreach cell $boxes {
        load $cell
        select top cell
        # by their index, since "port <name>" takes a name that is a number for an index
        set ports {}
        for {set i [port first]} {$i ne "" && $i >= 0} {set i [port $i next]} {lappend ports [port $i name]}
        box grow c 1
        select area labels
        set pins {}
        set names {}
        foreach name [setlabel text] layer [setlabel layer] rect [setlabel box] {
            if {$name ni $ports} {continue}
            if {[string tolower $name] in $names} {puts $fp "twice $cell $name"}
            lappend names [string tolower $name]
            lassign $rect l b r t
            lappend pins [list $layer [incr l -1] [incr b -1] [incr r] [incr t]]
        }
        if {[llength $pins] == 0} {
            puts $fp "nopins $cell"
            continue
        }
        select top cell
        puts $fp "box $cell [box values] [cif scale output]"
        extract cell sak_tap
        set ext [open sak_tap.ext r]
        foreach line [split [read $ext] \n] {
            if {[regexp {^substrate "([^"]*)" \S+ \S+ \S+ \S+ (\S+)} $line - node type] && $type ne "space" && [string tolower $node] ni $names} {
                puts $fp "tap $cell $node"
            }
        }
        close $ext
        file delete sak_tap.ext
        select top cell
        box grow c 2
        lassign [box values] x1 y1 x2 y2
        foreach layer {psubdiff mvpsubdiff} {catch {erase $layer}}
        if {$part eq "inside"} {
            erase labels
            foreach pin $pins {
                box values {*}[lrange $pin 1 end]
                erase [lindex $pin 0]
            }
            continue
        }
        # erase every field between the lines of all pin edges that is in no pin
        set xs [list $x1 $x2]
        set ys [list $y1 $y2]
        foreach pin $pins {
            lassign $pin - l b r t
            lappend xs $l $r
            lappend ys $b $t
        }
        set xs [lsort -integer -unique $xs]
        set ys [lsort -integer -unique $ys]
        foreach x1 [lrange $xs 0 end-1] x2 [lrange $xs 1 end] {
            foreach y1 [lrange $ys 0 end-1] y2 [lrange $ys 1 end] {
                set keep 0
                foreach pin $pins {
                    lassign $pin - l b r t
                    if {$x1 >= $l && $x2 <= $r && $y1 >= $b && $y2 <= $t} {set keep 1}
                }
                if {!$keep} {
                    box values $x1 $y1 $x2 $y2
                    erase *
                }
            }
        }
        property LEFview TRUE
    }
    close $fp
}
"""


# ========================================================================
# options
# ========================================================================

def given_path(path: str) -> str:
    """The absolute path of a file given with -s or -l, empty if its directory does not exist."""
    real = os.path.realpath(path)
    return real if path and os.path.isdir(os.path.dirname(real)) else ""


class Settings:
    """The options, with their defaults."""

    def __init__(self, found: list[tuple[str, str]]):
        self.debug = Debug()
        self.magic, self.klayout = ENGINES["magic"]
        self.workdir = current_dir()
        self.schematic: str | None = None
        self.schematic_kind = ""
        self.layout: str | None = None
        self.cell: str | None = None
        # see the usage for these
        self.hier = False
        self.flat_cells: list[str] = []
        self.black_boxes: list[str] = []
        self.diode_models: list[str] = []
        self.netgen_extra = ""
        self.joins: list[list[str]] = []
        self.wrapper = False
        self.klayout_boxes = ""
        for flag, value in found:
            self.debug.option(flag, value, OPTIONS)
            self._set(flag, value)
        # the engines asked for: the options of an engine that the checks drop are ignored with a warning
        self.asked_magic, self.asked_klayout = self.magic, self.klayout

    def _set(self, flag: str, value: str) -> None:
        if flag == "--engine":
            if value not in ENGINES:
                option_error(ERR_NO_PARAM, f"Unknown engine <{value}> for --engine (expected magic, klayout or magic,klayout)")
            self.magic, self.klayout = ENGINES[value]
        elif flag in ENGINE_LETTERS:
            self.magic, self.klayout = ENGINES[ENGINE_LETTERS[flag]]
        elif flag in ("B", "D"):
            names = value.split(",")
            if "" in names or re.search(r"[ \t]", value):
                error(ERR_NO_PARAM, f"-{flag} takes comma-separated names without blanks or empty names, got <{value}>!")
            # repeatable, the names add up
            if flag == "B":
                self.black_boxes += names
            else:
                self.diode_models += names
        elif flag == "N":
            if not value:
                error(ERR_NO_PARAM, "-N needs a Tcl file!")
            if self.netgen_extra:
                error(ERR_NO_PARAM, "-N is given twice, put the setup lines into one file!")
            self.netgen_extra = value
        elif flag == "H":
            self.hier = True
        elif flag == "F":
            if not value:
                error(ERR_NO_PARAM, "-F needs at least one cell name!")
            self.flat_cells = value.removesuffix(",").split(",")
        elif flag == "J":
            nets = value.split(",")
            if (len(nets) > 1 and "" in nets) or " " in value:
                error(ERR_NO_PARAM, f"-J takes comma-separated net names without blanks or empty names, got <{value}>!")
            if len(nets) < 2:
                error(ERR_NO_PARAM, f"-J needs at least two comma-separated net names, got <{value}>!")
            self.joins.append(nets)
        elif flag == "W":
            self.wrapper = True
        elif flag == "--klayout-black-box":
            # repeatable, the expressions add up
            self.klayout_boxes = f"{self.klayout_boxes} {value}".strip()
            if not value.strip():
                error(ERR_NO_PARAM, "--klayout-black-box needs at least one expression!")
        elif flag == "w":
            self.workdir = result_dir(value)
        elif flag == "s":
            self.schematic = given_path(value)
            # the extension of the file only, not an occurrence somewhere in the path
            self.schematic_kind = SCHEMATIC_KINDS.get(os.path.splitext("x" + os.path.basename(self.schematic))[1], "")
            if not self.schematic_kind:
                error(ERR_UNKNOWN_FILE, f"Unknown file format of <{self.schematic}>!")
        elif flag == "l":
            self.layout = given_path(value)
            if not self.layout.endswith((".gds", ".gds.gz", *MAG_EXT)):
                error(ERR_UNKNOWN_FILE, f"Unknown file format of <{self.layout}>!")
        elif flag == "c":
            self.cell = value

    def files_given(self) -> bool:
        """True with -s, -l and -c, an error if only some of them are given."""
        given = {"s": self.schematic, "l": self.layout, "c": self.cell}
        if all(value is None for value in given.values()):
            return False
        for flag, value in given.items():
            if value is None:
                error(ERR_NO_VAR, f"Parameter -{flag} not set! All 3 parameters (-s, -l, -c) are needed.")
        return True

    def find_files(self, rest: list[str]) -> None:
        """Set schematic, layout and cell, from -s, -l and -c or looked up for the cell name given as argument."""
        if self.files_given():
            for path in (self.schematic, self.layout):
                if not os.path.isfile(path):
                    error(ERR_FILE_NOT_FOUND, f"File <{path}> not found!")
        else:
            self.cell = rest[0] if rest else ""
            ext = next((e for e in SCHEMATIC_VIEWS if os.path.isfile(self.cell + e)), "")
            if not ext:
                error(ERR_FILE_NOT_FOUND, f"No schematic/SPICE/CDL netlist/Verilog file for <{self.cell}> found!")
            self.schematic, self.schematic_kind = self.cell + ext, SCHEMATIC_KINDS[ext]
            self.layout = find_view(self.cell)
            if not self.layout:
                error(ERR_FILE_NOT_FOUND, f"No layout file for <{self.cell}> found!")
        # absolute, since Magic runs in the run dir
        self.layout = os.path.realpath(self.layout)
        kind = {"verilog": "Verilog file", "xschem": "schematic file"}.get(self.schematic_kind, "SPICE/CDL netlist file")
        self.debug(f"Using {kind} <{self.schematic}>.")
        self.debug(f"Using layout file <{self.layout}>.")

    def check_tools(self) -> None:
        """Stop if a tool of the selected engines is missing."""
        if self.magic:
            need_tools(ERR_CMD_NOT_FOUND, ("magic", "magic"), ("netgen", "netgen"))
        if self.klayout:
            need_tools(ERR_CMD_NOT_FOUND, ("klayout", "klayout"))
        # only needed to netlist a schematic
        if self.schematic_kind == "xschem":
            need_tools(ERR_CMD_NOT_FOUND, ("xschem", "xschem"))

    def _drop_magic(self, warning: str, message: str, code: int) -> None:
        if not self.klayout:
            error(code, message)
        print(f"[WARNING] {warning}, running KLayout LVS only.")
        self.magic = False

    def _drop_klayout(self, warning: str, message: str) -> None:
        if not self.magic:
            error(ERR_UNKNOWN_FILE, message)
        print(f"[WARNING] {warning}, running Magic+Netgen LVS only.")
        self.klayout = False

    def check_engines(self, family: str) -> None:
        """Drop an engine that cannot run with a warning, or stop if no other engine is left."""
        if self.klayout_boxes and family != "ics55":
            error(ERR_NO_PARAM, f"--klayout-black-box is for ics55 only, not for {os.environ['PDK']}!")
        if self.magic and family in NO_MAGIC:
            text = f"Magic+Netgen LVS is not available for {os.environ['PDK']}"
            self._drop_magic(text, f"{text}, use -k for KLayout LVS!", ERR_PDK_NOT_SUPPORTED)
        if self.klayout and self.layout.endswith(MAG_EXT):
            self._drop_klayout("KLayout LVS needs a GDS layout", f"KLayout LVS needs a GDS layout (got <{self.layout}>)!")
        if self.klayout and self.schematic_kind == "verilog":
            text = "KLayout LVS does not support a Verilog netlist"
            self._drop_klayout(text, f"{text}!")
        if self.klayout and self.schematic_kind == "spice":
            self._drop_klayout("KLayout LVS needs a CDL netlist but a SPICE netlist was provided",
                               f"KLayout LVS needs a CDL netlist, but a SPICE netlist was provided (<{self.schematic}>)!")
        if self.magic and self.schematic_kind == "cdl":
            self._drop_magic("Magic+Netgen LVS needs a SPICE netlist but a CDL netlist was provided",
                             f"Magic+Netgen LVS needs a SPICE netlist, but a CDL netlist was provided (<{self.schematic}>)!", ERR_UNKNOWN_FILE)

    @staticmethod
    def _ignored(flags: str, engine: str, asked: bool) -> None:
        """The options ``flags`` of an engine that does not run: a warning if it was asked for, else an error."""
        text = f"{flags} apply to {engine} LVS, which does not run"
        if not asked:
            error(ERR_NO_PARAM, f"{text}!")
        print(f"[WARNING] {text}, so they are ignored.")

    def check_options(self) -> None:
        """-H, -F, -B, -D and -N shape the Magic+Netgen run, -J and -W the KLayout verdict, so each needs its engine."""
        if (self.hier or self.flat_cells) and not self.magic:
            self._ignored("-H and -F", "Magic+Netgen", self.asked_magic)
            self.hier, self.flat_cells = False, []
        if (self.black_boxes or self.diode_models or self.netgen_extra) and not self.magic:
            self._ignored("-B, -D and -N", "Magic+Netgen", self.asked_magic)
            self.black_boxes, self.diode_models, self.netgen_extra = [], [], ""
        # -B and -D edit the netlist, which a Verilog netlist is not
        if (self.black_boxes or self.diode_models) and self.schematic_kind == "verilog":
            error(ERR_UNKNOWN_FILE, f"-B and -D need a SPICE netlist or a schematic, not a Verilog netlist (got <{self.schematic}>)!")
        # a black box is a subcircuit, and only -H keeps the subcircuits of the layout, a flat extraction has none
        if self.black_boxes and not self.hier:
            error(ERR_NO_PARAM, "-B needs -H: the flat extraction leaves no subcircuit to compare by its pins!")
        if self.netgen_extra:
            if not os.path.isfile(self.netgen_extra):
                error(ERR_FILE_NOT_FOUND, f"-N file <{self.netgen_extra}> not found!")
            self.netgen_extra = os.path.normpath(os.path.join(current_dir(), self.netgen_extra))
            # the path goes braced into the Netgen setup
            if re.search(r"[{}\\]", self.netgen_extra):
                error(ERR_NO_PARAM, f"-N takes a path without braces or backslashes, got <{self.netgen_extra}>!")
        if (self.joins or self.wrapper) and not self.klayout:
            self._ignored("-J and -W", "KLayout", self.asked_klayout)
            self.joins, self.wrapper = [], False
        if self.flat_cells and self.layout.endswith(MAG_EXT):
            error(ERR_UNKNOWN_FILE, f"-F needs a GDS layout (got <{self.layout}>)!")
        for cell in self.flat_cells:
            # Each name goes braced into the Magic Tcl script. As for sak-drc.sh -f, Magic reads a negated set [!...] as a plain list of characters.
            if not cell or re.search(r"[ \t{}\\]|\[!", cell):
                error(ERR_NO_PARAM, f"-F takes comma-separated cell names or glob patterns without blanks, braces, backslashes or a negated set [!...], got <{cell}>!")
            # a pattern that matches the top cell would flatten it away and leave an empty cell to extract
            if glob_match(cell, self.cell):
                error(ERR_NO_PARAM, f"The -F pattern <{cell}> matches the top cell <{self.cell}>: Magic would flatten it away! Use a pattern that matches subcells only.")


# ========================================================================
# netlists and reports
# ========================================================================

def uses_cells_of(netlist: str, library: str) -> bool:
    """True if ``netlist`` names a subcircuit that ``library`` defines."""
    names = {m.group(1).lower() for m in re.finditer(r"^\.subckt[ \t]+([^\s]+)", library, flags=re.M | re.I)}
    netlist = netlist.lower()
    if not names.isdisjoint(re.findall(r"[a-z0-9_]+", netlist)):
        return True
    return any(re.search(rf"(?<![a-z0-9_]){re.escape(name)}(?![a-z0-9_])", netlist) for name in names if re.search(r"[^a-z0-9_]", name))


SPICE_SCALE = {"a": 1e-18, "f": 1e-15, "p": 1e-12, "n": 1e-9, "u": 1e-6, "m": 1e-3, "k": 1e3, "meg": 1e6, "g": 1e9, "t": 1e12}


def spice_value(text: str) -> float | None:
    """The number in ``text`` with its SPICE scale factor."""
    m = re.match(r"([-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?)(meg|[afpnumkgt])?", text.lower())
    return float(m.group(1)) * SPICE_SCALE.get(m.group(2), 1.0) if m else None


def card_model(t: list[str]) -> str:
    """The subcircuit of an X card is its last token without "=", the model of a D card its fourth token."""
    if t[0][0] in "Xx":
        names = [x for x in t[1:] if "=" not in x]
        return names[-1] if names else ""
    if t[0][0] in "Dd" and len(t) > 3:
        return t[3]
    return ""


def read_cards(path: str) -> list[str]:
    """The lines of a SPICE netlist, a continued card as one line.

    Netgen joins a "+" in column 1 to the last card, across comment lines with "*" in column 1 only.
    Any other line in between ends the card, so the copy reads such a netlist as Netgen reads the given one.
    """
    lines: list[str] = []
    card = None
    with open(path, **{**TEXT, "newline": None}) as fh:
        for raw in fh:
            s = raw.rstrip("\r\n")
            if s.startswith("+") and card is not None:
                lines[card] += " " + s[1:].strip()
                continue
            lines.append(s)
            if not s.startswith("*"):
                t = s.lstrip()
                card = len(lines) - 1 if t and t[0] not in "*+" else None
    return lines


def netlist_cells(src: str) -> dict[str, list[tuple[str, str | None]]]:
    """The cards of every subcircuit of the SPICE netlist ``src`` and of the files it includes, each with the cell that it calls, the cell names in lower case.

    The cell is "" for a device and None for a file that is not read. As in Netgen, an included file is a part of the subcircuit that includes it, a subcircuit can be
    defined inside of another one, and only .include is read. A subcircuit that is defined twice has the cards of both.
    Netgen knows no comment behind a card: it reads "X1 A B coil $ real" as a call of real with four nodes. So such a call counts for coil, and also for real if that has four pins.
    """
    cells: dict[str, list[tuple[str, str | None]]] = {}
    stack: list[str] = []
    pins: set[tuple[str, int]] = set()
    with_comment: list[tuple[str, str, str, int]] = []

    def words(t: list[str]) -> tuple[list[str], list[str]]:
        # the words before the parameters without "params:" and a "/", as Netgen reads them, and those of them before a comment
        full = [x.lstrip("/").lower() for x in itertools.takewhile(lambda x: "=" not in x, t)]
        full = [x for x in full if x not in ("", "params:")]
        return full, list(itertools.takewhile(lambda x: x != "$" and x[0] != ";", full))

    def read(path: str, parents: tuple[str, ...]) -> None:
        depth = len(stack)
        for s in read_cards(path):
            t = re.sub(r"[ \t]*=[ \t]*", "=", s).split()            # "name = value" is one token
            what = t[0].lower() if t else "*"
            if what == ".subckt":
                stack.append(t[1].lower() if len(t) > 1 else "")
                cells.setdefault(stack[-1], [])
                pins.update((stack[-1], len(x)) for x in words(t[2:]))
            elif what == ".ends":
                del stack[-1:]
            elif what == ".include" and len(t) > 1:
                name = os.path.normpath(os.path.join(os.path.dirname(path), os.path.expanduser(t[1].strip("\"'"))))
                if not os.path.isfile(name) and "." not in name:
                    name += ".spice"                            # as Netgen does
                try:
                    if name in parents:
                        raise OSError
                    read(name, (*parents, name))
                except OSError:
                    if stack:
                        cells[stack[-1]].append((f"{t[0]} {t[1]}", None))
            elif stack and what in (".inc", ".lib"):
                cells[stack[-1]].append((" ".join(t[:2]), None))
            elif stack and what[0].isalpha():
                full, names = words(t[1:])
                cells[stack[-1]].append((t[0], names[-1] if what[0] == "x" and names else ""))
                if what[0] == "x" and full[-1:] != names[-1:]:
                    with_comment.append((stack[-1], t[0], full[-1], len(full) - 1))
        del stack[depth:]                                       # Netgen closes at the end of a file what the file opened

    src = os.path.abspath(src)
    read(src, (src,))
    for cell, card, call, nodes in with_comment:
        if (call, nodes) in pins:
            cells[cell].append((card, call))
    return cells


def devices_of(name: str, cells: dict[str, list[tuple[str, str | None]]], empty: set[str]) -> list[str]:
    """What the subcircuit ``name`` of netlist_cells() holds that is or may be a device, also in the subcircuits it calls. ``empty`` are the cells that may be empty."""
    found, seen = [], set()

    def look(cell: str, path: tuple[str, ...]) -> None:
        seen.add(cell)
        for card, call in cells[cell]:
            if call is None:
                found.append(f"{card} in {cell}, which is not read")
            elif not call:
                found.append(f"{card} in {cell}")
            elif call in path:
                found.append(f"{card} in {cell}, a call of {call} inside of itself")
            elif not cells.get(call) and call not in empty & cells.keys():
                found.append(f"{card} in {cell}, a call of {call}, which is {'empty' if call in cells else 'not defined'}")
            elif call not in seen:
                look(call, (*path, call))

    look(name, (name,))
    return found


def edit_netlist(src: str, dst: str, black_boxes: list[str], diode_models: list[str]) -> tuple[set[str], int, set[str]]:
    """Write the SPICE netlist ``src`` to ``dst`` with the subcircuits of the -B cells emptied to their port lines and the diodes of the -D models with their longer side as w.

    Names compare without case, as Netgen reads them. A continuation line joins the last card, and a relative .include path becomes absolute,
    so that the copy in the run dir still finds the file (Netgen reads no .lib). Included files are not edited.
    Returns the emptied cells, the number of swapped diodes and the -D models seen, the names in lower case.
    """
    black = {n.lower() for n in black_boxes}
    diodes = {n.lower() for n in diode_models}
    base = os.path.dirname(os.path.abspath(src))

    def absolute_include(s: str) -> str:
        # .include <file>, the file quoted or not
        m = re.match(r"(\s*\.include\s+)([\"']?)([^\"'\s]+)([\"']?)(.*)$", s, flags=re.I)
        if not m or os.path.isabs(m.group(3)):
            return s
        return m.group(1) + m.group(2) + os.path.join(base, m.group(3)) + m.group(4) + m.group(5)

    # a subcircuit can be defined inside of another one, and then the lines behind its .ends belong to the outer one again
    out, stack, swapped, seen = [], [], 0, set()
    emptied = set()
    for s in read_cards(src):
        t = s.split()
        if t and t[0].lower() == ".subckt":
            stack.append(t[1].lower() if len(t) > 1 else "")
            emptied |= black & {stack[-1]}
        elif t and t[0].lower() == ".ends":
            del stack[-1:]
        elif stack and stack[-1] in black:
            continue
        elif t and t[0].lower() == ".include":
            s = absolute_include(s)
        elif t and diodes and card_model(t).lower() in diodes:
            seen.add(card_model(t).lower())
            iw = [i for i, x in enumerate(t) if x.lower().startswith("w=")]
            il = [i for i, x in enumerate(t) if x.lower().startswith("l=")]
            if iw and il:
                w, l = spice_value(t[iw[0]][2:]), spice_value(t[il[0]][2:])
                if w is not None and l is not None and w < l:
                    t[iw[0]], t[il[0]] = "w=" + t[il[0]][2:], "l=" + t[iw[0]][2:]
                    s, swapped = " ".join(t), swapped + 1
        out.append(s)
    write_lines(dst, out)
    return emptied, swapped, seen


def black_box_list(report: str) -> list[str]:
    """The lines of a Netgen report that name the subcircuits it treated as black boxes."""
    found, inside = [], False
    for line in report.split("\n"):
        if not inside:
            inside = line.startswith(BLACK_BOX_LIST)
        elif line.startswith("Final result"):
            inside = False
        if inside and "Circuit (" in line:
            found.append(line)
    return found


# The KLayout decks of these PDKs pair the nets by their connections and compare no port names. The gf180mcu deck has a check, see _klayout_command.
PORTS_BY_CONNECTION = ("sky130", "gf180mcu")

XREF_STATUS = {"1": "Match", "W": "MatchWithWarning", "0": "Mismatch", "X": "NoMatch", "S": "Skipped"}


def unescape(s: str) -> str:
    r"""KLayout escapes \n, \t, \r, \\ and \', and writes every other non-printable byte, each byte of UTF-8 too, as \ooo."""
    def one(c: re.Match) -> str:
        if c.group(1):
            return bytes(int(o, 8) for o in re.findall(r"[0-7]{3}", c.group(1))).decode("utf-8", "replace")
        return {"n": "\n", "t": "\t", "r": "\r"}.get(c.group(2), c.group(2))
    return re.sub(r"((?:\\[0-3][0-7]{2})+)|\\(.)", one, s)


def accepted_mismatch(msg: str, wrapper: bool, joins: list[list[str]]) -> str:
    """Why -J or -W accept the error ``msg`` of a KLayout report, empty if they do not."""
    m = re.match(r"Port mismatch '([^']*)' vs\. '([^']*)'$", msg)
    if not m:
        return ""
    lay, ref = m.group(1).split(","), m.group(2).upper()
    if wrapper:
        # KLayout flattens the design into the wrapper: inner nets and the nets of the wrapper itself (supplies) get no name, pad nets <instance>.<label>
        lay = [re.sub(r"^(\$\d+\.)+", "", n) for n in lay]
        named = [n for n in lay if not re.fullmatch(r"\$I?\d+", n)]
        if not named:
            return "unnamed nets in the wrapper"
        if all(n.upper() == ref for n in named):
            return "pad nets the wrapper names <instance>.<label>, with the label of the netlist"
        lay = named
    for group in joins:
        if {n.upper() for n in lay} == set(group) and ref == group[0]:
            return "nets joined by -J " + ",".join(group)
    return ""


def same_circuit(path: str, top: str, exchange: dict[str, str]) -> bool:
    """True if the cell ``top`` of the netlist in a KLayout report stays the same circuit when its nets are exchanged.

    KLayout can pair the nets of a symmetric circuit in either way. It follows the labels only on nets with one label.
    """
    try:
        import pya
    except ImportError:
        import klayout.db as pya
    lvs = pya.LayoutVsSchematic()
    lvs.read(path)
    netlists = lvs.reference, lvs.reference.dup()
    cells = [next(cell for cell in netlist.each_circuit() if cell.name.lower() == top.lower()) for netlist in netlists]
    one, two = ({net.name: net for net in cell.each_net()} for cell in cells)
    comparer = pya.NetlistComparer()
    for net, other in exchange.items():
        comparer.same_nets(*cells, one[net], two[other], True)
    return comparer.compare(*netlists)


def compare_ports(path: str, top: str, wrapper: bool, joins: list[list[str]]) -> tuple[list[str], list[str]] | None:
    """Compare the labels of the layout with the ports of the netlist, by the nets that a KLayout report (the short format the decks write) pairs in the cell ``top``.

    Returns the mismatches that neither -J nor -W accepts and the ports whose layout net has no label in the top cell, None if the report does not pair the top cell.
    The sections of the report are J for the layout, H for the netlist and Z for the pairs. A net is N(<id> I(<name>)) or N(<id> <id> <status>), and a port P(<id of its net> I(<name>)).
    """
    name = r"('(?:[^'\\]|\\.)*'|[^\s()]+)"

    def plain(word: str) -> str:
        return unescape(word[1:-1]) if word.startswith("'") else word

    joins = [[net.strip().upper() for net in group] for group in joins]
    # the nets that the deck names itself, such as the substrate
    deck_names = set()
    nets: dict[str, dict[str, str]] = {"J": {}, "H": {}}
    ports: dict[str, str] = {}
    pairs: list[tuple[str, str]] = []
    section, inside, paired = "", False, False
    with open(path, encoding="utf-8", errors="replace") as fh:
        for ln in fh:
            if ln[0] != " ":
                section = ln[0]
                inside = False
            elif ln.startswith(" X("):
                m = re.match(rf" X\({name}", ln)
                inside = bool(m) and plain(m.group(1)).lower() == top.lower()
                paired = paired or inside and section == "Z"
            elif section == "J" and (m := re.match(rf" G\(\S+ {name}\)", ln)):
                deck_names.add(plain(m.group(1)))
            elif inside and section in nets and (m := re.match(rf"  N\((\d+) I\({name}\)", ln)):
                nets[section][m.group(1)] = plain(m.group(2))
            elif inside and section == "H" and (m := re.match(rf"  P\((\d+) I\({name}\)", ln)):
                ports[plain(m.group(2)).upper()] = m.group(1)
            elif inside and section == "Z" and (m := re.match(r"   N\((\d+) (\d+) ", ln)):
                pairs.append((m.group(1), m.group(2)))
    if not paired:
        return None
    of_ports = set(ports.values())
    wrong, unnamed = [], []
    # net of each labelled port -> net of the port that its label names
    labelled: dict[str, str] = {}
    for layout_id, netlist_id in pairs:
        net = nets["H"].get(netlist_id, "")
        # a net without a label has a number, and one with a label in a cell below is <instance>.<label>, which only -W looks at
        labels = [label for label in nets["J"].get(layout_id, "").split(",")
                  if label.upper() == net.upper() or label and label not in deck_names and not re.match(r"\$I?\d+$" if wrapper else r"\$", label)]
        named = {ports[label.upper()] for label in labels if label.upper() in ports}
        if netlist_id in of_ports and not labels:
            unnamed.append(net.upper())
            continue
        if netlist_id in of_ports and len(named) == 1:
            labelled[net] = nets["H"].get(*named, "")
        if named != {netlist_id} and (named or netlist_id in of_ports):
            message = f"Port mismatch '{','.join(labels)}' vs. '{net.upper()}'"
            if not accepted_mismatch(message, wrapper, joins):
                wrong.append(message if netlist_id in of_ports else f"Port {','.join(labels)} on the net {net or 'without a name'}")
    if wrong and len(wrong) == sum(one != two for one, two in labelled.items()) and same_circuit(path, top, labelled):
        wrong = []
    return wrong, unnamed


def klayout_xref_verdict(path: str, wrapper: bool, joins: list[list[str]], top: str) -> bool:
    """Verdict of a KLayout report for -J and -W, read from its cross-reference section (the short format the decks write).

    The pair of the top cell has to be there and match, as every other pair, and every error that KLayout records inside a pair (it still counts the pair as matched) has to be a port mismatch that -J or -W accepts.
    The section has to be closed, so that a report cut off while KLayout wrote it does not pass on the pairs it holds. Prints what fails.
    """
    joins = [[net.strip().upper() for net in group] for group in joins]
    bad: list[str] = []
    ok: dict[str, int] = {}
    pairs, circuit, xref, top_pair, closed = 0, None, False, False, False
    with open(path, encoding="utf-8", errors="replace") as fh:
        for ln in fh:
            if ln.startswith("Z("):
                xref = True
            elif xref and ln.rstrip("\r\n") == ")":
                closed = True
            elif xref and re.match(r"\s*M\(E\b", ln):
                e = re.search(r"B\('((?:[^'\\]|\\.)*)'\)", ln)
                msg = unescape(e.group(1)) if e else ln.strip()
                why = accepted_mismatch(msg, wrapper, joins) if e else ""
                if why:
                    ok[why] = ok.get(why, 0) + 1
                else:
                    # one line per entry: a line break with its indentation and every other control character print as a blank
                    msg = "".join(c if c.isprintable() else " " for c in re.sub(r"\s*\n\s*", " ", msg))
                    # no circuit before the first pair or after an unparsed one
                    bad.append(f"{circuit}: {msg}" if circuit else msg)
            elif xref:
                m = re.match(r" X\((\(\)|\S+) (\(\)|\S+) (\S)", ln)
                if m:
                    circuit, pairs = m.group(1), pairs + 1
                    top_pair = top_pair or circuit.strip("'").lower() == top.lower()
                    st = XREF_STATUS.get(m.group(3), m.group(3))
                    if st not in ("Match", "MatchWithWarning"):
                        bad.append(f"{m.group(1)} / {m.group(2)}: {st}")
                elif ln.startswith(" X("):
                    circuit, pairs = None, pairs + 1
                    bad.append(f"unparsed circuit pair {ln.strip()}")
    if not pairs:
        print(f"[ERROR] No circuit pairs found in <{path}>!")
        return False
    if not top_pair:
        bad.append(f"no circuit pair of the top cell {top} in the report")
    if not closed:
        bad.append("the report ends inside its cross-reference section, KLayout did not finish writing it")
    for why, n in sorted(ok.items()):
        print(f"[INFO] KLayout: {n} accepted port mismatches, {why}.")
    if "unnamed nets in the wrapper" in ok:
        print("[WARNING] KLayout: with -W the labels of unnamed nets are not compared, so a missing pad label passes. Run the design cell itself without -W to check the labels.")
    for b in bad[:40]:
        print(f"[INFO] KLayout: not matched: {b}")
    if len(bad) > 40:
        print(f"[INFO] KLayout: and {len(bad) - 40} more, see the report.")
    return not bad


# ========================================================================
# LVS
# ========================================================================

class Lvs:
    """One comparison: its files, the settings and the findings."""

    def __init__(self, settings: Settings, family: str):
        self.set = settings
        self.debug = settings.debug
        self.jobs = Jobs()
        self.family = family
        self.pdk = os.environ["PDK"]
        self.pdk_dir = f"{os.environ['PDK_ROOT']}/{self.pdk}"
        self.layout = settings.layout
        self.top = settings.cell
        self.dir = settings.workdir
        # the cell name verbatim, so that names containing dots are not truncated
        self.base = os.path.basename(self.top.rstrip("/"))
        # holds the Magic+Netgen LVS report, log, layout netlist, and generated extract script
        self.magic_dir = f"{self.dir}/{self.base}.magic.lvs"
        self.magic_report = f"{self.magic_dir}/{self.base}.lvs.out"
        # holds the KLayout LVS report(s) (.lvsdb) and log
        self.klayout_dir = f"{self.dir}/{self.base}.klayout.lvs"
        self.reports: list[str] = []
        # findings of this command that the reports do not show, for the --json result
        self.notes: list[str] = []
        # what is wrong with a black box, which Netgen cannot see
        self.box_errors: list[str] = []
        # the -B cells that are abstract views in the layout netlist, in lower case
        self.abstract: set[str] = set()
        # all -B cells without a device in the layout, also those inside of another one
        self.no_device: set[str] = set()

    def run(self) -> Result:
        """Run the engines, clean means that all of them match."""
        opts = self.set
        os.makedirs(self.dir, exist_ok=True)
        # an old netlist of xschem goes, but not a given netlist that already is this file
        old = f"{self.dir}/{self.base}_magic.spice"
        if os.path.isfile(old) and opts.schematic != old:
            remove(old)

        temp = ""
        clean = True
        try:
            if self.layout.endswith(".gz"):
                temp = f"{self.dir}/{self.base}.lvstmp{'.mag' if self.layout.endswith(MAG_EXT) else '.gds'}"
                self.debug(f"Decompressing <{self.layout}> to <{temp}>.")
                self.layout = decompress(self.layout, temp, ERR_NO_RESULT)
            print(f"[INFO] Running LVS of <{self.layout}> vs <{opts.schematic}>.")
            # both netlists come first, so that a schematic without a netlist stops the run early
            spice = self.spice_netlist() if opts.magic else ""
            cdl = self.cdl_netlist() if opts.klayout else ""
            if opts.magic:
                magic_ok, property_errors = self.magic(spice)
            if opts.klayout:
                klayout_ok = self.klayout(cdl)
        finally:
            if temp:
                remove(temp)

        print("---")
        if opts.magic:
            if magic_ok:
                print("[INFO] Magic+Netgen LVS is OK, schematic/netlist and layout match!")
            else:
                print(f"[INFO] Magic+Netgen LVS errors found! Please check <{self.magic_report}>!")
                if property_errors:
                    print("[INFO] Netgen found property errors: device parameters (W, L, ...) differ between schematic/netlist and layout.")
                clean = False
        if opts.klayout:
            if klayout_ok:
                print("[INFO] KLayout LVS is OK, schematic/netlist and layout match!")
            else:
                print(f"[INFO] KLayout LVS errors found! Please check <{self.klayout_dir}>!")
                clean = False
        return Result(clean, self.top, opts.layout, self.reports, self.notes)

    # netlist of the schematic
    # ------------------------

    def _xschem(self, target: str, cdl: bool) -> str | None:
        """Netlist the xschem schematic to ``target``, for KLayout (``cdl``) or for Netgen. Returns the netlist, None if xschem wrote none."""
        # as Tcl source between double quotes
        folder = re.sub(r'([\[\]\\$"])', r"\\\1", self.dir)
        # local_netlist_dir 0: the TR-1um xschemrc sets it to 1, which makes xschem ignore netlist_dir
        command = (f"set spiceprefix 1; set lvs_netlist {int(cdl)}; set top_is_subckt 1; set lvs_ignore 1; set ev_precision 5; "
                   f'set local_netlist_dir 0; set netlist_dir "{folder}"; xschem set netlist_name {os.path.basename(target)}; xschem netlist')
        self.jobs.run(["xschem", "-s", "-r", "-x", "-q", "--rcfile", f"{self.pdk_dir}/libs.tech/xschem/xschemrc", "--command", command, self.set.schematic])
        if not os.path.isfile(target):
            return None
        with open(target, **TEXT) as fh:
            return fh.read()

    @staticmethod
    def _add_std_cells(netlist: str, library: str, end: str) -> str:
        """Append the netlist of the standard cells before the .end line, if ``netlist`` instantiates any, so that they can be resolved."""
        cells = read_text(library)
        if not cells or not uses_cells_of(netlist, cells):
            return netlist
        lines = [line for line in netlist.removesuffix("\n").split("\n") if not re.search(r"\.end\b", line, flags=re.I | re.A)]
        return "\n".join(lines) + "\n" + cells.removesuffix("\n") + f"\n{end}\n"

    def spice_netlist(self) -> str:
        """The netlist for Netgen: from the schematic, or the given SPICE or Verilog netlist in place."""
        opts = self.set
        if opts.schematic_kind == "verilog":
            return opts.schematic
        if opts.schematic_kind != "xschem":
            print(f"[INFO] Using SPICE/CDL netlist <{opts.schematic}>...")
            return opts.schematic
        print(f"[INFO] Extracting SPICE netlist from schematic <{opts.schematic}>...")
        target = f"{self.dir}/{self.base}_magic.spice"
        netlist = self._xschem(target, cdl=False)
        if netlist is None:
            error(ERR_NO_RESULT, "No schematic netlist produced!")
        library = os.environ["STD_CELL_LIBRARY"]
        netlist = self._add_std_cells(netlist, f"{self.pdk_dir}/libs.ref/{library}/spice/{library}.spice", ".end")
        # xschem may write .save statements
        write_text(target, re.sub(r"^.*\.save.*\n?", "", netlist, flags=re.M))
        return target

    def cdl_netlist(self) -> str:
        """The netlist for KLayout: from the schematic, or the given CDL netlist in place."""
        opts = self.set
        if opts.schematic_kind != "xschem":
            return opts.schematic
        print(f"[INFO] Extracting CDL netlist from schematic <{opts.schematic}>...")
        target = f"{self.dir}/{self.base}_klayout.cdl"
        remove(target)
        netlist = self._xschem(target, cdl=True)
        if netlist is None:
            error(ERR_NO_RESULT, "No KLayout CDL netlist produced!")
        library = os.environ["STD_CELL_LIBRARY"]
        cells = f"{self.pdk_dir}/libs.ref/{library}/cdl/{library}.cdl"
        if self.family == "asap7":
            # asap7 keeps the CDL of every threshold flavor in libs.ref/asap7sc7p5t, one file per flavor
            flavor = "L" if library.endswith("_lvt") else "SL" if library.endswith("_slvt") else "R"
            cells = f"{self.pdk_dir}/libs.ref/asap7sc7p5t/cdl/asap7sc7p5t_28_{flavor}.cdl"
        write_text(target, self._add_std_cells(netlist, cells, ".END"))
        return target

    # Magic+Netgen
    # ------------

    def _extract_script(self, marker: str, netlist: str, abstract: tuple[str, ...] = (), part: str = "", found: str = "") -> list[str]:
        """The Tcl script that extracts the layout netlist, based on snippets from https://github.com/efabless/utilities/tree/main/LVS.

        Of the cells of ``abstract`` only the ``part`` "inside" or "pins" is left (BLACK_BOX_TCL), and the file ``found`` gets what is wrong with them.
        """
        opts = self.set
        verilog = opts.schematic_kind == "verilog"
        script = ["crashbackups stop", "drc off"]
        if self.layout.endswith(".mag"):
            script.append(f"load {self.layout}")
        else:
            # -F: Magic sets the device types of a cell when it reads the cell, so a cell that takes an implant or well from its parent or a neighbour extracts wrong.
            # The flatten below comes after the read and does not help, gds flatglob reads the cell flat into its parents.
            script += tcl_read_gds(self.layout, self.top, marker, opts.flat_cells)
        if abstract:
            # the names compare without case, as Netgen reads the netlist. "units internal" makes the box and label coordinates of the script the same.
            names = " ".join(f"{{{cell.lower()}}}" for cell in abstract)
            # "expand all" reads the .mag files of the first level only, and a cell that is not read is not in the list of cells
            script += ["select top cell", "expand", "units internal", BLACK_BOX_TCL.strip("\n"), f"sak_black_boxes {part} {{{names}}} {{{found}}}", f"load {self.top}"]
        script.append("select top cell")
        # Note 1: The layout is flattened to avoid Magic extracting a device that is nested in a subcircuit of the same name, which breaks Netgen pin matching (e.g. an outer `sg13_<dev>` cell containing an inner `<dev>` subcell that collides with the extracted device `<dev>`).
        # See netgen issue #106: https://github.com/RTimothyEdwards/netgen/issues/106
        # Note 2: This assumes the loaded top cell is named like the -c cell. With a layout whose internal cell name differs, the delete/rename in the script would not match that cell.
        # Note 3: Not in Verilog mode, to preserve hierarchical standard-cell matching: a full flatten would force Netgen to flatten the schematic side too, which is slow on large digital designs and loses subcell error localization.
        # Note 4: -H skips it as well. Netgen then compares cell by cell, which a chip of several hundred thousand devices needs to finish.
        if not verilog and not opts.hier:
            script += tcl_flatten(self.top, self.top)
        script += [f"extract path {self.magic_dir}", "extract no capacitance", "extract no coupling", "extract no resistance", "extract no length"]
        if opts.hier:
            # labels that repeat on separate nets of a cell get unique names, except the ports of the top cell (several pads of one supply), as LibreLane's MAGIC_EXT_UNIQUE does
            script.append("extract unique notopports")
        script.append("extract all")
        if abstract:
            # an error ends the script, so this line is missing if the extraction did not get here
            script.append(f"set fp [open {{{found}}} a]; puts $fp done; close $fp")
        if part == "inside":
            return script + ["quit -noprompt"]
        script.append("ext2spice lvs")
        if opts.hier:
            # the top cell as a .subckt also when it has no ports (a fill wrapper). Otherwise ext2spice writes it as bare top-level statements, and Netgen names it after a cell inside it.
            script.append("ext2spice subcircuit top on")
        if verilog:
            # the standard cells are not instantiated in the (powered) .v file
            script.append("ext2spice subcircuit descend off")
        if abstract:
            script.append("ext2spice blackbox on")
        return script + [f"ext2spice -p {self.magic_dir} -o {netlist}", "quit -noprompt"]

    def _abstract_boxes(self, script: str, marker: str, layout_netlist: str) -> None:
        """Extract the layout again with the -B cells that are missing in the layout netlist as abstract views, if the layout has them.

        Magic leaves out a cell without a device, such as a coil. Cells with a device stay as they are, so a run with such cells only does not change.
        What is wrong with a black box goes to self.box_errors.
        """
        self.no_device = self._cells_without_device() - {self.top.lower()}
        missing = tuple(cell for cell in self.set.black_boxes if cell.lower() in self.no_device)
        if not missing:
            return
        found = f"{self.magic_dir}/ext_{self.base}.blackbox"
        first = f"{layout_netlist}.first"
        os.replace(layout_netlist, first)
        lines = []
        for part in ("inside", "pins"):
            write_lines(script, self._extract_script(marker, layout_netlist, missing, part, found))
            remove_matching(self.magic_dir, "*.ext")
            remove(found)
            self.jobs.run(magic_command(script), cwd=self.magic_dir)
            part_lines = read_text(found).splitlines() if os.path.isfile(found) else []
            if "done" not in part_lines or not os.path.isfile(f"{self.magic_dir}/{self.top}.ext") or (part == "pins" and not os.path.isfile(layout_netlist)):
                error(ERR_NO_RESULT, f"-B: Magic cannot make <{','.join(missing)}> an abstract view!")
            # without a .ext file now, a cell is only used inside of another black box
            part_lines = [line for line in part_lines if line != "done" and os.path.isfile(f"{self.magic_dir}/{line.split()[1]}.ext")]
            boxes = {line.split()[1]: [float(value) for value in line.split()[2:]] for line in part_lines if line.startswith("box ")}
            lines += part_lines + self._box_contacts(set(boxes))
            if part == "inside":
                lines += self._box_overlaps(boxes)
        if not self.debug.on:
            remove(found)
        for line in sorted(set(lines)):
            what, _, text = line.partition(" ")
            cell, _, rest = text.partition(" ")
            if what == "box":
                self.abstract.add(cell.lower())
                print(f"[INFO] -B: <{cell}> has no device in the layout, extracted as abstract view.")
            elif what == "nopins":
                print(f"[WARNING] -B: <{cell}> has no device in the layout and no pins. A black box needs a pin shape with a label at each terminal, in the cell itself.")
            elif what == "twice":
                self.box_errors.append(f"the black box {cell} has the pin {rest} more than once, each terminal needs one pin shape with a name of its own")
            elif what == "tap":
                self.box_errors.append(f"the black box {cell} ties the substrate inside (net {rest}), which needs a pin")
            elif what == "joined":
                self.box_errors.append(f"the pins {rest.replace(' ', ' and ')} of the black box {cell} touch each other")
            elif what == "contact":
                self.box_errors.append(f"a net touches a black box beside its pin shapes: {text}")
            elif what == "overlap":
                self.box_errors.append(f"black boxes touch or overlap, this is not supported, keep a space between them: {text}")
        if self.abstract:
            remove(first)
        else:
            # nothing to compare by pins, so the netlist of the first run stays
            os.replace(first, layout_netlist)

    def _cells_without_device(self) -> set[str]:
        """The -B cells below the top cell that hold no device, also not in the cells inside of them, the names in lower case.

        This comes from the .ext files, one for every cell. The netlist does not tell it: Magic leaves out a cell without a device, but not if it holds an array,
        and a cell that is extracted as one device is in no .subckt either.
        """
        devices, inside = set(), {}
        for ext in glob.glob(f"{glob.escape(self.magic_dir)}/*.ext"):
            cell, text = os.path.basename(ext)[:-4], read_text(ext)
            inside[cell] = {os.path.basename(child.strip('"')) for child in re.findall(r"^use (\S+) ", text, flags=re.M)}
            # "primitive" is a cell that stands for a device, such as the capacitors cap_vpp of sky130A, and "abstract" a LEF view, whose devices are not in the layout
            if re.search(r"^(device|fet) |^(primitive|abstract)$", text, flags=re.M):
                devices.add(cell)
        free, boxes = set(), {cell.lower() for cell in self.set.black_boxes}
        # Magic knows coil and COIL as two cells, only the names of -B compare without case
        for box in [cell for cell in inside if cell.lower() in boxes]:
            cells, todo = {box}, [box]
            while todo:
                new = inside.get(todo.pop(), set()) - cells
                cells |= new
                todo += new
            if cells & devices:
                continue
            if cells - inside.keys():
                error(ERR_NO_RESULT, f"-B: Magic did not extract <{','.join(sorted(cells - inside.keys()))}> inside of <{box}>!")
            # the name goes braced into the Magic Tcl script
            if re.search(r"[{}\\]", box):
                error(ERR_NO_PARAM, f"-B takes no cell without a device whose name has braces or backslashes, got <{box}>!")
            free.add(box.lower())
        return free

    def _box_contacts(self, boxes: set[str]) -> list[str]:
        """What touches the cells ``boxes`` beside their pins, and the pins of them that touch each other, from the .ext files of the last extraction.

        Their "merge" lines hold every contact between a cell and its child cells as <instance>/<node>.
        """
        text = {os.path.basename(ext)[:-4]: read_text(ext) for ext in glob.glob(f"{glob.escape(self.magic_dir)}/*.ext")}
        uses, allowed, found = {}, set(), []
        for cell, ext in text.items():
            uses |= {(cell, use): os.path.basename(child.strip('"')) for child, use in re.findall(r"^use (\S+) ([^\s\[]+)", ext, flags=re.M)}
            if cell in boxes:
                ports = set(re.findall(r'^port "([^"]*)"', ext, flags=re.M))
                found += [f"joined {cell} {a} {b}" for a, b in re.findall(r'^equiv "([^"]*)" "([^"]*)"', ext, flags=re.M) if {a, b} <= ports]
                # Magic adds a substrate node of the type space to every cell
                allowed |= {(cell, node) for node in ports | set(re.findall(r'^(?:node|substrate) "([^"]*)" \S+ \S+ \S+ \S+ space ', ext, flags=re.M))}
        for top, ext in text.items():
            for pair in re.findall(r'^merge "([^"]*)" "([^"]*)"', ext, flags=re.M):
                for name, other in (pair, pair[::-1]):
                    cell, path = top, name.split("/")
                    while len(path) > 1 and cell not in boxes and (cell, path[0].split("[")[0]) in uses:
                        cell = uses[cell, path.pop(0).split("[")[0]]
                    if cell in boxes and (cell, "/".join(path)) not in allowed:
                        found.append(f"contact {name} with {other} in {top}")
        return found

    def _box_overlaps(self, boxes: dict[str, list[float]]) -> list[str]:
        """The pairs of instances of the cells ``boxes`` whose bounding boxes touch or overlap, at any level below the top cell, from the "use" lines of the .ext files."""
        uses = {os.path.basename(ext)[:-4]: re.findall(r"^use (\S+) (\S+)((?: -?\d+){6})", read_text(ext), flags=re.M) for ext in glob.glob(f"{glob.escape(self.magic_dir)}/*.ext")}
        holds: dict[str, bool] = {}
        placed = []

        def with_box(cell: str) -> bool:
            if cell not in holds:
                holds[cell] = cell in boxes or any([with_box(os.path.basename(use[0].strip('"'))) for use in uses.get(cell, [])])
            return holds[cell]

        def place(cell: str, path: str, a: int, b: int, c: int, d: int, e: int, f: int) -> None:
            # a point x, y of the cell is at a*x + b*y + c, d*x + e*y + f in the top cell
            if cell in boxes:
                x1, y1, x2, y2, grid = boxes[cell]
                xs, ys = sorted((a * x1 + b * y1 + c, a * x2 + b * y2 + c)), sorted((d * x1 + e * y1 + f, d * x2 + e * y2 + f))
                placed.append((xs[0] * grid, xs[1] * grid, ys[0] * grid, ys[1] * grid, path))
                return
            for child, name, numbers in uses.get(cell, []):
                child = os.path.basename(child.strip('"'))
                if not with_box(child):
                    continue
                ua, ub, uc, ud, ue, uf = (int(n) for n in numbers.split())
                # an array is name[first:last:pitch][first:last:pitch] for x and y, the pitch in the coordinates of the child
                (x_from, x_to, dx), (y_from, y_to, dy) = [tuple(int(n) for n in m) for m in re.findall(r"\[(-?\d+):(-?\d+):(-?\d+)\]", name)] or [(0, 0, 0), (0, 0, 0)]
                name, _, array = name.partition("[")
                for i in range(abs(x_to - x_from) + 1):
                    for j in range(abs(y_to - y_from) + 1):
                        x, y = ua * i * dx + ub * j * dy + uc, ud * i * dx + ue * j * dy + uf
                        place(child, f"{path}{name}{f'[{i},{j}]' if array else ''}" + ("" if child in boxes else "/"),
                              a * ua + b * ud, a * ub + b * ue, a * x + b * y + c, d * ua + e * ud, d * ub + e * ue, d * x + e * y + f)

        place(self.top, "", 1, 0, 0, 0, 1, 0)
        found, near = [], []
        for box in sorted(placed):
            near = [other for other in near if other[1] >= box[0]]
            found += [f"overlap {other[4]} and {box[4]} at x={box[0]:.3f} y={max(other[2], box[2]):.3f} um" for other in near if other[2] <= box[3] and box[2] <= other[3]]
            near.append(box)
        return found

    def _edit_netlists(self, layout_netlist: str, netlist: str) -> str:
        """-B and -D: edit the layout netlist in place and the netlist into a copy in the run dir, so that the given file stays as it is. Returns the copy."""
        boxes, models = self.set.black_boxes, self.set.diode_models
        copy = f"{self.magic_dir}/{self.base}_netgen.spice"
        names = [name.lower() for name in re.findall(r"^\.subckt[ \t]+(\S+)", read_text(layout_netlist), flags=re.M | re.I)] if boxes else []
        for cell in boxes:
            if names.count(cell.lower()) > 1:
                self.box_errors.append(f"the layout has cells whose names differ from {cell} in upper and lower case only, which Netgen takes for one cell")
        try:
            # only if a black box has no device in the layout
            cells = netlist_cells(netlist) if self.abstract else {}
            lay_boxes, lay_swapped, lay_seen = edit_netlist(layout_netlist, layout_netlist, boxes, models)
            sch_boxes, sch_swapped, sch_seen = edit_netlist(netlist, copy, boxes, models)
        except OSError as exc:
            error(ERR_NO_RESULT, f"-B or -D could not edit the netlists: {exc}!")
        for cell in boxes:
            in_lay, in_sch = cell.lower() in lay_boxes, cell.lower() in sch_boxes
            if not in_lay and not in_sch and cell.lower() in self.no_device:
                print(f"[WARNING] -B: <{cell}> is only inside of another black box of the layout, and no subcircuit of the netlist file.")
                continue
            if not in_lay and not in_sch:
                error(ERR_NO_PARAM, f"-B: <{cell}> is a subcircuit of neither netlist!")
            if not in_lay:
                print(f"[WARNING] -B: <{cell}> is no subcircuit of the layout netlist, so it is emptied in the netlist only.")
            elif cell.lower() in self.abstract and cell.lower() in cells:
                # the devices are missing in the layout, which is no matter of the inside of a black box
                devices = devices_of(cell.lower(), cells, self.no_device)
                if devices:
                    self.box_errors.append(f"the layout has no device in {cell}, but the netlist has {len(devices)}: {'; '.join(devices[:3])}{'; ...' if devices[3:] else ''}")
            if not in_sch:
                print(f"[WARNING] -B: <{cell}> is no subcircuit of the netlist file, so it is emptied in the layout netlist only. -B does not edit included files, a black box from one needs its subcircuit in the netlist file.")
        for model in models:
            if model.lower() not in lay_seen | sch_seen:
                print(f"[WARNING] -D: no diode of the model <{model}> in either netlist.")
        if boxes:
            print(f"[INFO] Netgen compares <{','.join(boxes)}> by their pins only (-B).")
            print("[WARNING] -B: the inside of a black box is not checked, neither its devices nor its wires.")
        if models:
            print(f"[INFO] Diodes of <{','.join(models)}> that get their longer side as w (-D): {lay_swapped} in the layout netlist, {sch_swapped} in the netlist.")
        return copy

    def _netgen_setup(self) -> str:
        """The setup file for Netgen."""
        extra = self.set.netgen_extra
        setup = f"{self.pdk_dir}/libs.tech/netgen/{self.pdk}_setup.tcl"
        # IHP: the xschem symbols write the Monte Carlo switch mm_ok=1 into the SPICE netlist, and the PDK netgen setup compares it as a device property.
        # It does not describe the layout, so netgen gets a setup that sources the PDK setup and then deletes mm_ok from every cell.
        # Workaround until the PDK setup deletes mm_ok for every device whose symbol writes it. IHP-Open-PDK#1327 (sg13g2: poly resistors, MOS, HBTs, MIM), #1412 (sg13cmos5l: poly resistors, MOS) and #1241 (sg13cmos5l: MoM caps) do that. No PR covers the sg13g2 MoM caps, sg13_moscap_* and the npn13G2*_5t HBTs.
        ihp = self.pdk.lower().startswith("ihp-sg13")
        if not ihp and not extra:
            return setup
        lines = ["# Written by sak-lvs.sh: the PDK setup, then the lines below.", f"source {{{setup}}}"]
        setup = f"{self.magic_dir}/netgen_setup_{self.base}.tcl"
        if ihp:
            lines += [f'foreach c [cells list -all -circuit{n}] {{ catch {{property "-circuit{n} $c" delete mm_ok}} }}' for n in (1, 2)]
        if extra:
            # last, so that it can change what the PDK setup set
            lines.append(f"source {{{extra}}}")
        write_lines(setup, lines)
        if ihp:
            print(f"[INFO] Netgen ignores mm_ok (setup <{setup}>).")
        if extra:
            print(f"[INFO] Netgen sources <{extra}> after the PDK setup (-N).")
        return setup

    def magic(self, netlist: str) -> tuple[bool, bool]:
        """Extract the layout with Magic and compare it with Netgen. Returns if it matches, and if there are property errors."""
        opts = self.set
        verilog = opts.schematic_kind == "verilog"
        script = f"{self.magic_dir}/ext_{self.base}.tcl"
        layout_netlist = f"{self.magic_dir}/{self.base}.ext.spc"
        log = f"{self.magic_dir}/{self.base}.lvs.log"
        # GDS only: Magic writes this marker if the GDS top cell is not named like the cell
        marker = f"{self.magic_dir}/ext_{self.base}.cellmismatch"

        new_dir(self.magic_dir)
        write_lines(script, self._extract_script(marker, layout_netlist))
        print(f"[INFO] Extracting netlist from layout <{self.layout}>...")
        self.jobs.run(magic_command(script), cwd=self.magic_dir)
        if not self.debug.on and os.path.isfile(marker):
            remove(script)
        check_top_cell(marker, self.top, ERR_NO_RESULT, "Rename the layout file/cell or use -c so they match, then re-run.")
        if not os.path.isfile(layout_netlist):
            error(ERR_NO_RESULT, "No layout netlist produced!")

        if opts.black_boxes:
            self._abstract_boxes(script, marker, layout_netlist)
        if opts.black_boxes or opts.diode_models:
            netlist = self._edit_netlists(layout_netlist, netlist)
        setup = self._netgen_setup()
        print("[INFO] Run netgen...")
        command = ["netgen", "-batch", "lvs", f"{layout_netlist} {self.top}", f"{netlist} {self.top}", setup, self.magic_report]
        env = dict(os.environ)
        if verilog:
            # Makes the netgen PDK setup (${PDK}_setup.tcl) do GDS/device-level LVS and ignore the physical-only tap/fill cells (present in the layout, absent from the .v netlist).
            # It is read by the netgen setup, not magic. On PDKs whose setup ignores it, it has no effect.
            env["MAGIC_EXT_USE_GDS"] = "1"
        elif opts.black_boxes:
            # declares the emptied subcircuits black boxes, compared by their pins
            command.append("-blackbox")
        self.jobs.run(command, log, stderr=None, env=env)

        # Magic writes its intermediate .ext files into the run dir (via `extract path`)
        remove_matching(self.magic_dir, "*.ext")
        if not self.debug.on:
            remove(script)
        if not os.path.isfile(self.magic_report):
            error(ERR_NO_RESULT, "No netgen LVS report produced!")
        self.reports.append(self.magic_report)
        return self._netgen_verdict(read_text(self.magic_report), read_text(log), log, verilog)

    def _netgen_verdict(self, report: str, log_text: str, log: str, verilog: bool) -> tuple[bool, bool]:
        """The verdict, which only the report gives, since Netgen exits with 0 even on a mismatch."""
        extra = self.set.netgen_extra
        # Netgen writes "Top level cell failed pin matching." and "Subcell(s) failed matching." only in its final result, never with "Circuits match uniquely.", so this line covers them.
        match = has_line(report, r"^Final result: Circuits match uniquely\.$")
        # differing device parameters (W, L, ...) keep that line, so the property errors of the top cell and the subcells are checked separately
        property_errors = has_line(report, r"^(Property errors were found\.|The following cells had property errors:)")
        if property_errors:
            match = False
        # Netgen also compares a cell by its pins when it is empty on one side only, a stub, and then lists it as a black box whose contents were not compared.
        # A cell compared that way on purpose is emptied on both sides with -B, so the list fails the run.
        # Not in Verilog mode, where the Verilog netlist declares the standard cells as empty modules, so that Netgen compares them by their pins on purpose.
        if not verilog and has_line(report, f"^{BLACK_BOX_LIST}"):
            match = False
            stubs = black_box_list(report)
            names = "".join(re.sub(r"^.*Circuit \([0-9]*\): *", " ", line) for line in stubs)
            self.notes.append(f"Netgen compared cells that are empty in one netlist only by their pins:{names}")
            print(f"[INFO] Netgen compared cells that are empty in one netlist only by their pins (see <{self.magic_report}>):")
            for line in stubs:
                print(f"[INFO]  {line}")
            print("[INFO] A cell meant as a black box needs -B and its subcircuit in the netlist file itself, since -B does not edit included files.")
        for text in self.box_errors:
            match = False
            self.notes.append(text)
            print(f"[ERROR] -B: {text}!")
        # Netgen only warns in its log when a setup file has an error, and then compares with what it read up to there
        if extra and "errors reading the setup file" in log_text:
            match = False
            self.notes.append(f"Netgen reports errors in the setup, which sources the -N file {extra}")
            print(f"[ERROR] Netgen reports errors in the setup, which sources the -N file <{extra}> (see <{log}>)!")
        return match, property_errors

    # KLayout
    # -------

    def _klayout_command(self, netlist: str) -> list[str]:
        """The LVS run of the PDK: its deck directly, for the IHP PDKs their run_lvs.py wrapper."""
        decks = f"{os.environ['PDKPATH']}/libs.tech/klayout"
        report = f"{self.klayout_dir}/{self.base}.lvsdb"
        extracted = f"{self.klayout_dir}/{self.base}_extracted.cir"

        def deck(path: str, **switches: str) -> list[str]:
            command = ["klayout", "-b", "-r", f"{decks}/{path}", "-rd", f"input={self.layout}"]
            for name, value in switches.items():
                command += ["-rd", f"{name}={value}"]
            return command

        if self.family == "sky130":
            # The sky130 run_lvs.py wrapper is not used because it resolves its deck as $PDK_ROOT/$PDK/sky130.lvs, which does not exist in this installation.
            # convert_subckts and scale: xschem writes sky130 devices as subcircuit calls with W and L in micrometers, without both switches no device matches.
            return deck("lvs/sky130.lvs", top_cell=self.top, schematic=netlist, report=report, target_netlist=extracted,
                        run_mode="deep", convert_subckts="true", scale="true")
        if self.family == "gf180mcu":
            # The gf180mcu run_lvs.py wrapper is not used because it cannot pass check_ports. The deck turns that check on by
            # default and then requires a labelled layout net for every schematic port. It always names the substrate SUB, so a
            # bulk pin such as VPW of an untapped standard cell can never match. check_ports=false keeps the port handling of
            # Magic+Netgen LVS. The other switches below match what the wrapper would pass.
            # combine=true (run_lvs.py --combine) folds parallel devices into one in both netlists, and series resistors and
            # capacitors across a net that is no pin. The deck defaults to false, and then every finger of a multi-finger MOS
            # (nf > 1) is a device of its own and cannot match the schematic. top_lvl_pins=true makes every labelled net a pin,
            # as check_ports=true does, so a labelled tap of a resistor string is not folded away. The IHP and sky130 decks get
            # both steps from their default simplify, so they need neither switch (in sky130.lvs either switch turns simplify off).
            # The metal stack follows the variant letter of the PDK name (e.g. gf180mcuD -> D), with D as fallback.
            variant = re.sub(r"^.*gf180mcu", "", self.pdk, flags=re.I)[:1].upper()
            metal_top, mim_option, metal_level = {
                "A": ("30K", "A", "3LM"),
                "B": ("11K", "B", "4LM"),
                "C": ("9K", "B", "5LM"),
            }.get(variant, ("11K", "B", "5LM"))
            return deck("tech/lvs/gf180mcu.lvs", topcell=self.top, schematic=netlist, report=report,
                        target_netlist=f"{self.klayout_dir}/{self.base}.cir", run_mode="deep",
                        metal_top=metal_top, mim_option=mim_option, metal_level=metal_level, poly_res="1k", mim_cap="2",
                        spice_net_names="true", spice_comments="false", check_ports="false", combine="true", top_lvl_pins="true")
        if self.family == "asap7":
            # The asap7 deck compares the standard cells inside a design at transistor level, except those whose layout does
            # not reduce to their CDL in KLayout, which it compares as black boxes (KNOWN_MISMATCH in the deck).
            return deck("lvs/asap7.lvs", topcell=self.top, schematic=netlist, report=report, target_netlist=extracted)
        if self.family in IHP:
            # the ihp-sg13g2 and ihp-sg13cmos5l wrappers share the same CLI.
            # --disable_tap_extraction skips ntap1/ptap1 device extraction so taps are not required in the schematic (aligns with Magic+Netgen LVS).
            return [sys.executable, f"{decks}/tech/lvs/run_lvs.py", f"--layout={self.layout}", f"--netlist={netlist}", f"--topcell={self.top}",
                    f"--run_dir={self.klayout_dir}", "--run_mode=deep", "--disable_tap_extraction"]
        if self.family in ("ics55", "nangate45"):
            # digital-only decks written for the image, MOS devices are compared without bulk (see the deck headers)
            boxes = {"blackbox_cells": self.set.klayout_boxes} if self.set.klayout_boxes else {}
            return deck(f"lvs/{self.family}.lvs", topcell=self.top, schematic=netlist, report=report, target_netlist=extracted, run_mode="deep", **boxes)
        # TR-1um: the OpenSUSI deck names the netlist "circuit" and the extracted netlist "extracted". Without them it
        # reads simulation/<cell>.spice and writes <cell>.extracted relative to the working directory.
        return deck("tech/lvs/run.lvs", top_cell=self.top, circuit=netlist, report=report, extracted=extracted, run_mode="deep")

    def klayout(self, netlist: str) -> bool:
        """Compare with KLayout, and return if it matches."""
        opts = self.set
        print("[INFO] Run KLayout LVS...")
        if opts.klayout_boxes:
            print(f"[WARNING] --klayout-black-box: the content of the cells <{opts.klayout_boxes}> is not compared, only the connections of their pins.")
        new_dir(self.klayout_dir)
        log = f"{self.klayout_dir}/{self.base}.klayout.lvs.log"
        self.jobs.run(self._klayout_command(netlist), log)

        reports = files_below(self.klayout_dir, ".lvsdb")
        # no .lvsdb means the run itself failed (a comparison with violations still writes one)
        if not reports:
            error(ERR_NO_RESULT, f"KLayout LVS run failed (no result produced), see <{log}>!")
        self.reports += reports
        if opts.joins or opts.wrapper:
            # the deck fails the comparison on the port mismatches that -J and -W accept, so the verdict comes from the report itself
            match = all([klayout_xref_verdict(report, opts.wrapper, opts.joins, self.top) for report in reports])
        else:
            # the KLayout LVS decks print this exact line on a match (same string the IHP wrapper parses)
            match = count_text("Congratulations! Netlists match", *files_below(self.klayout_dir, "")) > 0
        return match and (self.family not in PORTS_BY_CONNECTION or all([self._same_ports(report) for report in reports]))

    def _same_ports(self, report: str) -> bool:
        """False if KLayout paired a port of the netlist with a layout net that has another label."""
        found = compare_ports(report, self.top, self.set.wrapper, self.set.joins)
        if found is None:
            print(f"[WARNING] KLayout: the port names were not compared, <{report}> does not pair the top cell.")
            return True
        wrong, unnamed = found
        if unnamed:
            print(f"[WARNING] KLayout: ports without a label in the top cell of the layout, their names were not compared: {' '.join(unnamed[:20])}{f' and {len(unnamed) - 20} more' if len(unnamed) > 20 else ''}")
        if wrong:
            self.notes.append(f"KLayout matched the circuit, but the layout has the labels of its ports on other nets: {'; '.join(wrong)}")
            print("[INFO] KLayout: the circuit matches, but not the names of its ports.")
        for message in wrong[:40]:
            print(f"[INFO] KLayout: not matched: {message}")
        if len(wrong) > 40:
            print(f"[INFO] KLayout: and {len(wrong) - 40} more.")
        return not wrong


@os_errors(ERR_NO_RESULT)
def run(args: list[str], _prog: str = "") -> Result:
    """Run LVS and return the result. ``args`` are the arguments of the command without --json, see the usage.

    Raises SakError if there is no result. Messages go to stdout.
    """
    found, rest = parse_options(args, OPTIONS)
    settings = Settings(found)
    settings.files_given()
    pdk_environment(("PDK_ROOT", "PDK", "PDKPATH", "STD_CELL_LIBRARY"), ERR_NO_VAR)
    family = pdk_family(("sky130", "gf180mcu", *IHP, *NO_MAGIC), ERR_PDK_NOT_SUPPORTED, settings.debug)
    settings.find_files(rest)
    settings.check_tools()
    settings.check_engines(family)
    settings.check_options()

    return Lvs(settings, family).run()


def finish(result: Result, as_json: JsonResult | None) -> tuple[int, str]:
    """The end of the command."""
    return finish_check(result, as_json, ERR_NO_RESULT,
                        "CONGRATULATIONS! LVS is OK, schematic/netlist and layout match!",
                        "LVS ERRORS FOUND! Please check the report(s) above!")


def main() -> None:
    """The command."""
    run_command("sak-lvs", USAGE, run, finish, ERR_NO_RESULT, JSON_REASONS)


if __name__ == "__main__":
    main()
