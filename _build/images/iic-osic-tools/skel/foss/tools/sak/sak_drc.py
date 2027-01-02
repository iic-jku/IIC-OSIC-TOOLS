#!/usr/bin/env python3
# ========================================================================
# DRC (Design Rule Check) for Open-Source IC Design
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
# The code of the command sak-drc.py (sak-drc.sh), also for import by other Python programs.
# ========================================================================

"""DRC with Magic, KLayout, gdscheck and DaVinci.

The command is sak-drc.py, or sak-drc.sh as before. In a Python program:

    import sak_drc
    result = sak_drc.run(["-k", "-w", "out", "inv.gds"])

run() takes the arguments of the command, returns the result and raises sak_common.SakError if there is none.
"""

import glob
import os
import random
import re
import subprocess
import sys

from sak_common import (
    ERR_NO_PARAM, GDS_EXT, IHP, MAG_EXT, NO_MAGIC, Debug, Jobs, JsonResult, Option, Result,
    cell_of_layout, check_top_cell, count_text, current_dir, decompress, error, files_below, find_layout, finish_check, glob_match, has_line,
    log_exit_status, magic_command, need_tools, new_dir, option_error, os_errors, parse_options, pdk_environment, pdk_family, read_text,
    remove, remove_matching, result_dir, run_command, tcl_read_gds, write_lines)

ERR_DRC = 1
ERR_FILE_NOT_FOUND = 2
ERR_CMD_NOT_FOUND = 4
ERR_UNKNOWN_FILE = 5
ERR_PDK_NOT_SUPPORTED = 6
ERR_NO_OUTPUT = 7
ERR_NO_VAR = 8

# the error texts of the --json object, the full message is on stderr
JSON_REASONS = {
    ERR_DRC: "DRC findings",
    ERR_FILE_NOT_FOUND: "layout not found",
    ERR_NO_PARAM: "wrong usage or missing parameter",
    ERR_CMD_NOT_FOUND: "a required tool was not found",
    ERR_UNKNOWN_FILE: "unsupported layout format",
    ERR_PDK_NOT_SUPPORTED: "PDK not supported",
    ERR_NO_OUTPUT: "a DRC run failed or produced no report",
    ERR_NO_VAR: "PDK environment variable not set",
}

