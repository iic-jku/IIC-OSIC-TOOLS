#!/usr/bin/env python3
# ========================================================================
# PEX (Parasitic Extraction) for Open-Source IC Design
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
# The code of the command sak-pex.py (sak-pex.sh), also for import by other Python programs.
# ========================================================================

"""PEX with Magic or the kpex 2.5D engine.

The command is sak-pex.py, or sak-pex.sh as before. In a Python program:

    import sak_pex
    netlist = sak_pex.run(["-m", "3", "-w", "out", "inv.gds"])

run() takes the arguments of the command, returns the result and raises sak_common.SakError if there is none.
"""

import os
import re
import time

from sak_common import (
    ERR_NO_PARAM, IHP, MAG_EXT, TEXT, Debug, Jobs, JsonResult, Option,
    cell_of_layout, check_top_cell, current_dir, decompress, error, find_layout, magic_command, need_tools, option_error, os_errors,
    parse_options, pdk_environment, pdk_family, read_text, remove, remove_matching, result_dir, run_command,
    tcl_flatten, tcl_read_gds, write_lines, write_text)

ERR_GENERAL = 1
ERR_FILE_NOT_FOUND = 2
ERR_WRONG_MODE = 4
ERR_CMD_NOT_FOUND = 5
ERR_PDK_NOT_SUPPORTED = 6
ERR_UNKNOWN_FILE = 7
ERR_NO_VAR = 8

USAGE = """
PEX script using Magic or the kpex 2.5D engine (ICD@JKU)

Usage: {prog} [-d] [-k] [-m <mode>] [-s <mode>] [-n <subcktname>] [-w <workdir>]
       [-c <cthresh>] [-t <threshold>] [-r <minres>] [-y <mindelay>]
       [-S <schematic>] [-R <reduction>] [-g <net>] [-u] <cellname>

       -k, --engine kpex: Use the KPEX 2.5D engine instead of Magic (--engine magic, the default)
       -m, --mode <mode>: Select PEX mode (1 = C-decoupled, 2 = C-coupled [default], 3 = full-RC)
       -s, --subcircuit <0|1>: Subcircuit definition in PEX netlist (1 = include subcircuit definition [default], 0 = no subcircuit)
       -n, --name <subcktname>: Name of PEX subcircuit (default is <cellname>)
       -w, --workdir <workdir>: Use <workdir> to store result files (default current dir)
       -c, --cap-threshold <cthresh>: Magic only: capacitance threshold in fF, smaller capacitors are left out of the netlist (default 0.01 = 10 aF, Magic writes capacitors below 0.001 as 0)
       -t, --res-threshold <threshold>: Magic, full-RC only: extresist threshold in mOhm (default 10000 = 10 Ohm)
       -r, --min-res <minres>: Magic, full-RC only: extresist minres in mOhm (default 1000 = 1 Ohm)
       -y, --min-delay <mindelay>: Magic, full-RC only: extresist mindelay in ps (default 1, 0 = gate by resistance instead of delay)
       -S, --schematic <schematic>: kpex only: schematic netlist (SPICE or CDL) that kpex checks its devices and ports against and takes the port order from (default none)
       -R, --reduce <reduction>: kpex, full-RC only: netlist reduction (none, floating, ticer [default])
       -g, --substrate-net <net>: kpex only: net the substrate port is tied to (default VSS, an empty net keeps the substrate port, a given net that is no port stops the run where the default only warns)
       -u, --keep-unmapped: kpex only: keep a device kpex has no model for, with its LVS class name as model (kpex --unmapped-devices keep, default stop)
       -d, --debug: Enable debug information
       --help: Print this text
       A long option takes its value as --name value or --name=value

       <cellname> may be a cell name or a layout file (.mag, .mag.gz, .gds, .gds.gz), kpex reads GDS only
       NOTE: for a GDS input the top cell must be named like the file (<cellname>)
"""

# a new option gets a long name only, the letters stay for compatibility
OPTIONS = [
    Option("engine", value=True),
    Option(letter="k"),
    Option("mode", "m", True),
    Option("subcircuit", "s", True),
    Option("name", "n", True),
    Option("workdir", "w", True),
    Option("cap-threshold", "c", True),
    Option("res-threshold", "t", True),
    Option("min-res", "r", True),
    Option("min-delay", "y", True),
    Option("schematic", "S", True),
    Option("reduce", "R", True),
    Option("substrate-net", "g", True),
    Option("keep-unmapped", "u"),
    Option("debug", "d"),
]
MAGIC_ONLY = "ctry"
KPEX_ONLY = "SRgu"

