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
       -k, --engine klayout: Run KLayout LVS. A call of a subcircuit that the netlist does not define and the
          deck does not know as a device fails the run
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
          only fails the run unless -B lists it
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

# the X calls that a KLayout deck reads as devices: the deck and its lists of them. The decks of the other PDKs read none.
DECK_DEVICES = {
    "sky130": ("lvs/sky130.lvs", r"^DEVICE_LIST *= *\[(.*?)\]"),
    "asap7": ("lvs/asap7.lvs", r"^(?:DEVICE|JUNCTION)_NAMES *= *\[(.*?)\]"),
    "TR-1um": ("tech/lvs/04_Custom.lvs", r"\[([^]]*)\]\.include\?\(name\)"),
}
# the names that the asap7 deck builds itself
ASAP7_PASSIVES = r"rtfr|rm\d|cmom_m\dm\d"
# X calls without a device in the decks of the IHP PDKs: the taps, which -k does not extract, the bond pad and the parasitic capacitor for simulations
IHP_NO_DEVICE = ("ptap1", "ntap1", "bondpad", "cparasitic")

BLACK_BOX_LIST = "The following subcircuits were treated as black boxes"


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


def edit_netlist(src: str, dst: str, black_boxes: list[str], diode_models: list[str]) -> tuple[set[str], int, set[str]]:
    """Write the SPICE netlist ``src`` to ``dst`` with the subcircuits of the -B cells emptied to their port lines and the diodes of the -D models with their longer side as w.

    Names compare without case, as Netgen reads them. A continuation line joins the last card as Netgen joins it, and a relative .include path becomes absolute,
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

    # Netgen joins a "+" in column 1 to the last card, across comment lines with "*" in column 1 only.
    # Any other line in between ends the card, so the copy reads such a netlist as Netgen reads the given one.
    lines: list[str] = []
    card = None
    with open(src, **{**TEXT, "newline": None}) as fh:
        for raw in fh:
            s = raw.rstrip("\r\n")
            if s.startswith("+") and card is not None:
                lines[card] += " " + s[1:].strip()
                continue
            lines.append(s)
            if not s.startswith("*"):
                t = s.lstrip()
                card = len(lines) - 1 if t and t[0] not in "*+" else None
    out, inside, emptied, swapped, seen = [], False, set(), 0, set()
    for s in lines:
        t = s.split()
        if t and t[0].lower() == ".subckt":
            inside = len(t) > 1 and t[1].lower() in black
            if inside:
                emptied.add(t[1].lower())
        elif t and t[0].lower() == ".ends":
            inside = False
        elif inside:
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


class Subcircuit:
    """A subcircuit of a netlist: the schematic that xschem names in front of it, the subcircuits it calls by their names in lower case, and the symbols that xschem did not find, as (instance, symbol)."""

    def __init__(self, name: str, schematic: str = ""):
        self.name = name
        self.schematic = schematic
        self.calls: dict[str, str] = {}
        self.missing: list[tuple[str, str]] = []
        self.empty = True


def called_subcircuit(card: str, klayout: bool = False) -> str:
    """The subcircuit of an X card, its last word that is no parameter. A value can hold blanks in quotes, in brackets and around its operators, CDL can have a / in front of the name and $ fields behind it.

    With ``klayout`` it is the one that KLayout takes, for which a $ and a ; within a word start no comment and a comma is a word.
    """
    card = re.sub(r"'[^']*'|\"[^\"]*\"|\{[^}]*\}", "0", card)
    inner = 1
    while inner:
        card, inner = re.subn(r"\([^()]*\)", "0", card)
    card = re.sub(r"\s*=\s*", "=", re.split(r"\s;|\sparams:" if klayout else r"\s\$|;|\sparams:", card, flags=re.I)[0])
    comma = "," if klayout else ""
    operand = rf"(?:[-+!]\s*)*[^\s=<>!&|?:^*/%{comma}+-]+"
    operator = r"(?:[<>!=]=|&&|\|\||[-+*%<>?:^]|/(?!\s+[A-Za-z_]))+"
    card = re.sub(rf"[^\s=]+={operand}(?:\s*{operator}\s*{operand})*", "", card)
    words = [word for word in card.split()[1:] if "=" not in word and word not in ("/", "%")]
    return words[-1] if words else ""


def read_subcircuits(netlist: str, klayout: bool = False) -> dict[str, Subcircuit]:
    """The subcircuits of ``netlist`` and of the files it includes, by their names in lower case. What is outside of them has the name "".

    Of several subcircuits with one name the first one counts. Netgen takes it too, for a call in front of them, and KLayout refuses them.
    With ``klayout`` the netlist is read as KLayout reads it, unlike Netgen: with the sections that .lib lines name, and a + line behind a comment belongs to the comment.
    """
    outside = Subcircuit("")
    found = {"": outside}
    files = set()

    def read(path: str, current: Subcircuit, section: str = "") -> None:
        if (os.path.realpath(path), section) in files:
            return
        files.add((os.path.realpath(path), section))
        lines: list[str] = []
        card = 0
        for line in read_text(path).replace("\r\n", "\n").split("\n"):
            # xschem folds a long comment with "*+" and a long card with "+"
            if line.startswith("*+") and lines and lines[-1].startswith("*"):
                lines[-1] += " " + line[2:]
                continue
            if line.lstrip().startswith("+") and lines:
                lines[card] += " " + line.lstrip()[1:]
                continue
            lines.append(line)
            if klayout or not line.startswith("*"):
                card = len(lines) - 1
        schematic = here = ""
        for line in map(str.strip, lines):
            key = line.split()[0].lower() if line else ""
            file = name = ""
            if key in (".include", ".inc", ".lib") and (m := re.match(r"\S+\s+(\"[^\"]+\"|'[^']+'|\S+)\s*((?!\$)[^\s;]*)", line)):
                file, name = (word.strip("\"'") for word in m.groups())
            # ".lib <section>" up to ".endl" is a section, and ".lib <file> <section>" reads it
            if klayout and (key == ".endl" or key == ".lib" and not name):
                here = "" if key == ".endl" else file.lower()
                continue
            if here != section:
                continue
            if line.startswith("*"):
                if m := re.match(r"\*\* sch_path: (.+)", line):
                    schematic = m.group(1)
                elif m := re.match(r"\*\s+(\S+)\s+-\s+(.+?)\s+IS MISSING !!!!", line):
                    current.missing.append((m.group(1), m.group(2)))
            elif key in (".subckt", ".subcircuit"):
                name = (line.split() + [""])[1]
                current = Subcircuit(name, schematic)
                schematic = ""
                found.setdefault(name.lower(), current)
            elif key == ".ends":
                current = outside
            elif key:
                current.empty = False
                if key[0] == "x":
                    name = called_subcircuit(line, klayout)
                    # a $ comment is no comment for KLayout, so the name can be a word of it
                    text = f"{name} (the name that KLayout reads in <{line}>)" if name != called_subcircuit(line) else name
                    current.calls.setdefault(name.lower(), text)
                elif file and (klayout or key != ".lib"):
                    read(os.path.join(os.path.dirname(path), file), current, name.lower() if key == ".lib" else "")

    read(netlist, outside)
    return found


def below(found: dict[str, Subcircuit], top: str) -> list[Subcircuit]:
    """The subcircuit ``top`` and all that it calls, or all of ``found`` if ``top`` is none of them."""
    if top.lower() not in found:
        return list(found.values())
    names = [top.lower()]
    for name in names:
        names += sorted(call for call in found[name].calls if call in found and call not in names)
    return [found[name] for name in names]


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
            if opts.schematic_kind != "verilog":
                for netlist in filter(None, (spice, cdl)):
                    self.check_netlist(netlist)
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

    def check_netlist(self, netlist: str) -> None:
        """Stop if xschem left a part of the circuit out of ``netlist``. It goes on without a symbol or schematic that it does not find, and the rest can match a layout that misses the same part."""
        found = read_subcircuits(netlist)
        cells = below(found, self.top)
        gaps = [f"The symbol <{symbol}> of the instance <{instance}> in <{cell.name or netlist}> was not found." for cell in cells for instance, symbol in cell.missing]
        boxes = {box.lower() for box in self.set.black_boxes}
        empty = [f"The schematic <{cell.schematic}> of <{cell.name}> does not exist, so the subcircuit is empty." for cell in cells
                 if cell.empty and cell.schematic and not os.path.isfile(cell.schematic) and cell.name.lower() not in boxes]
        top = found.get(self.top.lower())
        if top and top.schematic and not os.path.isfile(top.schematic):
            # a netlist from another place, where the schematics can exist
            for text in empty:
                print(f"[WARNING] {text}")
            empty = []
        if gaps + empty:
            # the xschemrc of asap7 and TR-1um does not read the variable
            variable = "XSCHEM_USER_LIBRARY_PATH"
            folders = f" and the folders in {variable}" if variable in read_text(f"{self.pdk_dir}/libs.tech/xschem/xschemrc") else ""
            error(ERR_NO_RESULT, f"xschem left out a part of the circuit in <{netlist}>, so there is no result!", *gaps, *empty,
                  f"xschem searches the current folder{folders}. An instance that is not part of the circuit needs lvs_ignore=true.")

    # Magic+Netgen
    # ------------

    def _extract_script(self, marker: str, netlist: str) -> list[str]:
        """The Tcl script that extracts the layout netlist, based on snippets from https://github.com/efabless/utilities/tree/main/LVS."""
        opts = self.set
        verilog = opts.schematic_kind == "verilog"
        script = ["crashbackups stop", "drc off"]
        if self.layout.endswith(".mag"):
            script.append(f"load {self.layout}")
        else:
            # -F: Magic sets the device types of a cell when it reads the cell, so a cell that takes an implant or well from its parent or a neighbour extracts wrong.
            # The flatten below comes after the read and does not help, gds flatglob reads the cell flat into its parents.
            script += tcl_read_gds(self.layout, self.top, marker, opts.flat_cells)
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
        script += ["extract all", "ext2spice lvs"]
        if opts.hier:
            # the top cell as a .subckt also when it has no ports (a fill wrapper). Otherwise ext2spice writes it as bare top-level statements, and Netgen names it after a cell inside it.
            script.append("ext2spice subcircuit top on")
        if verilog:
            # the standard cells are not instantiated in the (powered) .v file
            script.append("ext2spice subcircuit descend off")
        return script + [f"ext2spice -p {self.magic_dir} -o {netlist}", "quit -noprompt"]

    def _edit_netlists(self, layout_netlist: str, netlist: str) -> str:
        """-B and -D: edit the layout netlist in place and the netlist into a copy in the run dir, so that the given file stays as it is. Returns the copy."""
        boxes, models = self.set.black_boxes, self.set.diode_models
        copy = f"{self.magic_dir}/{self.base}_netgen.spice"
        try:
            lay_boxes, lay_swapped, lay_seen = edit_netlist(layout_netlist, layout_netlist, boxes, models)
            sch_boxes, sch_swapped, sch_seen = edit_netlist(netlist, copy, boxes, models)
        except OSError as exc:
            error(ERR_NO_RESULT, f"-B or -D could not edit the netlists: {exc}!")
        for cell in boxes:
            in_lay, in_sch = cell.lower() in lay_boxes, cell.lower() in sch_boxes
            if not in_lay and not in_sch:
                error(ERR_NO_PARAM, f"-B: <{cell}> is a subcircuit of neither netlist!")
            if not in_lay:
                print(f"[WARNING] -B: <{cell}> is no subcircuit of the layout netlist, so it is emptied in the netlist only.")
            if not in_sch:
                print(f"[WARNING] -B: <{cell}> is no subcircuit of the netlist file, so it is emptied in the layout netlist only. -B does not edit included files, a black box from one needs its subcircuit in the netlist file.")
        for model in models:
            if model.lower() not in lay_seen | sch_seen:
                print(f"[WARNING] -D: no diode of the model <{model}> in either netlist.")
        if boxes:
            print(f"[INFO] Netgen compares <{','.join(boxes)}> by their pins only (-B).")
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
            return deck(f"lvs/{self.family}.lvs", topcell=self.top, schematic=netlist, report=report, target_netlist=extracted, run_mode="deep")
        # TR-1um: the OpenSUSI deck names the netlist "circuit" and the extracted netlist "extracted". Without them it
        # reads simulation/<cell>.spice and writes <cell>.extracted relative to the working directory.
        return deck("tech/lvs/run.lvs", top_cell=self.top, circuit=netlist, report=report, extracted=extracted, run_mode="deep")

    def _deck_devices(self) -> set[str]:
        """The X calls that the KLayout deck reads as devices, or that need none, in lower case."""
        if self.family in IHP:
            return set(IHP_NO_DEVICE)
        if self.family not in DECK_DEVICES:
            return set()
        path, pattern = DECK_DEVICES[self.family]
        path = f"{os.environ['PDKPATH']}/libs.tech/klayout/{path}"
        lists = re.findall(pattern, re.sub(r"#.*", "", read_text(path)), flags=re.M | re.S)
        devices = {name.lower() for names in lists for name in re.findall(r'"([^"]+)"', names)}
        if not devices:
            print(f"[WARNING] No list of devices in the deck <{path}>, so a call of an undefined subcircuit in the netlist gets no message.")
        return devices

    def _all_defined(self, netlist: str) -> bool:
        """False if ``netlist`` calls a subcircuit from the top cell on that it does not define. KLayout drops such a call without a message, unless the deck reads it as a device."""
        devices = self._deck_devices()
        if not devices and self.family in DECK_DEVICES:
            return True
        found = read_subcircuits(netlist, klayout=True)
        calls = {key: name for cell in below(found, self.top) for key, name in cell.calls.items() if key and key not in found and key not in devices}
        if self.family == "asap7":
            calls = {key: name for key, name in calls.items() if not re.fullmatch(ASAP7_PASSIVES, key)}
        if not calls:
            return True
        text = f"The netlist calls subcircuits that it does not define and that are no devices of the KLayout deck, so they were not compared: {' '.join(sorted(calls.values()))}"
        self.notes.append(text)
        print(f"[ERROR] {text}")
        print("[ERROR] A block needs its .subckt in the netlist, and a device that the deck does not read as a subcircuit needs the LVS with Magic and Netgen (-m). "
              "Only an instance that is not part of the circuit, such as a logo, can be left out (lvs_ignore=true in xschem).")
        return False

    def klayout(self, netlist: str) -> bool:
        """Compare with KLayout, and return if it matches."""
        opts = self.set
        print("[INFO] Run KLayout LVS...")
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
        return self._all_defined(netlist) and match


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