USAGE = """
DRC script for Magic, KLayout, gdscheck, and DaVinci (ICD@JKU)

Usage: {prog} [--json] [-d] [-m|-k|-b|-g|-i] [-c] [-l <level>] [--extra-rules] [-R] [-s <suite>|-D <decks>] [-j <n>] [-f <pattern>]... [-p] [-w <workdir>] <cellname>

       -m, --engine magic: Run Magic DRC (default, not for ics55, asap7, nangate45 and TR-1um, which have no Magic technology)
       -k, --engine klayout: Run KLayout DRC
       -b, --engine magic,klayout: Run Magic and KLayout DRC
       -g, --engine gdscheck: Run gdscheck DRC
       -i, --engine davinci: Run DaVinci DRC (ihp-sg13g2 and ihp-sg13cmos5l only)
       -c, --clean: Clean output files before running
       -l, --level <level>: KLayout/gdscheck/DaVinci DRC level: precheck|macro|regular (default: macro), asap7 and nangate45 run all KLayout rules at every level
          precheck: core FEOL and BEOL rules only
          macro: adds off-grid, pin, and zero-area checks, skips chip-level density and antenna, and on ihp-sg13g2 and
          ihp-sg13cmos5l the extra rules, see --extra-rules
          regular: all checks (ics55: without the antenna rules, which are in a deck of their own, see the README of the PDK)
          gdscheck: macro runs the core suite, regular runs main, precheck runs the PDK's precheck suite
          (IHP's includes the density rules) or core on gf180mcu, which has no precheck suite
          DaVinci: like KLayout, but regular leaves out the extra rules of its deck, which it does not compare with KLayout
          (davinci-drc-ihp --maximal runs them)
       --extra-rules: KLayout on ihp-sg13g2 and ihp-sg13cmos5l: Run the extra rules at the level macro too (regular has them)
          They hold basic rules such as the width of an NWell (NW.a), the area of Metal1 (M1.d) and the enclosure of the
          vias by Metal2 and up (M2.c). The README of ihp-sg13g2 calls them not verified, and they take several times longer on large layouts
       -R, --no-recommended: Leave out the recommended rules, which are advisory (e.g. Pad.fR and Pad.d1R of the IHP PDKs)
          KLayout and DaVinci run them on ihp-sg13g2 and ihp-sg13cmos5l at macro and regular, precheck always leaves them out
          -R changes nothing for the other KLayout decks and the gdscheck level suites (gdscheck -s recommended runs them),
          and it does not reach Magic, whose full style checks Pad.aR and Pad.bR of the IHP PDKs
       -s, --suite <suite>: gdscheck suite, overrides the -l mapping (e.g. density or antenna, 'gdscheck list-suites -p $PDK' lists them)
       -D, --decks <decks>: gdscheck rule decks instead of a suite, comma-separated (e.g. activ,gatpoly, 'gdscheck list-decks -p $PDK' lists them)
          the ihp layer decks include their fill and density rules (e.g. AFil.g in activ, M1.j in metal1), which a single cell can fail although it passes macro
       -j, --jobs <n>: Run at most <n> KLayout processes at once (default: 4, or the CPU count if lower)
          without -j the sky130 decks all start at once
          values above 4 only pay off for large layouts (e.g. 8 to 16 for a chip on a server),
          every KLayout process needs about 0.5 GiB RAM plus the layout
          gdscheck runs as one process with <n> threads, without -j with one thread per CPU
          DaVinci runs on <n> CPUs picked at random, so parallel runs can share some, without -j on all of them
       -f, --flatten <pattern>: Flatten the GDS subcells matching <pattern> when Magic reads them (e.g. 'via*'), repeat -f for more patterns
          a pattern that matches the top cell is refused, Magic would check an empty cell, and so is <none>
       -p, --flatten-pdk: Also flatten the subcells the PDK lists for reading its macros into Magic (libs.tech/magic/read_*_gds.tcl)
          e.g. the IO cells and the SRAM of the IHP PDKs, any cell with a matching name is flattened (its errors
          are still reported in its parent), and a listed pattern that matches the top cell is left out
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
    Option(letter="g"),
    Option(letter="i"),
    Option("clean", "c"),
    Option("level", "l", True),
    Option("no-recommended", "R"),
    Option("suite", "s", True),
    Option("decks", "D", True),
    Option("jobs", "j", True),
    Option("flatten", "f", True),
    Option("flatten-pdk", "p"),
    Option("workdir", "w", True),
    Option("debug", "d"),
    Option("extra-rules"),
]
ENGINES = {
    "magic": {"magic"},
    "klayout": {"klayout"},
    "magic,klayout": {"magic", "klayout"},
    "klayout,magic": {"magic", "klayout"},
    "gdscheck": {"gdscheck"},
    "davinci": {"davinci"},
}
ENGINE_LETTERS = {"m": "magic", "k": "klayout", "b": "magic,klayout", "g": "gdscheck", "i": "davinci"}
LEVELS = ("precheck", "macro", "regular")

# the sky130 decks in the order of the evaluation, with their names in the message of a clean and of a failed check
SKY130_DECKS = {
    "feol": ("FEOL DRC", "FEOL DRC"),
    "beol": ("BEOL DRC", "BEOL DRC"),
    "density": ("metal density DRC", "density"),
    "pincheck": ("pin check DRC", "pin"),
    "zeroarea": ("zero-area DRC", "zero-area"),
}


# ========================================================================
# options
# ========================================================================

class Settings:
    """The options, with their defaults."""

    def __init__(self, found: list[tuple[str, str]]):
        self.debug = Debug()
        self.engines = set(ENGINES["magic"])
        self.workdir = current_dir()
        self.clean = False
        self.level = "macro"
        self.recommended = True
        self.extra_rules = False
        self.suite = ""
        self.decks = ""
        self.flatglob: list[str] = []
        self.pdk_flatglob = False
        jobs: str | None = None
        for flag, value in found:
            self.debug.option(flag, value, OPTIONS)
            if flag == "--engine":
                if value not in ENGINES:
                    option_error(ERR_NO_PARAM, f"Unknown engine <{value}> for --engine (expected magic, klayout, magic,klayout, gdscheck or davinci)")
                self.engines = set(ENGINES[value])
            elif flag in ENGINE_LETTERS:
                self.engines = set(ENGINES[ENGINE_LETTERS[flag]])
            elif flag == "--extra-rules":
                self.extra_rules = True
            elif flag == "c":
                self.clean = True
            elif flag == "l":
                self.level = value
            elif flag == "R":
                self.recommended = False
            elif flag == "s":
                self.suite = value
            elif flag == "D":
                self.decks = value
            elif flag == "j":
                jobs = value
            elif flag == "f":
                # one pattern per line
                self.flatglob += [pattern for pattern in value.split("\n") if pattern]
            elif flag == "p":
                self.pdk_flatglob = True
            elif flag == "w":
                self.workdir = result_dir(value)

        if self.level not in LEVELS:
            error(ERR_NO_PARAM, f"Unknown KLayout/gdscheck/DaVinci DRC level <{self.level}> (expected precheck, macro, or regular)!")
        if self.extra_rules and ("klayout" not in self.engines or self.level == "precheck"):
            option_error(ERR_NO_PARAM, "--extra-rules needs KLayout DRC (-k or -b) at the level macro or regular")
        # What more KLayout processes bring, measured on a 32-thread server (layouts from 0.012 mm2 to a 4 mm2 SoC, details in the pull request that added -j):
        # - ihp regular: the 4 parts (main, extra rules, density, antenna) in parallel are 1.2x to 2.8x faster than one after another. Above 4 only one layout gained (a 1.5 mm2 chip, 22 % at -j 8), elsewhere the extra-rules deck sets the time and it cannot be split.
        # - ihp precheck/macro: above 4 the rule deck is split into its tables, one process each. Small and medium cells get up to 4x slower, layouts whose single run takes minutes get 1.4x to 2x faster at -j 8 and another 20 % to 25 % at -j 32.
        # - gf180mcu: one process with <n> threads. 4 threads are 8 % to 14 % faster than 1, 8 threads help at macro only, 32 threads are slower than 4.
        # - sky130: every deck is its own process (2 to 5 by level), the pin check gains nothing from threads.
        # Every KLayout process needs about 0.5 GiB RAM plus the layout: -j 4 took 0.6 GiB to 9 GiB, -j 32 took 17 GiB to 22 GiB. So -j 8 to 16 suits a large chip on a server with RAM to spare, -j 1 a batch of small cells.
        self.jobs_given = jobs is not None
        if jobs is not None and not re.fullmatch(r"[1-9][0-9]*", jobs):
            error(ERR_NO_PARAM, f"-j expects a positive integer (got <{jobs}>)!")
        self.jobs = int(jobs) if jobs is not None else min(4, cpu_count())
        self.debug(f"KLayout DRC runs at most {self.jobs} processes at once.")

    def check_tools(self) -> None:
        """Stop if a tool of the selected engines is missing."""
        if "magic" in self.engines:
            need_tools(ERR_CMD_NOT_FOUND, ("magic", "Magic"))
        if "klayout" in self.engines:
            need_tools(ERR_CMD_NOT_FOUND, ("klayout", "klayout"))
        if "gdscheck" in self.engines:
            need_tools(ERR_CMD_NOT_FOUND, ("gdscheck", "gdscheck"))
            # gdscheck 0.1 exits 0 even on violations, the evaluation needs the exit codes of 0.2.0
            version = output_of("gdscheck", "--version", stderr=None).rstrip("\n")
            if version.startswith("gdscheck 0.1."):
                error(ERR_CMD_NOT_FOUND, f"gdscheck 0.2.0 or newer is needed (found <{version}>)!")
        if "davinci" in self.engines:
            need_tools(ERR_CMD_NOT_FOUND, ("davinci-drc-ihp", "DaVinci (davinci-drc-ihp)"))

    def check_engines(self, family: str, layout: str) -> None:
        """Drop an engine that cannot run with a warning if another one is left, else stop."""
        pdk = os.environ["PDK"]
        if self.extra_rules and pdk not in IHP:
            error(ERR_NO_PARAM, f"--extra-rules is for ihp-sg13g2 and ihp-sg13cmos5l, the KLayout DRC of {pdk} has no such rules!")
        magic_view = layout.endswith(MAG_EXT)
        if "magic" in self.engines and family in NO_MAGIC:
            text = f"Magic DRC is not available for {pdk}"
            if "klayout" not in self.engines:
                error(ERR_PDK_NOT_SUPPORTED, f"{text}, use -k for KLayout DRC!")
            print(f"[WARNING] {text}, running KLayout DRC only.")
            self.engines.remove("magic")
        if "klayout" in self.engines and magic_view:
            if "magic" not in self.engines or self.extra_rules:
                error(ERR_UNKNOWN_FILE, f"KLayout DRC needs a GDS layout (got <{layout}>)!")
            print("[WARNING] KLayout DRC needs a GDS layout, running Magic DRC only.")
            self.engines.remove("klayout")
        if "gdscheck" in self.engines:
            self._check_gdscheck(pdk, layout, magic_view)
        if "davinci" in self.engines:
            if pdk not in IHP:
                error(ERR_PDK_NOT_SUPPORTED, f"DaVinci DRC for {pdk} not yet supported!")
            if magic_view:
                error(ERR_UNKNOWN_FILE, f"DaVinci DRC needs a GDS layout (got <{layout}>)!")

    def _check_gdscheck(self, pdk: str, layout: str, magic_view: bool) -> None:
        """gdscheck has built-in rule decks. It lists the suites and decks of every PDK it supports, which also validates -s and -D for the installed version."""
        suites = first_words("gdscheck", "list-suites", "--process", pdk)
        if not suites:
            error(ERR_PDK_NOT_SUPPORTED, f"gdscheck DRC for {pdk} not yet supported!")
        if magic_view:
            error(ERR_UNKNOWN_FILE, f"gdscheck DRC needs a GDS layout (got <{layout}>)!")
        if self.suite and self.suite not in suites:
            error(ERR_NO_PARAM, f"Unknown gdscheck suite <{self.suite}> for {pdk} (expected one of {', '.join(suites)})!")
        if self.decks:
            if self.suite:
                error(ERR_NO_PARAM, "gdscheck runs either a suite (-s) or rule decks (-D), not both!")
            # a space after a comma or a doubled comma does no harm
            decks = self.decks.replace(",", " ").split()
            known = first_words("gdscheck", "list-decks", "--process", pdk)
            unknown = [deck for deck in decks if deck not in known]
            if unknown:
                error(ERR_NO_PARAM, f"Unknown gdscheck deck <{','.join(unknown)}> for {pdk} (expected one of {', '.join(known)})!")
            self.decks = ",".join(decks)

    def check_flatglob(self, cell: str) -> None:
        """Check the -f patterns and add those of -p.

        Magic's "gds flatglob" paints a matching cell only into the cells that instantiate it, so a pattern that matches the top cell leaves it empty and the DRC reads clean.
        """
        for pattern in self.flatglob:
            if "[!" in pattern:
                error(ERR_NO_PARAM, f"The -f pattern <{pattern}> has a negated set [!...], which Magic reads as a plain list of characters!")
            if pattern.lower() == "none":
                error(ERR_NO_PARAM, f"The -f pattern <{pattern}> would clear the patterns before it, Magic reads <none> as an empty list!")
            if glob_match(pattern, cell):
                error(ERR_NO_PARAM, f"The -f pattern <{pattern}> matches the top cell <{cell}>: Magic would flatten it away and check an empty cell! Use a pattern that matches subcells only.")
        if not self.pdk_flatglob:
            return
        # -p: the gds flatglob lines of the PDK's lists. A pattern that -f would refuse is left out with a warning.
        lists = sorted(p for p in glob.glob(f"{glob.escape(os.environ['PDKPATH'])}/libs.tech/magic/read_*_gds.tcl") if os.path.isfile(p))
        for path in lists:
            name = os.path.basename(path)
            patterns = [p for p in re.findall(r"^[ \t]*gds[ \t]+flatglob[ \t]+\{?([^\s{};]*)", read_text(path), flags=re.M) if p]
            for pattern in patterns:
                if "[!" in pattern or pattern.lower() == "none":
                    print(f"[WARNING] The pattern <{pattern}> of {name} is left out, -f would refuse it.")
                elif glob_match(pattern, cell):
                    print(f"[WARNING] The pattern <{pattern}> of {name} matches the top cell <{cell}> and is left out, Magic would check an empty cell.")
                else:
                    self.debug(f"-p adds the pattern <{pattern}> of {name}.")
                    self.flatglob.append(pattern)
            if not patterns:
                print(f"[WARNING] {name} holds no gds flatglob line that -p can read.")
        if not lists:
            print(f"[WARNING] The PDK {os.environ['PDK']} has no flatglob lists (libs.tech/magic/read_*_gds.tcl), -p flattens nothing.")


def cpu_count() -> int:
    """The CPUs this process may use."""
    return len(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else os.cpu_count() or 1


def output_of(*command: str, stderr: int | None = subprocess.DEVNULL) -> str:
    """The output of a command."""
    return subprocess.run(command, stdout=subprocess.PIPE, stderr=stderr, check=False, encoding="utf-8", errors="replace").stdout


def first_words(*command: str) -> list[str]:
    """The first word of every line a command prints."""
    return [line.split()[0] for line in output_of(*command).splitlines() if line.strip()]


# ========================================================================
# DRC
# ========================================================================

def items(*reports: str) -> int:
    """The violations in KLayout reports: each is one <item>, regardless of its geometry type (edge pair, polygon, edge, ...)."""
    return count_text("<item>", *reports)


class Drc:
    """One check: the cell, its files and the settings."""

    def __init__(self, settings: Settings, family: str, layout: str):
        self.set = settings
        self.debug = settings.debug
        self.jobs = Jobs()
        self.family = family
        self.pdk = os.environ["PDK"]
        self.pdk_path = os.environ["PDKPATH"]
        self.given_layout = layout
        self.layout = layout
        self.cell = cell_of_layout(layout)
        self.dir = settings.workdir
        # every engine has a run dir for its reports and logs, except KLayout on sky130, which writes into the result dir
        self.magic_dir, self.klayout_dir, self.gdscheck_dir, self.davinci_dir = (
            f"{self.dir}/{self.cell}.{engine}.drc" for engine in ("magic", "klayout", "gdscheck", "davinci"))
        self.magic_script = f"{self.magic_dir}/drc_{self.cell}.tcl"
        # GDS only: Magic writes this marker if the GDS top cell is not named like the cell
        self.magic_marker = f"{self.magic_dir}/drc_{self.cell}.cellmismatch"
        # the parts of the KLayout run, which the evaluation goes through
        self.parts: list[str] = []
        # the exit codes of gdscheck and DaVinci
        self.status: dict[str, int] = {}
        self.reports: list[str] = []
        self.clean = True

    def run(self) -> Result:
        """Run the engines at the same time and evaluate their reports."""
        opts = self.set
        os.makedirs(self.dir, exist_ok=True)
        if opts.clean:
            remove_matching(self.dir, "*.magic.*.rpt", "*.magic.*.log", "*.klayout.*.xml", "*.klayout.*.log",
                            "*.magic.drc", "*.klayout.drc", "*.gdscheck.drc", "*.davinci.drc")
        temp = ""
        try:
            # Magic cannot read a gzipped layout, gdscheck and DaVinci do
            if opts.engines & {"magic", "klayout"} and self.layout.endswith(".gz"):
                temp = f"{self.dir}/{self.cell}.drctmp{'.mag' if self.layout.endswith(MAG_EXT) else '.gds'}"
                self.debug(f"Decompressing <{self.layout}> to <{temp}>.")
                self.layout = decompress(self.layout, temp, ERR_NO_OUTPUT)
            print(f"[INFO] Running DRC of <{self.layout}>.")
            print(f"[INFO] Results are put into <{self.dir}>.")
            if not opts.recommended:
                print("[INFO] -R leaves out the recommended rules of the KLayout and DaVinci decks.")
            for engine, start in (("magic", self.start_magic), ("klayout", self.start_klayout),
                                  ("gdscheck", self.start_gdscheck), ("davinci", self.start_davinci)):
                if engine in opts.engines:
                    start()
            self.jobs.wait()
        finally:
            if temp:
                remove(temp)
        print("---")

        if "magic" in opts.engines:
            self.evaluate_magic()
        if "klayout" in opts.engines:
            if self.family == "sky130":
                self.evaluate_sky130()
            else:
                self.evaluate_klayout()
        if "gdscheck" in opts.engines:
            self.evaluate_gdscheck()
        if "davinci" in opts.engines:
            self.evaluate_davinci()
        return Result(self.clean, self.cell, self.given_layout, self.reports, [])

    def _found(self, message: str) -> None:
        """Report violations."""
        print(f"[INFO] {message}")
        self.clean = False

    # Magic
    # -----

    def start_magic(self) -> None:
        """Start Magic DRC in the background."""
        print("[INFO] Launching Magic DRC...")
        if not self.set.recommended:
            print("[WARNING] -R does not reach Magic, which checks the recommended rules of its tech file (e.g. Pad.aR and Pad.bR of the IHP PDKs).")
        new_dir(self.magic_dir)
        script = ["crashbackups stop"]
        if self.layout.endswith(".mag"):
            self.debug("Magic runs DRC on the .mag file.")
            script.append(f"load {self.layout}")
        else:
            self.debug("Magic runs DRC on the .gds file.")
            script += tcl_read_gds(self.layout, self.cell, self.magic_marker, self.set.flatglob)
        rule = "----------------------------------------"
        script += [
            f"set drc_rpt_path {self.magic_dir}/{self.cell}.magic.drc.rpt",
            "set fout [open $drc_rpt_path w]",
            "set oscale [cif scale out]",
            f"set cell_name {self.cell}",
            "select top cell",
            # drc listall why drops a marker outside the box, such as the one beside a too narrow wire on the cell edge: grow the box beyond the DRC halo, the farthest a rule reaches (150 um on the IHP PDKs)
            "box grow c 200um",
            "drc euclidean on",
            "drc style drc(full)",
            "drc check",
            "set drcresult [drc listall why]",
            # drc check only queues the subcells, so the list misses their errors under a top cell without shapes of its own.
            # drc catchup checks them, but took about 10 times as long on the 64x64 SRAM of ihp-sg13g2, so it runs only when the list is empty and there are subcells.
            "if {$drcresult eq {} && [cellname list children $cell_name] ne {}} {",
            "  drc catchup",
            "  set drcresult [drc listall why]",
            "}",
            "set count 0",
            'puts $fout "$cell_name"',
            f'puts $fout "{rule}"',
            "foreach {errtype coordlist} $drcresult {",
            "  puts $fout $errtype",
            f'  puts $fout "{rule}"',
            "  foreach coord $coordlist {",
            "    set bllx [expr {$oscale * [lindex $coord 0]}]",
            "    set blly [expr {$oscale * [lindex $coord 1]}]",
            "    set burx [expr {$oscale * [lindex $coord 2]}]",
            "    set bury [expr {$oscale * [lindex $coord 3]}]",
            '    set coords [format " %.3fum %.3fum %.3fum %.3fum" $bllx $blly $burx $bury]',
            '    puts $fout "$coords"',
            "    set count [expr {$count + 1} ]",
            "  }",
            f'  puts $fout "{rule}"',
            "}",
            r'puts $fout "\[INFO\] COUNT: $count"',
            r'puts $fout "\[INFO\] Should be divided by 3 or 4"',
            'puts $fout ""',
            "close $fout",
            "quit -noprompt",
        ]
        write_lines(self.magic_script, script)
        self.jobs.start(self.jobs.run, magic_command(self.magic_script), f"{self.magic_dir}/{self.cell}.magic.drc.log")

    def evaluate_magic(self) -> None:
        """Read the Magic report."""
        if not self.debug.on:
            remove(self.magic_script)
        check_top_cell(self.magic_marker, self.cell, ERR_NO_OUTPUT, "Rename the layout file/cell so they match, then re-run.")
        report = f"{self.magic_dir}/{self.cell}.magic.drc.rpt"
        if not os.path.isfile(report):
            error(ERR_NO_OUTPUT, f"Magic DRC produced no report, see <{self.magic_dir}/{self.cell}.magic.drc.log>!")
        self.reports.append(report)
        if count_text("COUNT: 0", report):
            print("[INFO] Magic DRC is clean!")
        else:
            self._found(f"Magic DRC errors found! Check <{report}>!")

    # KLayout
    # -------

    def _klayout(self, log: str, deck: str, *switches: str) -> None:
        """Run a KLayout deck of the PDK in batch mode, the log ends with the exit status."""
        command = ["klayout", "-b"]
        for switch in (f"input={self.layout}", *switches):
            command += ["-rd", switch]
        log_exit_status(log, self.jobs.run([*command, "-r", f"{self.pdk_path}/libs.tech/klayout/{deck}"], log))

    def start_klayout(self) -> None:
        """Start KLayout DRC in the background."""
        opts = self.set
        print("[INFO] Launching KLayout DRC...")
        # remove old result files so they only reflect this run
        remove_matching(self.dir, f"{glob.escape(self.cell)}.klayout.*.xml")
        if self.family == "sky130":
            self._start_sky130()
            return
        new_dir(self.klayout_dir)
        if self.family in IHP:
            self._start_ihp()
            return

        report = f"report={self.klayout_dir}/{self.cell}.lyrdb"
        topcell = f"topcell={self.cell}"
        threads = f"threads={opts.jobs}"
        if self.family == "gf180mcu":
            # The gf180mcu.drc framework deck. The scope is selected with decks=<comma-separated tags>, a leading '-' excludes a tag.
            # Dummy COMP is chip fill like density: DCF.1a fires on any block over 40 um without COMP.
            # variant=$PDK selects the matching gf180mcu stack preset (metal_top/metal_level/mim_option).
            decks = {
                "precheck": "all,-offgrid,-density,-dummy_comp,-antenna",
                "macro": "all,-density,-dummy_comp,-antenna",
                "regular": "all",
            }[opts.level]
            self.parts = ["gf180"]
            run = ("tech/drc/gf180mcu.drc", report, topcell, f"variant={self.pdk}", "run_mode=deep", threads, f"decks={decks}")
        elif self.family == "asap7":
            # The ASAP7_for_KLayout deck has no rule selection, so every level runs all rules.
            self.parts = ["asap7"]
            run = ("drc/asap7.lydrc", report, topcell, threads)
        elif self.family == "nangate45":
            # deck written for the image from the FreePDK45 rules, without rule groups, so every level runs all rules
            self.parts = ["nangate45"]
            run = ("drc/nangate45.drc", topcell, report, threads)
        elif self.family == "ics55":
            # ics55.drc of icsprout55-openpdk, translated from the vendor Calibre deck (not foundry sign-off).
            # precheck and macro skip the chip-level density, chip-edge and seal-ring rules.
            # jobs=<n> splits the rules over <n> processes. Threads alone gain nothing, the deck has many short rules.
            self.parts = ["ics55"]
            run = ("drc/ics55.drc", topcell, report, threads, f"jobs={opts.jobs}", *(() if opts.level == "regular" else ("DENSITY_RULES=NO", "CHIPEDGE_CHECK=NO", "chip_level=off")))
        else:
            # TR-1um: the drawing-layer deck of OpenSUSI. It has no rule groups, so every level runs all rules.
            self.parts = ["tr1um"]
            run = ("tech/drc/run.drc", f"top_cell={self.cell}", report)
        self.jobs.start(self._klayout, f"{self.klayout_dir}/{self.cell}.drc.log", *run)

    def _start_sky130(self) -> None:
        """Start the sky130 decks, each is its own KLayout process.

        precheck: core rules only. macro: adds off-grid, pin, and zero-area, skips chip-level density. regular: all checks.
        """
        # listed longest first (on sky130_sram_1kbyte: BEOL 34 s, FEOL 25 s, pin check 11 s, density 5 s, zero-area 2.5 s)
        self.parts = {
            "precheck": ["beol", "feol"],
            "macro": ["beol", "feol", "pincheck", "zeroarea"],
            "regular": ["beol", "feol", "pincheck", "density", "zeroarea"],
        }[self.set.level]
        # without -j all decks start at once, on a small cell most of each deck is the 2.5 s KLayout start
        lanes = len(self.parts)
        if self.set.jobs_given:
            lanes = min(lanes, self.set.jobs)
        self.jobs.lanes(lanes, self._sky130_deck, self.parts)

    def _sky130_file(self, deck: str, ext: str) -> str:
        return f"{self.dir}/{self.cell}.klayout.drc.{deck}.{ext}"

    def _sky130_deck(self, deck: str) -> None:
        """Run one sky130 deck."""
        # off-grid is folded into the FEOL pass (on for macro/regular, off for precheck)
        offgrid = "false" if self.set.level == "precheck" else "true"
        path, *switches = {
            "feol": (f"{self.pdk}_mr.drc", "feol=true", "beol=false", f"offgrid={offgrid}"),
            "beol": (f"{self.pdk}_mr.drc", "feol=false", "beol=true", "offgrid=false"),
            # chip-level fill check
            "density": ("met_min_ca_density.lydrc",),
            # pin/label check, more threads bring no gain here
            "pincheck": ("pin_label_purposes_overlapping_drawing.rb.drc", "threads=1", "flat_mode=true"),
            # zero-area geometry
            "zeroarea": ("zeroarea.rb.drc",),
        }[deck]
        self._klayout(self._sky130_file(deck, "log"), f"drc/{path}", f"report={self._sky130_file(deck, 'xml')}", *switches)

    def _start_ihp(self) -> None:
        """Start the run_drc.py wrapper, which ihp-sg13g2 and ihp-sg13cmos5l share.

        precheck: minimal foundry precheck rule set, drops density, off-grid, angle, extra, and recommended rules.
        macro: skips chip-level density and the extra rules, which --extra-rules adds as a part of their own. regular: all checks plus antenna.
        """
        if self.set.level == "regular" and self.set.jobs <= 4 and os.path.isfile(f"{self.pdk_path}/libs.tech/klayout/{self._ihp_maximal()}"):
            # regular runs four decks, which run_drc.py --mp=1 runs one after another. As separate parts they run in up to 4 lanes, main and the extra rules (the long ones) in different lanes.
            self.parts = ["main", "maximal", "density", "antenna"]
        else:
            self.parts = ["all"]
            if self.set.extra_rules and self.set.level == "macro":
                self.parts.append("maximal")
        self.jobs.lanes(self.set.jobs, self._ihp_part, self.parts)

    def _ihp_maximal(self) -> str:
        """The extra-rules deck of this PDK (sg13g2_maximal.drc, sg13cmos5l_maximal.drc), below the KLayout folder."""
        return f"tech/drc/rule_decks/{self.pdk.removeprefix('ihp-')}_maximal.drc"

    def _part_dir(self, part: str) -> str:
        """The parts of the extended ihp run except main write into a subfolder named after them."""
        return f"{self.klayout_dir}/{part}" if part in ("maximal", "density", "antenna") else self.klayout_dir

    def _ihp_part(self, part: str) -> None:
        """Run one ihp part.

        maximal runs the extra-rules deck directly with the switches run_drc.py would pass, because run_drc.py can only run it after main. The others go through run_drc.py.
        """
        opts = self.set
        folder = self._part_dir(part)
        os.makedirs(folder, exist_ok=True)
        log = f"{folder}/{self.cell}.drc.log"
        # precheck leaves out the recommended rules by itself
        no_recommended = not opts.recommended and opts.level != "precheck"
        if part == "maximal":
            self._klayout(log, self._ihp_maximal(), f"topcell={self.cell}", f"report={folder}/{self.cell}.maximal.lyrdb", f"log={folder}/{self.cell}.maximal.log",
                          "threads=1", "run_mode=deep", f"no_recommended={str(no_recommended).lower()}", "no_offgrid=false")
            return
        if part == "all":
            flags = {
                "precheck": ["--precheck_drc", "--no_density", "--no_offgrid", "--no_angle", "--disable_extra_rules", "--no_recommended"],
                "macro": ["--no_density", "--disable_extra_rules"],
                "regular": ["--antenna"],
            }[opts.level]
            # --mp > 1 starts one KLayout process per rule table (37 in ihp-sg13g2), each reading the layout and deriving its layers again. That only pays off for large layouts, so it is used above -j 4 only. --density_thr reaches every process as its thread count.
            # the extra rules next to it take one of them
            jobs = max(1, opts.jobs - len(self.parts) + 1)
            processes, threads = (jobs, 1) if opts.jobs > 4 else (1, jobs)
        else:
            flags = {"main": ["--disable_extra_rules", "--no_density"], "density": ["--density_only"], "antenna": ["--antenna_only"]}[part]
            processes, threads = 1, 1
        flags += [f"--mp={processes}", f"--density_thr={threads}"]
        if no_recommended:
            flags.append("--no_recommended")
        self.jobs.run([sys.executable, f"{self.pdk_path}/libs.tech/klayout/tech/drc/run_drc.py",
                       f"--path={self.layout}", f"--topcell={self.cell}", f"--run_dir={folder}", *flags], log)

    def evaluate_sky130(self) -> None:
        """Read the report of every sky130 deck."""
        # A deck that crashed may still have left a report. KLayout logs an uncaught error as "ERROR: ...", and every log ends with the KLayout exit status.
        # The pin check exits 2 to 127 when it finds something (1 is its internal error, 128 and up a signal). The zero-area deck exits with its finding count modulo 256, so its status cannot tell a crash. The other decks exit 0.
        for deck in self.parts:
            log = self._sky130_file(deck, "log")
            text = read_text(log)
            m = re.search(r"^\[INFO\] KLayout exit status: ([0-9]+)\n?\Z", text, flags=re.M)
            status = int(m.group(1)) if m else -1
            good = {"pincheck": status == 0 or 2 <= status < 128, "zeroarea": True}.get(deck, status == 0)
            if status < 0 or not good or has_line(text, "^ERROR: "):
                error(ERR_NO_OUTPUT, f"KLayout {deck} DRC failed, see <{log}>!")
        self.reports += [self._sky130_file(deck, "xml") for deck in self.parts]
        for deck, (clean_name, error_name) in SKY130_DECKS.items():
            if deck not in self.parts:
                continue
            report = self._sky130_file(deck, "xml")
            if not os.path.isfile(report):
                error(ERR_NO_OUTPUT, f"KLayout DRC produced no report, see the matching .log in <{self.dir}>!")
            count = items(report)
            if count:
                self._found(f"KLayout {count} {error_name} errors found! Check <{report}>!")
            else:
                print(f"[INFO] KLayout {clean_name} is clean!")

    def _part_failed(self, part: str, folder: str, log: str) -> bool:
        """True if a part of the run gave no valid result.

        run_drc.py exits 1 for violations and for a crash alike, so the log decides. A crashed deck leaves a Python traceback in its log, a crashed table job of --mp > 1 leaves "generated an exception".
        Without IHP-Open-PDK#1411 (fixes #1056) run_drc.py judges the remaining reports alone and passes if they are clean, with it run_drc.py exits 1 and leaves the partial reports unmerged.
        """
        # a DRC run with violations still writes a report
        if not glob.glob(f"{glob.escape(folder)}/*.lyrdb"):
            return True
        text = read_text(log)
        if part in ("gf180", "maximal", "ics55", "asap7", "nangate45"):
            return not text.rstrip("\n").endswith("exit status: 0")
        if part == "tr1um":
            # the TR-1um deck exits 1 for violations and for an error alike, but prints its verdict only after all rules ran
            return not has_line(text, "^DRC (PASSED|FAILED):") or has_line(text, "^ERROR:")
        return "Traceback" in text or "generated an exception" in text

    def evaluate_klayout(self) -> None:
        """Read the .lyrdb reports of the KLayout run."""
        for part in self.parts:
            folder = self._part_dir(part)
            log = f"{folder}/{self.cell}.drc.log"
            if self._part_failed(part, folder, log):
                error(ERR_NO_OUTPUT, f"KLayout DRC run failed (part <{part}>), see <{log}>!")
        reports = files_below(self.klayout_dir, ".lyrdb")
        self.reports += reports
        count = items(*reports)
        if count:
            self._found(f"KLayout {count} DRC errors found! Check <{self.klayout_dir}>!")
        else:
            print("[INFO] KLayout DRC is clean!")
            if self.pdk in IHP and self.set.level == "macro" and not self.set.extra_rules:
                print("[INFO] The level macro does not check the density, the antennas and the extra rules (e.g. NW.a, M1.d and M2.c), --extra-rules adds the last ones.")

    # gdscheck
    # --------

    def _start_tool(self, engine: str, command: list[str], folder: str) -> None:
        """Run a tool in the background and keep its exit code, which holds its verdict."""
        def work() -> None:
            self.status[engine] = self.jobs.run(command, f"{folder}/{self.cell}.drc.log")

        self.jobs.start(work)

    def start_gdscheck(self) -> None:
        """Start gdscheck DRC, a standalone engine with built-in rule decks, in the background."""
        opts = self.set
        print("[INFO] Launching gdscheck DRC...")
        if opts.decks:
            select, rules = "deck", opts.decks
        elif opts.suite:
            select, rules = "suite", opts.suite
        else:
            # precheck: the PDK's precheck suite. IHP's is the published open-source subset and includes the density/fill rules unlike the KLayout precheck level, sky130A's matches that level. gf180mcu has none, so it runs core like macro.
            # macro: core suite, all geometric rules minus density/fill and antenna
            # regular: main suite, every per-layer deck including density and antenna
            # none of them holds the recommended rules, gdscheck keeps those in the suite recommended, so -R changes nothing here
            precheck = "core" if self.family == "gf180mcu" else "precheck"
            select, rules = "suite", {"precheck": precheck, "macro": "core", "regular": "main"}[opts.level]
        self.debug(f"Using gdscheck {select} <{rules}>.")
        new_dir(self.gdscheck_dir)
        # gdscheck is one process, its memory hardly grows with threads and it gains up to every CPU (ihp-sg13g2 AMS template chip, core suite: 375 s with 1 thread, 184 s with 4, 99 s with 14, 3.6 to 4.0 GiB each), so without -j it takes one thread per CPU
        # --threads 0 lets gdscheck count the CPUs itself, which honors a CPU quota (docker --cpus) that nproc ignores: under --cpus 4 on 14 CPUs, 14 threads took 309 s and 4 threads 146 s
        threads = opts.jobs if opts.jobs_given else 0
        self.debug(f"gdscheck runs with {threads} threads (0: one per available CPU).")
        # net extraction is lazy and runs only for net-aware rules (antenna ratios, different-net spacings), so --no-connectivity would only skip those
        self._start_tool("gdscheck", ["gdscheck", "run", "--input", self.layout, "--process", self.pdk, f"--{select}", rules, "--topcell", self.cell,
                                      "--report", f"{self.gdscheck_dir}/{self.cell}.lyrdb", "--threads", str(threads)], self.gdscheck_dir)

    def evaluate_gdscheck(self) -> None:
        """Read the exit code and the report of gdscheck.

        gdscheck (0.2.0 and newer) exits 0 clean, 2 on violations, 3 if rules went unchecked for lack of memory, and 1 if the run failed (e.g. topcell not found).
        The report also lists the violations the PDK waives in qualified cells (IHP SRAM, gf180mcu IO), so it gives the counts but not the verdict.
        """
        report = f"{self.gdscheck_dir}/{self.cell}.lyrdb"
        log = f"{self.gdscheck_dir}/{self.cell}.drc.log"
        status = self.status["gdscheck"]
        if not os.path.isfile(report):
            error(ERR_NO_OUTPUT, f"gdscheck DRC run failed (no report produced), see <{log}>!")
        self.reports.append(report)
        waived = count_text("<tags>waived</tags>", report)
        if status == 0:
            print("[INFO] gdscheck DRC is clean!")
            if waived:
                print(f"[INFO] gdscheck reports {waived} waived violations in <{report}>.")
        elif status == 2:
            self._found(f"gdscheck {items(report) - waived} DRC errors found! Check <{report}>!")
        elif status == 3:
            error(ERR_NO_OUTPUT, f"gdscheck DRC is incomplete, rules were not checked for lack of memory, see <{log}>!")
        else:
            error(ERR_NO_OUTPUT, f"gdscheck DRC run failed (exit code {status}), see <{log}>!")

    # DaVinci
    # -------

    def start_davinci(self) -> None:
        """Start DaVinci DRC in the background, with the same rule groups as the KLayout levels of the ihp PDKs."""
        opts = self.set
        print("[INFO] Launching DaVinci DRC...")
        # precheck: minimal foundry precheck rule set, drops density, off-grid, angle, and recommended rules like the KLayout level, so the deck warns that its minimum run is incomplete
        # macro: skips chip-level density
        # regular: all checks plus antenna, without the extra rules of the deck (--maximal): it does not compare them with KLayout, and they flag layouts KLayout passes, e.g. Cnt.b1 at the corners of single-row contact rings
        flags = {
            "precheck": ["--minimum_drc", "--no_density", "--no_recommended"],
            "macro": ["--no_density"],
            "regular": ["--antenna"],
        }[opts.level]
        if not opts.recommended and opts.level != "precheck":
            flags.append("--no_recommended")
        new_dir(self.davinci_dir)
        process = self.pdk.removeprefix("ihp-")
        command = ["davinci-drc-ihp", f"--process={process}"]
        # the rule values of the installed PDK, which its KLayout deck uses as well. Without the file the deck takes its own copy.
        values = f"{self.pdk_path}/libs.tech/klayout/python/{process}_pycell_lib/{process}_tech_mod.json"
        if os.path.isfile(values):
            command.append(f"--drc_json={values}")
        # --device=cpu: the reports are the same on a GPU, but only the CPU is tested in this image
        command += [f"--path={self.layout}", f"--topcell={self.cell}", f"--run_dir={self.davinci_dir}", "--device=cpu", *flags]
        # the deck plans its processes and threads from the CPUs it may use and ignores --max_threads, so -j limits those CPUs. They are picked at random, so parallel runs share fewer of them, but they can still overlap.
        cpus = sorted(os.sched_getaffinity(0))
        if opts.jobs_given and opts.jobs < len(cpus):
            command = ["taskset", "-c", ",".join(map(str, random.sample(cpus, opts.jobs))), *command]
        self._start_tool("davinci", command, self.davinci_dir)

    def evaluate_davinci(self) -> None:
        """Read the exit code, the log and the reports of DaVinci.

        The deck exits 0 clean and 1 for violations, but also 1 for an input or setup error, so only its verdict line in the log tells the two apart. Any other code is a failed run.
        """
        log = f"{self.davinci_dir}/{self.cell}.drc.log"
        status = self.status["davinci"]
        text = read_text(log)
        reports = files_below(self.davinci_dir, ".lyrdb")
        count = items(*reports)
        if status == 0 and not count and "Davinci DRC Check Passed" in text:
            print("[INFO] DaVinci DRC is clean!")
        elif status == 1 and count and "Davinci DRC Check Failed: Violations" in text:
            self._found(f"DaVinci {count} DRC errors found! Check <{self.davinci_dir}>!")
        else:
            error(ERR_NO_OUTPUT, f"DaVinci DRC run failed (exit code {status}), see <{log}>!")
        self.reports += reports


@os_errors(ERR_NO_OUTPUT)
def run(args: list[str], _prog: str = "") -> Result:
    """Run DRC and return the result. ``args`` are the arguments of the command without --json, see the usage.

    Raises SakError if there is no result. Messages go to stdout.
    """
    found, rest = parse_options(args, OPTIONS)
    settings = Settings(found)
    pdk_environment(("PDK_ROOT", "PDK", "PDKPATH"), ERR_NO_VAR)
    family = pdk_family(("sky130", "gf180mcu", *IHP, *NO_MAGIC), ERR_PDK_NOT_SUPPORTED, settings.debug)
    layout = find_layout(rest, ERR_UNKNOWN_FILE, ERR_FILE_NOT_FOUND)
    settings.debug(f"Using layout file <{layout}>.")
    settings.check_tools()
    settings.check_engines(family, layout)
    if "magic" in settings.engines and layout.endswith(GDS_EXT):
        settings.check_flatglob(cell_of_layout(layout))
    return Drc(settings, family, layout).run()


def finish(result: Result, as_json: JsonResult | None) -> tuple[int, str]:
    """The end of the command."""
    return finish_check(result, as_json, ERR_NO_OUTPUT, f"CONGRATULATIONS! No DRC errors in <{result.cell}> found!",
                        "DRC ERRORS FOUND! Please check the output files!")


def main() -> None:
    """The command."""
    run_command("sak-drc", USAGE, run, finish, ERR_NO_OUTPUT, JSON_REASONS)


if __name__ == "__main__":
    main()