MODE_TEXT = {1: "C-decoupled", 2: "C-coupled", 3: "full-RC"}
KPEX_MODE = {1: "C", 2: "CC", 3: "RC"}

# kpex knows these four PDKs by name. Its PEX-LVS puts the substrate on one global net, a port of the netlist unless a tap and a label name it otherwise (e.g. VSS).
KPEX_SUBSTRATE = {"ihp-sg13g2": "sub!", "ihp-sg13cmos5l": "sub!", "sky130A": "sky130_gnd", "gf180mcuD": "SUB"}

# what the Magic log has in front of the device cells that the flatten kept
KEPT_CELLS = "sak-pex: device cells kept: "


class NetlistError(Exception):
    """A netlist that does not hold what the post-processing expects."""


# ========================================================================
# options
# ========================================================================

class Settings:
    """The options, with their defaults."""

    def __init__(self, found: list[tuple[str, str]]):
        self.debug = Debug()
        self.engine = "magic"
        self.workdir = current_dir()
        self.name: str | None = None
        self.mode = 2
        self.subcircuit = 1
        # fF: capacitors below this are left out of the netlist (Magic, all modes)
        self.cthresh = "0.01"
        # full-RC (extresist) defaults, matching Magic's own defaults
        self.threshold = 10000  # mOhm: coarse end-to-end resistance gating extraction
        self.minres = 1000  # mOhm: resistors below this are merged (simplification)
        self.mindelay = 1  # ps: delay-based output gating (0 = gate by resistance)
        self.schematic = ""
        self.reduce = "ticer"
        self.substrate_net: str | None = None
        self.keep_unmapped = False
        self._read(found)

    def _read(self, found: list[tuple[str, str]]) -> None:
        text = {"m": "2", "s": "1", "t": "10000", "r": "1000", "y": "1"}
        for flag, value in found:
            self.debug.option(flag, value, OPTIONS)
            if flag == "--engine":
                if value not in ("magic", "kpex"):
                    option_error(ERR_NO_PARAM, f"Unknown engine <{value}> for --engine (expected magic or kpex)")
                self.engine = value
            elif flag == "k":
                self.engine = "kpex"
            elif flag == "n":
                self.name = value
            elif flag == "w":
                self.workdir = result_dir(value)
            elif flag == "c":
                self.cthresh = value
            elif flag == "S":
                self.schematic = value
            elif flag == "R":
                self.reduce = value
            elif flag == "g":
                self.substrate_net = value
            elif flag == "u":
                self.keep_unmapped = True
            elif flag in text:
                text[flag] = value

        self.mode = integer(text["m"], "Extraction mode must be an integer!")
        if self.mode not in MODE_TEXT:
            error(ERR_WRONG_MODE, "Unknown extraction mode!")
        self.subcircuit = integer(text["s"], "Subcircuit mode must be an integer!")
        if self.subcircuit not in (0, 1):
            error(ERR_WRONG_MODE, "Illegal subcircuit mode!")
        self.threshold = not_negative(text["t"], "threshold")
        self.minres = not_negative(text["r"], "minres")
        self.mindelay = not_negative(text["y"], "mindelay")
        # Magic takes any string here without an error, and a word drops every capacitor
        if not re.fullmatch(r"[0-9]+\.?[0-9]*|\.[0-9]+", self.cthresh):
            error(ERR_WRONG_MODE, "Capacitance threshold must be a non-negative decimal number in fF (e.g. 0.01)!")

        given = [flag for flag, _ in found]
        if self.engine == "kpex" and (wrong := [f for f in given if f in MAGIC_ONLY]):
            error(ERR_WRONG_MODE, f"Flag(s) -{' -'.join(wrong)} apply to the Magic engine only, not to kpex (-k)!")
        if self.engine == "magic" and (wrong := [f for f in given if f in KPEX_ONLY]):
            error(ERR_WRONG_MODE, f"Flag(s) -{' -'.join(wrong)} apply to the kpex engine (-k) only!")
        if self.reduce not in ("none", "floating", "ticer"):
            error(ERR_WRONG_MODE, f"Unknown kpex reduction <{self.reduce}> (expected none, floating or ticer)!")


