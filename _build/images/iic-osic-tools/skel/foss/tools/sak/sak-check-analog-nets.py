#!/usr/bin/env python3
# ========================================================================
# Check of the analog nets in a gate-level netlist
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
# Usage: sak-check-analog-nets.py [-v] [-c <config>] [-n <net>]... [-r <regex>]
#                                 [-l <liberty>]... [-t <top>] <netlist.v>
# ========================================================================

"""Check that the analog nets of a gate-level netlist reach no standard cell.

A digital flow treats an analog net like any other net: the resizer buffers
it, the antenna repair puts a diode on it, and a net that synthesis renamed is
no longer protected by its name in ``RSZ_DONT_TOUCH_LIST``. The flow's own LVS
compares the layout with the flow's netlist, buffers included, so it passes.

For every analog net of the top module this command reports

  - a net that the netlist does not have, so its name protected nothing,
  - a net connected to a cell of the standard cell library (a buffer, an
    antenna diode, a tie cell),
  - a net tied to a constant, or with fewer than two connections.

The analog nets are named with ``-n``, matched with ``-r``, or read from
``RSZ_DONT_TOUCH_LIST`` and ``RSZ_DONT_TOUCH_RX`` of a LibreLane configuration
(``-c``). A regular expression is searched in each net name, as OpenROAD does,
and one that matches no net is reported too. The standard cells are the cells
of the Liberty files given with ``-l``, by default those of the first Liberty
file of ``$STD_CELL_LIBRARY`` in ``$PDK_ROOT/$PDK``. Every other cell, a pad or
a macro, is allowed. Nets joined by ``assign`` count as one net.

The netlist is structural Verilog as OpenROAD and Yosys write it. Only the
top module is checked: an analog net that enters a module defined in the same
file is not followed into it.

Exit codes: see ``EXIT_CODES``.
"""

import argparse
import glob
import gzip
import json
import os
import re
import sys

EXIT_CODES = ("Exit codes: 0 no finding, 1 findings, 2 a netlist, Liberty or configuration "
              "file is missing or unreadable, 3 wrong usage.")

TOKEN = re.compile(r"""
      \\\S+                                   # escaped identifier
    | [A-Za-z_][A-Za-z0-9_$]*                 # identifier
    | \d*\s*'[sS]?[bBoOdDhH]\s*[0-9a-fA-FxXzZ_?]+  # based number
    | \d+                                     # decimal number
    | \S                                      # punctuation
""", re.X)

DECLARATIONS = {"input", "output", "inout", "wire", "tri", "wand", "wor", "supply0", "supply1",
                "reg", "logic"}
SKIPPED = {"parameter", "localparam", "defparam", "specparam", "timeunit", "timeprecision"}
# The LibreLane default of RSZ_DONT_TOUCH_RX, which matches nothing
NO_RX = ("", "$^")


class ArgumentParser(argparse.ArgumentParser):
    """ArgumentParser that keeps exit code 2 for input errors."""

    def error(self, message):
        self.print_usage(sys.stderr)
        print(f"[ERROR] {message}", file=sys.stderr)
        sys.exit(3)


def open_text(path):
    """Open a text file, gzipped or not."""
    if path.endswith(".gz"):
        return gzip.open(path, "rt", encoding="utf-8", errors="replace")
    return open(path, encoding="utf-8", errors="replace")


def name_of(token):
    """Return an identifier without the backslash of an escaped identifier."""
    return token[1:] if token.startswith("\\") else token


def is_constant(token):
    return "'" in token or token.isdigit()


def bits_of(module, name, rng=None):
    """Return the bit names of a net, a bit select or a part select."""
    if rng is None:
        rng = module.ranges.get(name)
        if rng is None:
            return [name]
    msb, lsb = rng
    step = -1 if msb >= lsb else 1
    return [f"{name}[{i}]" for i in range(msb, lsb + step, step)]


class Module:
    def __init__(self, name):
        self.name = name
        self.ports = []        # port names in header order
        self.ranges = {}       # vector name -> (msb, lsb)
        self.declared = []     # names of the declarations
        self.aliases = []      # (bit, bit) pairs of assign statements
        self.constants = {}    # bit -> constant it is tied to
        self.instances = []    # (cell, instance, [(pin, bit)])


