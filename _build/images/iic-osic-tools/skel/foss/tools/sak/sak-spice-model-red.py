#!/usr/bin/env python3
# ========================================================================
# SPDX-FileCopyrightText: 2021-2027 Harald Pretl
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
# This script extracts one section (corner) of a SPICE model library (e.g.
# from SKY130) into a flat file: it resolves all .include lines and .lib
# calls, removes comments and empty lines, and writes identical .subckt and
# .model definitions (which occur via repeated includes) only once. This
# speeds up ngspice starts. Load the result with ".lib <outputfile> <corner>".
# ========================================================================

import argparse
import os
import shlex
import sys
import tempfile
from pathlib import Path

USAGE = """
sak-spice-model-red.py    SPICE model file reducer
(c) 2021-2027 Harald Pretl, JKU

Usage: sak-spice-model-red.py [-o <outputfile>] <inputfile> [corner]

Extracts one section (default corner = tt) of a SPICE model library into a flat
file, without comments and with identical .subckt and .model definitions only once.
Load the result with ".lib <outputfile> <corner>".

  -o, --output <outputfile>   default: <inputfile>.<corner>.red

Return codes for script automation:
  0 = all OK
  1 = errors (no file is written, an existing one stays as it is)
  2 = wrong parameters (= showing this message)
"""


class ModelError(Exception):
    pass


def command_of(statement):
    return statement.split()[0].partition("(")[0].lower()


def statements(path):
    """Yield the statements of a file with their continuation lines, without comments and empty lines."""
    statement = ""
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("*"):
                continue
            if line.startswith("+") and statement:
                statement += "\n" + line
                continue
            if statement:
                yield statement
            statement = line
    if statement:
        yield statement


def arguments(statement):
    """Return the arguments of an .include, .lib or .endl line, without quotes and trailing comment."""
    try:
        return shlex.split(statement.split(" $")[0].split(";")[0])[1:]
    except ValueError as exc:
        raise ModelError(f"Malformed line: {statement} ({exc})") from exc


def expand(path, section, sources, active=()):
    """Yield the statements of a file, or of one section of it, with all includes resolved.

    Paths are relative to the file that names them, as in ngspice.
    """
    key = (path.resolve(), section)
    if key in active:
        raise ModelError(f"{path} includes itself.")
    active += (key,)
    sources.add(key[0])
    current = None  # section of the current line, None outside of all sections
    found = False
    for statement in statements(path):
        command = command_of(statement)
        if command not in (".include", ".inc", ".lib", ".endl"):
            if current == section:
                yield statement
            continue
        args = arguments(statement)
        if command == ".lib" and len(args) == 1:
            if current is not None:
                raise ModelError(f"Section {current} of {path} has no .endl.")
            current = args[0].lower()
            found = found or current == section
        elif command == ".endl":
            current = None
        elif current == section:
            if len(args) != (2 if command == ".lib" else 1):
                raise ModelError(f"Malformed line in {path}: {statement}")
            yield from expand(path.parent / args[0], args[1].lower() if command == ".lib" else None, sources, active)
    if current is not None:
        raise ModelError(f"Section {current} of {path} has no .endl.")
    if section is not None and not found:
        raise ModelError(f"{path} has no section {section}.")


def unique(lines):
    """Drop repeated .subckt and .model definitions.

    Only identical ones: which of two different definitions counts is up to the simulator. A .model inside of a
    subcircuit is local to it, and definitions in an .if block depend on parameters, so both stay.
    """
    written = set()
    subckt = []
    depth = 0
    in_if = 0
    for line in lines:
        command = command_of(line)
        in_if += (command == ".if") - (command == ".endif")
        if command == ".subckt":
            depth += 1
        if depth:
            subckt.append(line)
            if command == ".ends":
                depth -= 1
            if depth:
                continue
            line = "\n".join(subckt)
            subckt = []
        elif command != ".model":
            yield line
            continue
        if in_if or line not in written:
            yield line
        if not in_if:
            written.add(line)
    if depth:
        raise ModelError(f"Subcircuit without .ends: {subckt[0]}")


def reduce_library(infile, corner, outfile):
    sources = set()
    lines = list(unique(expand(infile, corner, sources)))
    if outfile.resolve() in sources:
        raise ModelError(f"{outfile} is one of the model files.")
    # Write next to the target and rename, so that an error leaves no partial file.
    with tempfile.TemporaryDirectory(dir=outfile.parent, prefix=".sak-red-") as tmp:
        new = Path(tmp) / "new"
        with open(new, "w", encoding="utf-8", errors="surrogateescape") as f:
            f.write("\n".join([f".lib {corner}", *lines, f".endl {corner}"]) + "\n")
        os.replace(new, outfile)


class Parser(argparse.ArgumentParser):
    def error(self, message):
        print(USAGE)
        print(f"[ERROR] {message}", file=sys.stderr)
        sys.exit(2)

    def format_help(self):
        return USAGE


def main():
    parser = Parser()
    parser.add_argument("inputfile", type=Path)
    parser.add_argument("corner", nargs="?", default="tt")
    parser.add_argument("-o", "--output", type=Path)
    args = parser.parse_args()
    corner = args.corner.lower()
    outfile = args.output or Path(f"{args.inputfile}.{corner}.red")
    try:
        reduce_library(args.inputfile, corner, outfile)
    except (ModelError, OSError) as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 1
    print(f"[INFO] Model file {outfile} written, load it with: .lib {outfile} {corner}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