def integer(text: str, message: str) -> int:
    """The integer in ``text``, or an error with ``message``."""
    if not re.fullmatch(r"\s*[+-]?[0-9]+\s*", text):
        error(ERR_WRONG_MODE, message)
    return int(text)


def not_negative(text: str, name: str) -> int:
    """The value of an extresist parameter."""
    value = integer(text, f"extresist {name} must be an integer!")
    if value < 0:
        error(ERR_WRONG_MODE, f"extresist {name} must be >= 0!")
    return value


# ========================================================================
# netlists
# ========================================================================

def fields(line: str) -> list[str]:
    """The words of a netlist line."""
    return re.findall(r"[^ \t\n]+", line)


def spice_name(cell: str) -> str:
    """The name ext2spice gives the subcircuit of ``cell``, in lower case: an "x" goes in front if it does not start with a letter."""
    name = cell.lower()
    return name if re.match(r"[a-z]", name) else "x" + name


def is_whole(text: str, names: tuple[str, ...]) -> bool:
    """True if a netlist of Magic goes to its end.

    That is the .ends of the cell (one of ``names``), which comes behind the device cells it keeps, or .end if the cell has no ports and so no subcircuit.
    """
    rest, _, end = ("\n" + text.rstrip().lower()).rpartition("\n")
    _, found, last = rest.rpartition("\n.subckt ")
    if end == ".end":
        # not a cut-off .ends
        return not found or "\n.ends" in last
    return end == ".ends" and bool(found) and last.split()[0] in map(spice_name, names)


def netlist_cards(text: str) -> list[tuple[list[str], str]]:
    """The cards of a netlist as (words, text), a card holds its "+" lines. Empty lines are left out."""
    cards: list[list[str]] = []
    for line in text.removesuffix("\n").split("\n"):
        if line.startswith("+") and cards and cards[-1][0]:
            cards[-1].append(line)
        else:
            cards.append([line])
    return [(fields(" ".join([card[0]] + [line[1:] for line in card[1:]])), "\n".join(card)) for card in cards if card[0]]


def drop_unused_ports(text: str, kept: list[str]) -> str:
    """Remove the ports that no element of the subcircuits ``kept`` uses, from their .subckt lines and from every call.

    Magic gives a kept device cell a substrate port that its device line does not use, since the model has no substrate terminal and Magic extracts no capacitance of the cell's shapes to the substrate.
    Without this port no subcircuit port floats. Other lines stay as they are, "+" lines included, and so does a call whose net count differs from the ports.
    """
    names = {spice_name(cell) for cell in kept}
    cards = netlist_cards(text)
    ports: dict[str, list[str]] = {}
    used: dict[str, set[str]] = {}
    cell = ""
    for words, _ in cards:
        first = words[0].lower() if words else ""
        if first == ".subckt" and len(words) > 1 and words[1].lower() in names:
            cell = words[1].lower()
            ports[cell] = [w for w in words[2:] if "=" not in w]
            used.setdefault(cell, set())
        elif first == ".ends":
            cell = ""
        elif cell and words and not first.startswith("*"):
            used[cell].update(words[1:])
    # per cell with an unused port: which of its ports stay
    stay = {c: [p in used[c] for p in ports[c]] for c in ports if not all(p in used[c] for p in ports[c])}

    out = []
    for words, card in cards:
        first = words[0].lower() if words else ""
        if first == ".subckt" and len(words) > 1 and words[1].lower() in stay:
            flags = iter(stay[words[1].lower()])
            out.append(" ".join(words[:2] + [w for w in words[2:] if "=" in w or next(flags)]))
            continue
        if first.startswith("x"):
            # the subcircuit of a call is its last word that is no parameter
            last = max((i for i, w in enumerate(words) if i and "=" not in w), default=0)
            flags = stay.get(words[last].lower()) if last else None
            if flags and len(flags) == last - 1:
                out.append(" ".join(words[:1] + [w for w, keep in zip(words[1:last], flags) if keep] + words[last:]))
                continue
        out.append(card)
    return "".join(card + "\n" for card in out)