class Parser:
    """Recursive descent over the tokens of a structural Verilog netlist."""

    def __init__(self, text, path):
        text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
        text = re.sub(r"\(\*.*?\*\)", " ", text, flags=re.S)
        text = re.sub(r"//[^\n]*", " ", text)
        # compiler directives (`timescale, `default_nettype, ...) end at the line end
        text = re.sub(r"^\s*`[^\n]*", " ", text, flags=re.M)
        self.tokens = TOKEN.findall(text)
        self.pos = 0
        self.path = path

    def peek(self):
        return self.tokens[self.pos] if self.pos < len(self.tokens) else None

    def take(self, expected=None):
        token = self.peek()
        if token is None:
            raise ValueError(f"{self.path} ends unexpectedly")
        if expected is not None and token != expected:
            raise ValueError(f"{self.path}: expected '{expected}', found '{token}'")
        self.pos += 1
        return token

    def skip_balanced(self, open_, close):
        depth = 0
        while True:
            token = self.take()
            if token == open_:
                depth += 1
            elif token == close:
                depth -= 1
                if depth == 0:
                    return

    def skip_statement(self):
        while self.take() != ";":
            pass

    def number(self):
        token = self.take()
        if not token.isdigit():
            raise ValueError(f"{self.path}: expected a number, found '{token}'")
        return int(token)

    def range_(self):
        """Parse [msb:lsb] or [bit] and return (msb, lsb)."""
        self.take("[")
        msb = self.number()
        lsb = msb
        if self.peek() == ":":
            self.take()
            lsb = self.number()
        self.take("]")
        return msb, lsb

    def parse(self):
        modules = {}
        while self.peek() is not None:
            token = self.take()
            if token in ("module", "macromodule"):
                module = self.module()
                modules[module.name] = module
        return modules

    def module(self):
        module = Module(name_of(self.take()))
        if self.peek() == "#":
            self.take()
            self.skip_balanced("(", ")")
        if self.peek() == "(":
            self.take()
            rng = None
            while self.peek() != ")":
                token = self.peek()
                if token == ",":
                    self.take()
                elif token in DECLARATIONS:
                    # an ANSI port declaration, its range holds for the names after it
                    self.take()
                    rng = None
                elif token == "signed":
                    self.take()
                elif token == "[":
                    rng = self.range_()
                else:
                    name = name_of(self.take())
                    if rng is not None:
                        module.ranges[name] = rng
                    module.ports.append(name)
            self.take(")")
        self.take(";")
        while True:
            token = self.peek()
            if token is None:
                raise ValueError(f"{self.path}: module '{module.name}' has no endmodule")
            if token == "endmodule":
                self.take()
                return module
            if token in DECLARATIONS:
                self.declaration(module)
            elif token == "assign":
                self.assign(module)
            elif token in SKIPPED:
                self.skip_statement()
            elif token == "specify":
                while self.take() != "endspecify":
                    pass
            else:
                self.instance(module)

    def declaration(self, module):
        self.take()
        while self.peek() in DECLARATIONS or self.peek() == "signed":
            self.take()
        rng = self.range_() if self.peek() == "[" else None
        while True:
            name = name_of(self.take())
            if rng is not None:
                module.ranges[name] = rng
            module.declared.append(name)
            token = self.take()
            if token == "=":
                # wire x = y; joins the two like an assign
                bits = self.expression(module)
                self.join(module, bits_of(module, name), bits)
                token = self.take()
            if token == ";":
                return
            if token != ",":
                raise ValueError(f"{self.path}: unexpected '{token}' in a declaration of "
                                 f"module '{module.name}'")

    def assign(self, module):
        self.take("assign")
        while True:
            lhs = self.expression(module)
            self.take("=")
            rhs = self.expression(module)
            self.join(module, lhs, rhs)
            token = self.take()
            if token == ";":
                return
            if token != ",":
                raise ValueError(f"{self.path}: unexpected '{token}' in an assign of module "
                                 f"'{module.name}'")

    def join(self, module, lhs, rhs):
        if len(lhs) != len(rhs):
            raise ValueError(f"{self.path}: an assign of module '{module.name}' joins "
                             f"{len(lhs)} bit(s) with {len(rhs)}")
        for a, b in zip(lhs, rhs):
            if is_constant(a) and is_constant(b):
                continue
            if is_constant(b):
                module.constants[a] = b
            elif is_constant(a):
                module.constants[b] = a
            else:
                module.aliases.append((a, b))

    def expression(self, module):
        """Return the bits of a connection expression, a constant counts as one bit."""
        token = self.peek()
        if token == "{":
            self.take()
            bits = []
            while True:
                if self.peek() == "}":
                    self.take()
                    return bits
                bits += self.expression(module)
                if self.peek() == ",":
                    self.take()
        token = self.take()
        if is_constant(token):
            width = re.match(r"\s*(\d*)", token).group(1)
            value = token.split("'")[-1] if "'" in token else token
            return [f"1'{value}"] * (int(width) if width else 1)
        name = name_of(token)
        if self.peek() == "[":
            return bits_of(module, name, self.range_())
        return bits_of(module, name)

    def instance(self, module):
        cell = name_of(self.take())
        if self.peek() == "#":
            self.take()
            self.skip_balanced("(", ")")
        while True:
            inst = name_of(self.take())
            if self.peek() == "[":
                self.range_()
            self.take("(")
            pins = []
            position = 0
            while self.peek() != ")":
                if self.peek() == ",":
                    self.take()
                    continue
                if self.peek() == ".":
                    self.take()
                    pin = name_of(self.take())
                    self.take("(")
                    bits = [] if self.peek() == ")" else self.expression(module)
                    self.take(")")
                else:
                    pin = f"#{position}"
                    bits = self.expression(module)
                position += 1
                for i, bit in enumerate(bits):
                    label = pin if len(bits) == 1 else f"{pin}[{len(bits) - 1 - i}]"
                    pins.append((label, bit))
            self.take(")")
            module.instances.append((cell, inst, pins))
            token = self.take()
            if token == ";":
                return
            if token != ",":
                raise ValueError(f"{self.path}: unexpected '{token}' after instance '{inst}' "
                                 f"of module '{module.name}'")


class Union:
    def __init__(self):
        self.parent = {}

    def find(self, x):
        self.parent.setdefault(x, x)
        while self.parent[x] != x:
            self.parent[x] = self.parent[self.parent[x]]
            x = self.parent[x]
        return x

    def join(self, a, b):
        self.parent[self.find(a)] = self.find(b)


def liberty_cells(paths):
    """Return the cell names of Liberty files."""
    cells = set()
    for path in paths:
        with open_text(path) as f:
            found = set(re.findall(r'\bcell\s*\(\s*"?([^"\s)]+)"?\s*\)', f.read()))
        if not found:
            raise ValueError(f"{path} defines no cell")
        cells |= found
    return cells


def default_liberty():
    """Return the first Liberty file of the standard cell library of the PDK."""
    pdk_root, pdk, lib = (os.environ.get(v) for v in ("PDK_ROOT", "PDK", "STD_CELL_LIBRARY"))
    if not (pdk_root and pdk and lib):
        return None
    files = sorted(glob.glob(os.path.join(pdk_root, pdk, "libs.ref", lib, "lib", "*.lib*")))
    return files[0] if files else None


def config_nets(path):
    """Return RSZ_DONT_TOUCH_LIST and RSZ_DONT_TOUCH_RX of a LibreLane configuration."""
    with open_text(path) as f:
        if path.endswith((".yaml", ".yml")):
            import yaml
            try:
                config = yaml.safe_load(f) or {}
            except yaml.YAMLError as e:
                raise ValueError(f"{path}: {e}")
        else:
            config = json.load(f)
    if not isinstance(config, dict):
        raise ValueError(f"{path} is no LibreLane configuration")
    # only the top-level keys, not those of a meta or pdk:: section
    names = config.get("RSZ_DONT_TOUCH_LIST") or []
    if isinstance(names, str):
        names = names.split()
    regex = config.get("RSZ_DONT_TOUCH_RX") or ""
    return [str(n) for n in names], ([] if regex in NO_RX else [regex])