def strip_wrapper(text: str, cell: str) -> str:
    """Remove the .subckt line of ``cell``, the "+" lines that continue its port list, and its .ends.

    The subcircuits of the device cells the flatten keeps stay, and a cell without ports has no wrapper.
    """
    top = spice_name(cell)
    out, state = [], "before"
    for line in text.removesuffix("\n").split("\n"):
        words = fields(line.lower())
        if state == "before" and words[:2] == [".subckt", top]:
            state = "ports"
            continue
        if state == "ports":
            if line.startswith("+"):
                continue
            state = "inside"
        if state == "inside" and words[:1] == [".ends"]:
            state = "after"
            continue
        out.append(line)
    if state in ("ports", "inside"):
        raise NetlistError("no .ends")
    return "".join(line + "\n" for line in out)


def finish_kpex_netlist(text: str, header: str, cell: str, name: str, wrapper: bool, sub: str, net: str | None) -> str:
    """The netlist of kpex with the subcircuit ``cell`` renamed to ``name`` or, without ``wrapper``, its .subckt and .ends lines removed.

    The substrate port ``sub`` is tied to the port ``net`` (None: VSS if it is a port, empty: not tied).
    """
    lines = text.splitlines()

    def rename(line: str) -> str:
        """Rename the subcircuit in a .SUBCKT or .ENDS line, keeping the rest of the line as it is."""
        return re.sub(r"^(\s*\S+\s+)" + re.escape(cell) + r"(?=\s|$)", lambda m: m.group(1) + name, line)

    # the ports of the cell, kpex wraps a long port list over "+" lines
    ports = None
    for i, line in enumerate(lines):
        tokens = line.split()
        if len(tokens) > 1 and tokens[0].lower() == ".subckt" and tokens[1] == cell:
            ports = tokens[2:]
            for cont in lines[i + 1:]:
                if not cont.startswith("+"):
                    break
                ports += cont[1:].split()
            break
    if ports is None:
        raise NetlistError(f"The kpex netlist has no subcircuit <{cell}>!")

    given = net is not None
    net = net if given else "VSS"
    tie = sub in ports and net != ""
    if sub in ports and net == "":
        print(f"[INFO] The substrate port <{sub}> is kept (-g with an empty net).")
    if tie and net not in ports:
        if given:
            raise NetlistError(f"Net <{net}> is not a port of <{cell}>, so the substrate port <{sub}> cannot be tied to it (-g)!")
        print(f"[WARNING] Net <{net}> is not a port of <{cell}>, so the substrate port <{sub}> is kept (select a net with -g).")
        tie = False

    out, moved, dropped, in_cell = [], 0, 0, False
    i = 0
    while i < len(lines):
        first = i
        line = lines[i]
        i += 1
        tokens = line.split()
        if tokens and tokens[0].lower() == ".subckt":
            while i < len(lines) and lines[i].startswith("+"):
                tokens += lines[i][1:].split()
                i += 1
            in_cell = len(tokens) > 1 and tokens[1] == cell
            if not in_cell:
                out += lines[first:i]
            elif not wrapper:
                pass
            elif tie:
                out.append(" ".join([tokens[0], name] + [t for t in tokens[2:] if t != sub]))
            else:
                out += [rename(lines[first])] + lines[first + 1:i]
            continue
        if not in_cell:
            out.append(line)
            continue
        if tokens and tokens[0].lower() == ".ends":
            in_cell = False
            if wrapper:
                out.append(rename(line))
            continue
        if not tie or not tokens or line.startswith("*") or sub not in tokens[1:]:
            out.append(line)
            continue
        tokens = [tokens[0]] + [net if t == sub else t for t in tokens[1:]]
        # an R or C with both ends on the tied net does nothing
        if tokens[0][0].lower() in "rc" and tokens[1] == tokens[2]:
            dropped += 1
            continue
        moved += 1
        out.append(" ".join(tokens))

    if tie:
        header += f", substrate port {sub} tied to {net}"
        print(f"[INFO] Tied the substrate port <{sub}> to <{net}>: {moved} element lines moved, "
              f"{dropped} elements between <{sub}> and <{net}> dropped.")
    return header + ")\n" + "\n".join(out) + "\n"


# ========================================================================
# extraction
# ========================================================================

class Pex:
    """One extraction: the cell, its files and the settings."""

    def __init__(self, settings: Settings, layout: str, prog: str):
        self.set = settings
        self.debug = settings.debug
        self.jobs = Jobs()
        self.layout = layout
        self.cell = cell_of_layout(layout)
        # the PEX subcircuit is named like the cell unless -n was given
        self.name = self.cell if settings.name is None else settings.name
        self.dir = settings.workdir
        self.netlist = f"{self.dir}/{self.cell}.pex.spice"
        self.raw_netlist = self.netlist + ".tmp"
        self.log = f"{self.dir}/{self.cell}.pex.log"
        self.header = f"* PEX produced on {time.strftime('%a %b %e %H:%M:%S %Z %Y')} using {prog} with m={settings.mode} and s={settings.subcircuit}"

    def run(self) -> str:
        """Extract the netlist and return its path."""
        os.makedirs(self.dir, exist_ok=True)
        # a netlist of an earlier run must not be mistaken for output of this run, a run that fails in the extraction leaves no netlist
        remove(self.netlist, self.raw_netlist)
        if self.set.engine == "kpex":
            self._start()
            self.kpex()
        else:
            # Magic cannot read a gzipped layout (kpex can).
            # A .mag.gz must keep its cell name (<cell>.mag), so that Magic loads it as this cell. A private temp dir keeps that name without clobbering anything.
            temp_dir = f"{self.dir}/.pextmp_{self.cell}_{os.getpid()}"
            # a .gds.gz is decompressed into the result dir under a cell-specific name, so that runs do not collide
            temp_gds = f"{self.dir}/{self.cell}.pextmp.gds"
            temp = ""
            try:
                if self.layout.endswith(".mag.gz"):
                    temp = temp_dir
                    os.makedirs(temp_dir, exist_ok=True)
                    self.layout = decompress(self.layout, f"{temp_dir}/{self.cell}.mag", ERR_GENERAL)
                elif self.layout.endswith(".gds.gz"):
                    temp = temp_gds
                    self.layout = decompress(self.layout, temp_gds, ERR_GENERAL)
                self._start()
                self.magic()
            finally:
                if temp:
                    remove(temp)
        engine = ", kpex 2.5D" if self.set.engine == "kpex" else ""
        print(f"[INFO] PEX ({MODE_TEXT[self.set.mode]}{engine}) done, the extracted SPICE netlist is <{self.netlist}>.")
        return self.netlist

    def _start(self) -> None:
        if self.layout.endswith(".gds"):
            self.debug("GDS mode is selected.")
        print(f"[INFO] Running PEX of <{self.layout}>.")
        print(f"[INFO] Results are put into <{self.dir}>.")

    def _extract(self, command: list[str]) -> int:
        """Run the extraction tool with its output in the log, with -d also on the terminal."""
        return self.jobs.run_tee(command, self.log) if self.debug.on else self.jobs.run(command, self.log)

    def _write_netlist(self, text: str) -> None:
        """Write the result, and leave none if that fails."""
        try:
            write_text(self.netlist, text)
        except OSError:
            remove(self.netlist, self.raw_netlist)
            raise

    def kpex(self) -> None:
        """Extract the PEX netlist with the kpex 2.5D engine."""
        opts = self.set
        # kpex writes its run directory (LVS, reports, LVSDB cache) here, it is removed after a successful run
        run_dir = f"{self.dir}/.pextmp_kpex_{self.cell}_{os.getpid()}"
        mode = KPEX_MODE[opts.mode]
        # --blackbox y keeps MIM and MOM capacitors as devices with their SPICE models, without it kpex replaces them by their extracted plates
        command = ["kpex", "extract", "--log-level", "info", "--pdk", os.environ["PDK"], "--cell", self.cell, "--layout", self.layout,
                   "--2.5D", "--mode", mode, "--blackbox", "y", "--out-dir", run_dir, "--out-netlist", self.raw_netlist]
        header = f"{self.header} (kpex 2.5D: --mode {mode}"
        if opts.mode == 3:
            command += ["--reduce", opts.reduce]
            header += f" --reduce {opts.reduce}"
        header += " --blackbox y"
        if opts.schematic:
            command += ["--schematic", opts.schematic]
        if opts.keep_unmapped:
            # opt-in: the kept device is written with kpex's LVS class name as model, which the PDK may not simulate
            command += ["--unmapped-devices", "keep"]
            header += " --unmapped-devices keep"
        self.debug(f"Running <{' '.join(command)}>.")
        status = self._extract(command)
        log = read_text(self.log)

        kept = f"Its run directory <{run_dir}> is kept for inspection."
        # kpex exits non-zero also for a failed --check (in full-RC, a device or port mismatch against -S), after it wrote the netlist
        if status != 0:
            if "Could not find cell" in log:
                print(f"[ERROR] The GDS has no cell <{self.cell}>, rename the layout file/cell so they match, then re-run.")
            # kpex's log wraps its message, "no mapping" stands on a line of its own
            if not opts.keep_unmapped and "no mapping" in log:
                print("[ERROR] kpex has no model for a device of the layout, -u keeps it with its LVS class name as model.")
            remove(self.raw_netlist)
            error(ERR_GENERAL, f"kpex stopped with exit code <{status}>, see <{self.log}>!", kept)
        if not os.path.isfile(self.raw_netlist):
            error(ERR_GENERAL, f"No PEX netlist produced, see <{self.log}>!", kept)
        # outside full-RC a failed --check is a warning, which would otherwise stay in the log
        if "The extracted netlist is inconsistent" in log:
            print(f"[WARNING] kpex found the extracted netlist inconsistent with its LVS netlist or the schematic, see <{self.log}>.")
        if opts.keep_unmapped and "Keeping unmapped devices" in log:
            print("[WARNING] kpex kept a device it has no model for under its LVS class name, supply a model for it (see the comment in the netlist).")

        try:
            with open(self.raw_netlist, **TEXT) as fh:
                text = finish_kpex_netlist(fh.read(), header, self.cell, self.name, opts.subcircuit == 1,
                                           KPEX_SUBSTRATE[os.environ["PDK"]], opts.substrate_net)
            write_text(self.netlist, text)
        except (NetlistError, OSError) as exc:
            remove(self.netlist)
            error(ERR_GENERAL, str(exc),
                  f"Post-processing failed, the netlist of kpex stays in <{self.raw_netlist}> and its run directory in <{run_dir}>.")
        remove(self.raw_netlist, run_dir)

    def _magic_script(self, marker: str) -> list[str]:
        """The Tcl script that extracts the netlist."""
        opts = self.set
        script = ["crashbackups stop", "drc off"]
        if self.layout.endswith(".gds"):
            script += tcl_read_gds(self.layout, self.cell, marker)
        else:
            script.append(f"load {self.layout}")
        # The layout is flattened so the PEX netlist is flat, the flat copy gets the PEX subcircuit name. The device cells that stay are the only subcircuits of the netlist.
        # Magic extracts no capacitance from the shapes of a device cell to the substrate, so the netlist has the device but not the capacitance of its plates to the substrate.
        # The kept cells are named in the log, where the error for a Magic crash in -m 3 looks for them.
        script.append("select top cell")
        script += tcl_flatten(self.cell, self.name, KEPT_CELLS)
        script += [f"extract path {self.dir}", "ext2spice lvs"]
        if opts.mode == 3:
            # these settings replace the deprecated `extresist tolerance`, which Magic now ignores with a warning.
            # they default to Magic's own defaults and can be overridden with -t/-r/-y (see usage).
            script += [
                # minimum coarse end-to-end resistance (mOhm) a net must exceed before it is considered for resistance extraction
                f"extresist threshold {opts.threshold}",
                # delay-based (ps) output gating applied after extraction, 0 gates on the recalculated resistance via the threshold instead
                f"extresist mindelay {opts.mindelay}",
                # simplification value (mOhm), resistors below this are merged
                f"extresist minres {opts.minres}",
                "extract do resistance",
                "extract do unique",
                "extract all",
                "ext2spice extresist on",
            ]
        else:
            script += (["extract no coupling"] if opts.mode == 1 else []) + ["extract all"]
        return script + [f"ext2spice cthresh {opts.cthresh}", f"ext2spice -p {self.dir} -o {self.raw_netlist}", "quit -noprompt"]

    def magic(self) -> None:
        """Extract the PEX netlist with Magic."""
        opts = self.set
        script = f"{self.dir}/pex_{self.cell}.tcl"
        # GDS only: Magic writes this marker if the GDS top cell is not named like the file
        marker = f"{self.dir}/pex_{self.cell}.cellmismatch"
        remove(marker)
        write_lines(script, self._magic_script(marker))
        try:
            status = self._extract(magic_command(script))
        finally:
            if not self.debug.on:
                remove(script)

        check_top_cell(marker, self.cell, ERR_GENERAL, "Rename the layout file/cell so they match, then re-run.")
        if not os.path.isfile(self.raw_netlist):
            error(ERR_GENERAL, f"No PEX netlist produced, see <{self.log}>!")
        # Magic does not notice a full disk and exits with 0
        raw = read_text(self.raw_netlist)
        if status != 0 or not is_whole(raw, (self.name, f"{self.cell}_flat")):
            remove(self.raw_netlist)
            error(ERR_GENERAL, f"Magic did not finish the PEX netlist (exit code {status}, or no space left for it), see <{self.log}>!")

        header = f"{self.header} (cthresh={opts.cthresh} fF"
        if opts.mode == 3:
            header += f", extresist threshold={opts.threshold} mOhm, minres={opts.minres} mOhm, mindelay={opts.mindelay} ps"
        text = f"{header})\n{raw}"
        # Defensive cleanup: should the rename in Magic not have taken effect, the flattened cell still appears as "<cell>_flat".
        # Only that exact name goes, since other names may contain "_flat" too (e.g. a port "vout_flat").
        text = text.replace(f"{self.cell}_flat", self.name)

        kept = next((line[len(KEPT_CELLS):] for line in read_text(self.log).split("\n") if line.startswith(KEPT_CELLS)), "")
        if kept:
            text = drop_unused_ports(text, kept.split())
        self._write_netlist(text)
        remove(self.raw_netlist)
        if opts.subcircuit == 0:
            # The in-Magic option for this (ext2spice subcircuits top off) is overridden while hierarchical output is on, and turning the hierarchy off changes the extracted parasitics.
            # Removing the wrapper afterwards keeps the netlist content identical to a -s 1 run.
            try:
                self._write_netlist(strip_wrapper(text, self.name))
            except NetlistError:
                error(ERR_GENERAL, f"-s 0 found the .subckt line of <{self.name}> in <{self.netlist}> but no .ends, the netlist keeps its wrapper.")

        # Magic writes its intermediate files into the result dir (via `extract path`)
        remove_matching(self.dir, "*.ext", *(["*.nodes", "*.sim"] if opts.mode == 3 else []))