def check(module, names, regexes, std_cells, verbose):
    """Return the findings for the analog nets of one module."""
    union = Union()
    for a, b in module.aliases:
        union.join(a, b)
    connections = {}
    for cell, inst, pins in module.instances:
        for pin, bit in pins:
            if not is_constant(bit):
                connections.setdefault(union.find(bit), []).append((cell, inst, pin))
    for port in module.ports:
        for bit in bits_of(module, port):
            connections.setdefault(union.find(bit), []).append((None, bit, None))
    for name in module.declared:
        for bit in bits_of(module, name):
            union.find(bit)
    constants = {union.find(b): c for b, c in module.constants.items()}
    all_bits = set(union.parent)

    nets = []
    problems = []
    for name in names:
        if name not in all_bits:
            problems.append(f"net '{name}' is not in module '{module.name}': renamed or removed, "
                            f"so its name protects nothing")
        else:
            nets.append(name)
    for regex in regexes:
        try:
            matched = sorted(b for b in all_bits if re.search(regex, b))
        except re.error as e:
            raise ValueError(f"regular expression '{regex}': {e}")
        if not matched:
            problems.append(f"regular expression '{regex}' matches no net of module "
                            f"'{module.name}'")
        nets += [m for m in matched if m not in nets]

    for net in nets:
        root = union.find(net)
        conns = connections.get(root, [])
        where = ", ".join(f"port {inst}" if cell is None else f"{inst}.{pin} ({cell})"
                          for cell, inst, pin in conns)
        if verbose:
            print(f"[INFO] {net}: {where or 'no connection'}")
        for cell, inst, pin in conns:
            if cell in std_cells:
                problems.append(f"net '{net}' reaches standard cell '{inst}' ({cell}), pin {pin}")
        if root in constants:
            problems.append(f"net '{net}' is tied to {constants[root]}")
        if len(conns) < 2:
            problems.append(f"net '{net}' has {len(conns)} connection(s): {where or 'none'}")
    return nets, problems


def main():
    parser = ArgumentParser(
        description="Check that the analog nets of a gate-level netlist reach only pads and "
                    "macros, no standard cell.",
        epilog=EXIT_CODES)
    parser.add_argument("netlist", help="structural Verilog netlist (.v or .v.gz)")
    parser.add_argument("-n", "--net", action="append", default=[], metavar="NET",
                        help="analog net, a bit as name[i] (repeatable)")
    parser.add_argument("-r", "--regex", action="append", default=[], metavar="REGEX",
                        help="regular expression searched in every net name (repeatable)")
    parser.add_argument("-c", "--config", metavar="CONFIG",
                        help="LibreLane configuration (YAML or JSON) whose RSZ_DONT_TOUCH_LIST "
                             "and RSZ_DONT_TOUCH_RX name the analog nets")
    parser.add_argument("-l", "--liberty", action="append", default=[], metavar="LIB",
                        help="Liberty file of the standard cells (repeatable, default: the first "
                             "Liberty file of $STD_CELL_LIBRARY in $PDK_ROOT/$PDK)")
    parser.add_argument("-t", "--top", help="top module (default: the module no other module "
                                            "instantiates)")
    parser.add_argument("-v", "--verbose", action="store_true",
                        help="print the connections of every analog net")
    args = parser.parse_args()

    names, regexes = [name_of(n) for n in args.net], list(args.regex)
    try:
        if args.config:
            more_names, more_regexes = config_nets(args.config)
            names += [name_of(n) for n in more_names if name_of(n) not in names]
            regexes += more_regexes
    except (OSError, ValueError) as e:
        print(f"[ERROR] {e}", file=sys.stderr)
        return 2
    if not names and not regexes:
        parser.error("no analog net: give -n, -r or a configuration with RSZ_DONT_TOUCH_LIST "
                     "or RSZ_DONT_TOUCH_RX")
    liberty = args.liberty or [default_liberty()]
    if liberty == [None]:
        parser.error("no Liberty file: give -l, or set PDK_ROOT, PDK and STD_CELL_LIBRARY")

    try:
        std_cells = liberty_cells(liberty)
        with open_text(args.netlist) as f:
            modules = Parser(f.read(), args.netlist).parse()
        if not modules:
            raise ValueError(f"{args.netlist} has no module")
        if args.top:
            if args.top not in modules:
                raise ValueError(f"{args.netlist} has no module '{args.top}'")
            top = modules[args.top]
        else:
            used = {cell for m in modules.values() for cell, _, _ in m.instances}
            tops = [m for m in modules.values() if m.name not in used]
            if len(tops) != 1:
                raise ValueError(f"{args.netlist} has {len(tops)} top modules, select one with -t")
            top = tops[0]
        print(f"[INFO] Checking the analog nets of module '{top.name}' in {args.netlist} "
              f"against {len(std_cells)} standard cells ...", flush=True)
        nets, problems = check(top, names, regexes, std_cells, args.verbose)
    except (OSError, ValueError, EOFError) as e:
        print(f"[ERROR] {e}", file=sys.stderr)
        return 2

    for problem in problems:
        print(f"[ERROR] {problem}", file=sys.stderr)
    if problems:
        print(f"[ERROR] {len(problems)} problem(s) found in {len(nets)} analog net(s).",
              file=sys.stderr)
        return 1
    print(f"[INFO] All {len(nets)} analog net(s) reach only pads, macros and ports.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