@os_errors(ERR_GENERAL)
def run(args: list[str], prog: str = "sak-pex.py") -> str:
    """Extract a netlist and return its path. ``args`` are the arguments of the command, see the usage.

    Raises SakError if there is no netlist. Messages go to stdout.
    """
    found, rest = parse_options(args, OPTIONS)
    settings = Settings(found)
    kpex = settings.engine == "kpex"

    pdk_environment(("PDK_ROOT", "PDK", "PDKPATH"), ERR_NO_VAR)
    pdk_family(("sky130", "gf180mcu", *IHP), ERR_PDK_NOT_SUPPORTED, settings.debug)
    if kpex:
        pdk = os.environ["PDK"]
        if pdk not in KPEX_SUBSTRATE:
            error(ERR_PDK_NOT_SUPPORTED, f"The PDK {pdk} is not supported by kpex (ihp-sg13g2, ihp-sg13cmos5l, sky130A, gf180mcuD)!")
        if settings.substrate_net == KPEX_SUBSTRATE[pdk]:
            error(ERR_WRONG_MODE, f"-g names the substrate port <{KPEX_SUBSTRATE[pdk]}> itself, give a port net, or an empty net to keep the port!")

    layout = find_layout(rest, ERR_UNKNOWN_FILE, ERR_FILE_NOT_FOUND, magic=not kpex)
    if kpex:
        if layout.endswith(MAG_EXT):
            error(ERR_UNKNOWN_FILE, f"kpex reads GDS layouts only (.gds, .gds.gz, .klay.gds), not <{layout}>!")
        if settings.schematic and not os.path.isfile(settings.schematic):
            error(ERR_FILE_NOT_FOUND, f"Schematic netlist <{settings.schematic}> not found!")
    settings.debug(f"Using layout file <{layout}>.")
    need_tools(ERR_CMD_NOT_FOUND, ("kpex", "kpex") if kpex else ("magic", "Magic"))

    return Pex(settings, layout, prog).run()


def finish(_netlist: str, _as_json: JsonResult | None) -> tuple[int, str]:
    """The end of the command."""
    print("[DONE] Bye!")
    return 0, ""


def main() -> None:
    """The command."""
    run_command("sak-pex", USAGE, run, finish, ERR_GENERAL)


if __name__ == "__main__":
    main()
