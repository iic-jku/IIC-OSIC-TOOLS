#!/usr/bin/env python3
# ========================================================================
# Xschem symbol of a digital macro from its Verilog ports
#
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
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
# Usage: sak-verilog2sym.py [--top <module>] <netlist.v> <symbol.sym> [--check | --force]
#        sak-verilog2sym.py --rtl [--top <module>] <rtl.vvp> <symbol.sym> [--check | --force]
# ========================================================================

"""Build or check the Xschem symbol of a digital macro from its Verilog ports.

A digital macro has no schematic, so Xschem's own "make symbol from
schematic" (key ``a``) has nothing to work from. The symbol is a source file:
testbench wires end on pin coordinates, so a build must never regenerate it.
This command therefore has two modes:

  generate (default)
      Write a first symbol with one pin per port, on grid, with direction and
      bus range. Arrange the pins, draw the body and commit it. An existing
      symbol is only overwritten with ``--force``.

  ``--check``
      Verify that an existing symbol still describes the ports. This is the
      mode for a build.

There are two kinds of symbols:

  **Gate-level symbol** (default)
      Instantiates a netlist, for example the XSPICE model or the extracted
      netlist of the macro. The reference is the powered gate-level netlist,
      ``pnl/<top>.pnl.v`` of LibreLane: it is elaborated, so every bus has a
      plain range, and it has the supply ports. Every pin carries the port name
      as ``sim_pinname``, by which ``sak-pin-reorder.py`` sorts the pins of a
      netlist into the order of the symbol, so the pins can be renamed.

  **RTL symbol** (``--rtl``)
      Simulates the RTL itself in ngspice through the XSPICE code model
      ``d_cosim``. The reference is the ``.vvp`` file of Icarus Verilog
      (``iverilog -g2012 -s <top> -o <top>.vvp <files>``), which lists the
      ports in the order of the module header. Yosys is no source for it: it
      can return ports in another order. ``d_cosim`` knows no port names, it
      takes the inputs and then the outputs by position, and ngspice only warns
      about a wrong pin count. So the pins keep the port names, and the check
      compares the whole ``format`` of the symbol. The symbol includes the
      file ``<top>_rtl.model``, which holds one of

          .model <top>_rtl d_cosim simulation="ivlng" sim_args=["<top>.vvp"]
          .model <top>_rtl d_cosim simulation="./<top>.so"

      for Icarus Verilog or for a library built with ``ngspice vlnggen``
      (Verilator). Three kinds of ports are refused: ``inout`` ports, buses
      that are not ``[N:0]`` and buses wider than 32 bits. ngspice 47 wires the
      latter two to the wrong bits without a message (the ranges with Verilator,
      the wide ones with Icarus Verilog).

The geometry follows Xschem's own symbol generator (``make_sym.awk``): inputs
on the left, outputs and remaining bidirectional ports on the right. Supplies
leave the body at the top and the bottom, and the pin pitch is 40, so every
pin lands on a multiple of 20. Loading a written symbol into Xschem and saving
it again changes nothing but the version line.

Exit codes: see ``EXIT_CODES``.
"""

import argparse
import os
import re
import sys

# Xschem symbol constants, taken from make_sym.awk so a generated symbol
# looks like one Xschem would have written itself.
PIN_HALF = 2.5      # half edge of the 5x5 pin box
STUB = 20           # pin stub length outside the body
TEXTDIST = 5        # gap between body edge and pin label
LABSIZE = 0.2       # pin label text size
LAB_VOFFSET = 4     # label sits this far above its pin
CHAR_W = 30 * LABSIZE   # width of one label character, Xschem's own factor

# Additions to make_sym.awk.
PITCH = 40          # pin pitch, keeps every pin on a multiple of 20
MIN_WIDTH = 150     # pin x, Xschem's default symbol width
LABEL_GAP = 20      # clearance between a left and a right pin label

# Layer numbers: 4 = symbol drawing, 5 = pin boxes, 7 = inout stubs.
LAYER_BODY = 4
LAYER_PIN = 5
LAYER_INOUT = 7

EXIT_CODES = ("Exit codes: 0 symbol written or check passed, 1 the symbol does not describe "
              "the module, 2 input missing or unusable, or the symbol exists already, "
              "3 wrong usage.")

# d_cosim of ngspice 47 wires wider ports to the wrong bits with ivlng (our build patches vlnggen, up to 64 bits)
MAX_RTL_WIDTH = 32

SYM_HEADER = "v {xschem version=3.4.8RC file_version=1.3}"

# Words that may stand between the direction and the name of a port
PORT_WORDS = {"wire", "reg", "logic", "tri", "wand", "wor", "var", "signed", "unsigned"}

DIR_OF_KEYWORD = {"input": "in", "output": "out", "inout": "inout"}
KEYWORD_OF_DIR = {v: k for k, v in DIR_OF_KEYWORD.items()}

# Pin lines are `B 5 x1 y1 x2 y2 {name=<n> dir=<d> ...}`. The same pattern
# sak-pin-reorder.py uses, so both tools see the same pins.
PIN_RE = re.compile(r"^B\s+5\s+.*\{name=(\S+)\s+dir=(\w+)([^}]*)\}")
SIM_PINNAME_RE = re.compile(r"sim_pinname=([^\s}]+)")
BUS_RANGE_RE = re.compile(r"^(.+)\[(\d+)\.\.(\d+)\]$")

# Port of a module in a .vvp file. A range follows only if it is not [N:0].
VVP_PORT_RE = re.compile(
    r'\.port_info \d+ /(INPUT|OUTPUT|INOUT) (\d+) "([^"]+)"(, [-\d ]+)?;')


class ArgumentParser(argparse.ArgumentParser):
    """ArgumentParser that keeps exit code 2 for input errors."""

    def error(self, message):
        self.print_usage(sys.stderr)
        print(f"[ERROR] {message}", file=sys.stderr)
        sys.exit(3)


class Port:
    """One port of the Verilog module."""

    def __init__(self, name, direction, msb=None, lsb=None):
        self.name = name
        self.direction = direction      # 'in', 'out' or 'inout'
        self.msb = msb
        self.lsb = lsb

    @property
    def is_bus(self):
        return self.msb is not None

    @property
    def indices(self):
        """Bus indices in ascending order, empty for a scalar port."""
        if not self.is_bus:
            return []
        lo, hi = min(self.msb, self.lsb), max(self.msb, self.lsb)
        return list(range(lo, hi + 1))

    @property
    def display(self):
        """The pin name to put in the symbol, in Xschem range syntax."""
        if not self.is_bus:
            return self.name
        idx = self.indices
        return f"{self.name}[{idx[0]}..{idx[-1]}]"

    @property
    def rtl_display(self):
        """The same for a d_cosim symbol, which takes a bus MSB first."""
        if not self.is_bus:
            return self.name
        return f"{self.name}[{self.msb}..{self.lsb}]"

    @property
    def nets(self):
        """The netlist-side names this port expands to."""
        if not self.is_bus:
            return [self.name]
        return [f"{self.name}[{i}]" for i in self.indices]


# --------------------------------------------------------------------------
# Verilog side
# --------------------------------------------------------------------------

def strip_comments(text):
    """Remove // and /* */ comments and `directives, keeping line count."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    lines = []
    for line in text.split("\n"):
        line = re.sub(r"//.*$", "", line)
        if line.lstrip().startswith("`"):
            line = ""
        lines.append(line)
    return "\n".join(lines)


def split_header(text, top=None):
    """Return (module_name, header_text, body_text) of one module.

    The port list is taken with a balanced-parenthesis scan, so a parameter
    list `#(...)` and defaults containing parentheses do not truncate it.
    """
    # an attribute may hold any text, also the word "module"
    text = re.sub(r'"(?:[^"\\\n]|\\.)*"', '""', text)
    modules = list(re.finditer(r"\bmodule\s+(?:automatic\s+)?(\\\S+|[\w$]+)", text))
    if top is not None:
        modules = [m for m in modules if m.group(1).lstrip("\\") == top]
        if not modules:
            raise ValueError(f"no module '{top}' found")
    if not modules:
        raise ValueError("no `module` declaration found")
    if len(modules) > 1:
        names = ", ".join(m.group(1).lstrip("\\") for m in modules[:5])
        raise ValueError(f"{len(modules)} modules found ({names}), name one with --top")
    m = modules[0]
    name = m.group(1).lstrip("\\")
    i = m.end()

    # Skip an optional parameter list.
    while i < len(text) and text[i].isspace():
        i += 1
    if i < len(text) and text[i] == "#":
        i = skip_parens(text, text.index("(", i))

    start = text.find("(", i)
    if start < 0:
        raise ValueError(f"module '{name}' has no port list")
    end = skip_parens(text, start)
    return name, text[start + 1:end - 1], text[end:]


def skip_parens(text, open_idx):
    """Return the index just past the parenthesis opened at open_idx."""
    depth = 0
    for i in range(open_idx, len(text)):
        if text[i] == "(":
            depth += 1
        elif text[i] == ")":
            depth -= 1
            if depth == 0:
                return i + 1
    raise ValueError("unbalanced parentheses in the module header")


def parse_range(decl, port_name):
    """Return (msb, lsb) of a packed range in decl, or (None, None)."""
    hint = ("Read the elaborated netlist pnl/<top>.pnl.v of LibreLane instead of "
            "RTL, or use --rtl with the .vvp file of the RTL.")
    words = set(re.findall(r"[A-Za-z_\\][^\s\[\]]*", re.sub(r"\[[^\]]*\]", " ", decl)))
    if words - PORT_WORDS - {port_name}:
        raise ValueError(f"cannot read the type of port '{port_name}'. {hint}")
    spans = re.findall(r"\[([^\]]*)\]", decl)
    if not spans:
        return None, None
    nums = re.fullmatch(r"\s*(\d+)\s*:\s*(\d+)\s*", spans[0])
    if len(spans) > 1 or not nums:
        raise ValueError(f"port '{port_name}' has the unresolved bus range "
                         f"'{''.join(f'[{s}]' for s in spans)}'. {hint}")
    return int(nums.group(1)), int(nums.group(2))


def parse_declarations(text, into, order=None):
    """Collect `input`/`output`/`inout` declarations from text into a dict."""
    for m in re.finditer(
        r"\b(input|output|inout)\b([^;,)]*?)((?:\s*,\s*\w+)*)\s*(?=[;,)]|$)",
        text,
    ):
        keyword, decl, extra = m.group(1), m.group(2), m.group(3)
        names = re.findall(r"(\w+)\s*$", decl)
        if not names:
            raise ValueError(f"cannot read the port declaration '{keyword}{decl}'")
        first = names[-1]
        rest = re.findall(r"\w+", extra)
        msb, lsb = parse_range(decl, first)
        for name in [first] + rest:
            into[name] = Port(name, DIR_OF_KEYWORD[keyword], msb, lsb)
            if order is not None and name not in order:
                order.append(name)


def parse_verilog_ports(path, top=None):
    """Return (module_name, [Port, ...]) in module-header order."""
    with open(path, encoding="utf-8", errors="replace") as f:
        text = strip_comments(f.read())

    name, header, body = split_header(text, top)
    body = body.split("endmodule")[0]

    declared = {}
    if re.search(r"\b(input|output|inout)\b", header):
        # ANSI header: directions live in the port list itself.
        order = []
        parse_declarations(header, declared, order)
        ports = [declared[n] for n in order]
        if len(ports) != header.count(",") + 1:
            raise ValueError(f"cannot read every port of module '{name}', "
                             f"use its elaborated netlist")
    else:
        # Non-ANSI header (what Yosys and LibreLane write): names in the
        # header, directions and ranges in the body.
        order = re.findall(r"\w+", header)
        parse_declarations(body, declared)
        missing = [n for n in order if n not in declared]
        if missing:
            raise ValueError(
                f"module '{name}' lists {missing} in its header but never "
                f"declares their direction"
            )
        ports = [declared[n] for n in order]

    if not ports:
        raise ValueError(f"module '{name}' has no ports")
    return name, ports


def parse_vvp_ports(path, top=None):
    """Return (module_name, [Port, ...]) of a root module of a .vvp file."""
    with open(path, encoding="utf-8", errors="replace") as f:
        scopes = f.read().split(".scope ")
    # .scope module, "<instance>" "<module>" <file> <line>[, ..., S_<parent>];
    roots = {s.split('"')[3]: s for s in scopes
             if s.startswith("module,") and ", S_" not in s.split("\n")[0]}
    if top is not None:
        roots = {n: s for n, s in roots.items() if n == top}
    if not roots:
        raise ValueError(f"{path} is no .vvp file of Icarus Verilog with the "
                         f"root module {top or ''}".rstrip())
    if len(roots) > 1:
        raise ValueError(f"{path} has several root modules ({', '.join(roots)}), "
                         f"name one with --top")
    name, text = next(iter(roots.items()))

    ports = []
    for line in text.split("\n"):
        if ".port_info" not in line:
            continue
        m = VVP_PORT_RE.search(line)
        if not m:
            raise ValueError(f"cannot read the port line '{line.strip()}'")
        keyword, width, port, span = m.groups()
        if span:
            raise ValueError(
                f"port '{port}' has the range [{':'.join(span[2:].split())}]. "
                f"The RTL symbol needs [N:0], because the Verilator model of "
                f"ngspice wires another range to the wrong bits.")
        if int(width) > MAX_RTL_WIDTH:
            raise ValueError(
                f"port '{port}' has {width} bits. The RTL symbol takes at most "
                f"{MAX_RTL_WIDTH}, because ngspice wires a wider port to the "
                f"wrong bits. Split it in a wrapper module.")
        msb, lsb = (int(width) - 1, 0) if int(width) > 1 else (None, None)
        ports.append(Port(port, DIR_OF_KEYWORD[keyword.lower()], msb, lsb))
    return name, ports


# --------------------------------------------------------------------------
# Symbol side
# --------------------------------------------------------------------------

class SymPin:
    """One `B 5` pin line of a .sym file, bus range not yet expanded."""

    def __init__(self, display, direction, sim_pinname, lineno):
        self.display = display
        self.direction = direction
        self.sim_pinname = sim_pinname
        self.lineno = lineno

    @property
    def base(self):
        """Display name without its bus range."""
        m = BUS_RANGE_RE.match(self.display)
        return m.group(1) if m else self.display

    def nets(self):
        """Netlist-side names this pin covers, [] if it declares none.

        Mirrors sak-pin-reorder.py: a bus `sim_pinname` may be given as a
        bare base, and the symbol's own bus indices are applied to it.
        """
        if self.sim_pinname is None:
            return []
        m = BUS_RANGE_RE.match(self.display)
        if not m:
            return [self.sim_pinname]
        a, b = int(m.group(2)), int(m.group(3))
        step = 1 if a <= b else -1
        rm = BUS_RANGE_RE.match(self.sim_pinname)
        rbase = rm.group(1) if rm else self.sim_pinname
        return [f"{rbase}[{i}]" for i in range(a, b + step, step)]


def parse_sym_pins(path):
    """Return the pins of a .sym file as [SymPin, ...] in file order."""
    pins = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for lineno, line in enumerate(f, 1):
            m = PIN_RE.match(line.strip())
            if not m:
                continue
            props = SIM_PINNAME_RE.search(m.group(3))
            pins.append(SymPin(m.group(1), m.group(2),
                               props.group(1) if props else None, lineno))
    return pins


# --------------------------------------------------------------------------
# Generate
# --------------------------------------------------------------------------

def num(value):
    """Format a coordinate the way Xschem writes it."""
    value = round(value + 0.0, 4)
    return str(int(value)) if float(value).is_integer() else str(value)


def place(ports, power, ground):
    """Split the ports over the four edges of the body."""
    top = [p for p in ports if p.direction == "inout" and p.name in power]
    bottom = [p for p in ports if p.direction == "inout" and p.name in ground]
    left = [p for p in ports if p.direction == "in"]
    right = [p for p in ports if p.direction == "out"]
    right += [p for p in ports if p.direction == "inout"
              and p.name not in power and p.name not in ground]
    return top, bottom, left, right


def body_width(left, right, top, bottom):
    """Smallest on-grid half-width that keeps the pin labels apart."""
    def longest(side):
        return max((len(p.display) for p in side), default=0)

    needed = 35 + (longest(left) + longest(right)) * CHAR_W / 2 + LABEL_GAP / 2
    # A row of supply stubs must fit between the body corners as well.
    spread = (max(len(top), len(bottom), 1) - 1) * PITCH / 2 + STUB + PITCH / 2
    width = max(MIN_WIDTH, needed, spread + STUB)
    return int(-(-width // 20) * 20)


def rtl_properties(cell, ports):
    """Return the symbol properties that bind a d_cosim symbol to the RTL."""
    inputs = [p for p in ports if p.direction == "in"]
    outputs = [p for p in ports if p.direction == "out"]
    if len(inputs) + len(outputs) < len(ports):
        raise ValueError(f"module '{cell}' has inout ports, which the RTL "
                         f"symbol does not support")
    if not inputs or not outputs:
        raise ValueError(f"module '{cell}' needs an input and an output for "
                         f"the RTL symbol")
    nodes = [" ".join(f"@@{p.rtl_display}" for p in side)
             for side in (inputs, outputs)]
    return {
        "format": f"@name [ {nodes[0]} ] [ {nodes[1]} ] @symname",
        "device_model": f".include {cell}_rtl.model",
    }


def emit_symbol(cell, ports, power, ground, sym_type, rtl=False):
    """Return the .sym file content for one module as a list of lines."""
    top, bottom, left, right = place(ports, power, ground)

    def label(p):
        return p.rtl_display if rtl else p.display

    rows = max(len(left), len(right), 1)
    y0 = -(rows - 1) / 2 * PITCH
    box_top = y0 - PITCH / 2
    box_bottom = y0 + rows * PITCH - PITCH / 2

    width = body_width(left, right, top, bottom)
    box_right = width - STUB
    box_left = -box_right

    def row_y(i):
        return y0 + i * PITCH

    def col_x(count, i):
        return (i - (count - 1) / 2) * PITCH

    # (port, pin x, pin y, stub start, label x, label flip)
    placed = []
    for i, p in enumerate(top):
        x = col_x(len(top), i)
        placed.append((p, x, box_top - STUB, (x, box_top),
                       x - TEXTDIST, 1))
    for i, p in enumerate(bottom):
        x = col_x(len(bottom), i)
        placed.append((p, x, box_bottom + STUB, (x, box_bottom),
                       x - TEXTDIST, 1))
    for i, p in enumerate(left):
        y = row_y(i)
        placed.append((p, -width, y, (box_left, y),
                       box_left + TEXTDIST, 0))
    for i, p in enumerate(right):
        y = row_y(i)
        placed.append((p, width, y, (box_right, y),
                       box_right - TEXTDIST, 1))

    out = [SYM_HEADER, "G {}"]
    if rtl:
        props = rtl_properties(cell, ports)
        out.append("K {type=primitive")
        out.append(f'format="{props["format"]}"')
        out.append('template="name=A1"')
        out.append(f'device_model="{props["device_model"]}"}}')
    else:
        out.append(f"K {{type={sym_type}")
        out.append('format="@name @pinlist @symname"')
        out.append('spectre_format="@name ( @pinlist ) @symname"')
        out.append('template="name=x1"}')
    out += ["V {}", "S {}", "F {}", "E {}"]

    # L: the pin stubs. Xschem draws bidirectional stubs on layer 7. It saves
    # the lines by layer and each with its smaller coordinate first.
    stubs = []
    for p, px, py, start, _, _ in placed:
        layer = LAYER_INOUT if p.direction == "inout" else LAYER_BODY
        (x1, y1), (x2, y2) = sorted([(px, py), start])
        stubs.append((layer, f"L {layer} {num(x1)} {num(y1)} {num(x2)} {num(y2)} {{}}"))
    out += [line for _, line in sorted(stubs, key=lambda s: s[0])]

    # B 5: the pins. This order is the @pinlist order.
    for p, px, py, _, _, _ in placed:
        binding = "" if rtl else f" sim_pinname={p.name}"
        out.append(
            f"B {LAYER_PIN} {num(px - PIN_HALF)} {num(py - PIN_HALF)} "
            f"{num(px + PIN_HALF)} {num(py + PIN_HALF)} "
            f"{{name={label(p)} dir={p.direction}{binding}}}"
        )

    # P: the body outline.
    corners = [(box_left, box_top), (box_right, box_top),
               (box_right, box_bottom), (box_left, box_bottom),
               (box_left, box_top)]
    out.append(f"P {LAYER_BODY} {len(corners)} "
               + " ".join(f"{num(x)} {num(y)}" for x, y in corners) + " {}")

    # T: the instance texts above the body, then one label per pin.
    out.append(f"T {{@symname}} 20 {num(box_top - 21)} 0 0 "
               f"{LABSIZE} {LABSIZE} {{}}")
    out.append(f"T {{@name}} 20 {num(box_top - 37)} 0 0 "
               f"{LABSIZE} {LABSIZE} {{}}")
    if rtl:
        out.append(f"T {{RTL (d_cosim)}} {num(box_left)} {num(box_top - 21)} "
                   f"0 0 {LABSIZE} {LABSIZE} {{}}")
    for p, _, py, _, lx, flip in placed:
        out.append(f"T {{{label(p)}}} {num(lx)} {num(py - LAB_VOFFSET)} "
                   f"0 {flip} {LABSIZE} {LABSIZE} {{}}")

    return out


# --------------------------------------------------------------------------
# Check
# --------------------------------------------------------------------------

def check_symbol(sym_path, module, ports, pins):
    """Return the list of problems found in one symbol."""
    problems = []

    if not pins:
        return [f"{sym_path}: no `B 5 ... {{name=... dir=...}}` pin lines found"]

    # 1. The property that makes name matching work at all. Without
    #    sim_pinname on every pin, sak-pin-reorder.py falls back to matching
    #    pins by position, and the ports of an extracted netlist are sorted
    #    alphabetically, so the fallback mis-wires the macro.
    unnamed = [p for p in pins if p.sim_pinname is None]
    for p in unnamed:
        problems.append(
            f"{sym_path}:{p.lineno}: pin '{p.display}' has no sim_pinname. "
            f"Every pin needs sim_pinname=<netlist name>, otherwise "
            f"sak-pin-reorder.py matches pins by position instead of by name."
        )
    if unnamed:
        return problems  # the rest of the comparison would be meaningless

    # 2. The pin set has to be the port set, in both directions.
    sym_nets, owner = [], {}
    for p in pins:
        for net in p.nets():
            sym_nets.append(net)
            owner.setdefault(net, p)
    netlist_nets = [n for p in ports for n in p.nets]

    duplicates = sorted({n for n in sym_nets if sym_nets.count(n) > 1})
    for net in duplicates:
        problems.append(
            f"{sym_path}: several pins map to the netlist port '{net}'"
        )

    for net in sorted(set(netlist_nets) - set(sym_nets)):
        problems.append(
            f"{sym_path}: module '{module}' has the port '{net}', but no pin "
            f"declares sim_pinname={net}. Add the pin to the symbol."
        )
    for net in sorted(set(sym_nets) - set(netlist_nets)):
        pin = owner[net]
        problems.append(
            f"{sym_path}:{pin.lineno}: pin '{pin.display}' expects the port "
            f"'{net}', which module '{module}' does not have."
        )

    # 3. Directions, which nothing downstream checks.
    by_name = {p.name: p for p in ports}
    for pin in pins:
        # the port of `name`, `name[3]` or `name[0..7]`
        base = pin.sim_pinname
        port = by_name.get(base) or by_name.get(re.sub(r"\[[\d.]+\]$", "", base))
        if port and port.direction != pin.direction:
            problems.append(
                f"{sym_path}:{pin.lineno}: pin '{pin.display}' is dir="
                f"{pin.direction}, but '{port.name}' is an "
                f"{KEYWORD_OF_DIR[port.direction]} port of module "
                f"'{module}'."
            )

    return problems


def check_rtl_symbol(sym_path, module, ports, pins):
    """Return the list of problems found in one d_cosim symbol."""
    problems = []
    with open(sym_path, encoding="utf-8", errors="replace") as f:
        text = f.read()

    # 1. The properties decide which node reaches which port of the RTL.
    for key, expected in rtl_properties(module, ports).items():
        m = re.search(rf'(?<!\w){key}="([^"]*)"', text)
        found = " ".join(m.group(1).split()) if m else "nothing"
        if found != expected:
            problems.append(f"{sym_path}: {key} does not match the RTL.\n"
                            f"        found:    {found}\n"
                            f"        expected: {expected}")

    # 2. Every name in the format needs its pin, and no other pin reaches
    #    the RTL.
    expected = {p.rtl_display: p.direction for p in ports}
    drawn = [p.display for p in pins]
    for name in expected:
        if drawn.count(name) != 1:
            problems.append(f"{sym_path}: the port '{name}' of module "
                            f"'{module}' has {drawn.count(name)} pins "
                            f"instead of one.")
    for pin in pins:
        if pin.display not in expected:
            problems.append(f"{sym_path}:{pin.lineno}: pin '{pin.display}' is "
                            f"not a port of module '{module}'.")
        elif pin.direction != expected[pin.display]:
            problems.append(f"{sym_path}:{pin.lineno}: pin '{pin.display}' is "
                            f"dir={pin.direction}, but the port is an "
                            f"{KEYWORD_OF_DIR[expected[pin.display]]}.")

    return problems


# --------------------------------------------------------------------------

def main():
    parser = ArgumentParser(
        description="Build or check an Xschem symbol from Verilog ports.",
        epilog=EXIT_CODES)
    parser.add_argument("netlist", help="powered gate-level netlist (pnl/<top>.pnl.v of "
                                        "LibreLane), with --rtl the .vvp file of the RTL")
    parser.add_argument("symbol", help="Xschem symbol to write or to check")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true",
                      help="check the existing symbol instead of writing one")
    mode.add_argument("--force", action="store_true",
                      help="overwrite an existing symbol (discards hand edits)")
    parser.add_argument("--top", metavar="MODULE",
                        help="module to use when the file has several")
    parser.add_argument("--rtl", action="store_true",
                        help="work on the d_cosim symbol that runs the RTL")
    parser.add_argument("--power", default="VDD",
                        help="comma-separated supply ports, drawn on top "
                             "(default: VDD)")
    parser.add_argument("--ground", default="VSS",
                        help="comma-separated ground ports, drawn at the "
                             "bottom (default: VSS)")
    parser.add_argument("--type", default="primitive",
                        choices=["primitive", "subcircuit"],
                        help="symbol type (default: primitive, because the "
                             "subcircuit comes from an included netlist)")
    args = parser.parse_args()

    if not os.path.isfile(args.netlist):
        hint = ("Compile the RTL with Icarus Verilog first." if args.rtl else
                "Use the powered gate-level netlist of the hardened macro.")
        print(f"[ERROR] {args.netlist} not found. {hint}", file=sys.stderr)
        return 2
    if args.check and not os.path.isfile(args.symbol):
        print(f"[ERROR] {args.symbol} not found. Run the command without --check "
              f"to write a first symbol.", file=sys.stderr)
        return 2

    parse = parse_vvp_ports if args.rtl else parse_verilog_ports
    module, ports = parse(args.netlist, args.top)

    if args.check:
        print(f"[INFO] Checking {args.symbol} against the ports of "
              f"'{module}' in {args.netlist} ...", flush=True)
        pins = parse_sym_pins(args.symbol)
        check = check_rtl_symbol if args.rtl else check_symbol
        problems = check(args.symbol, module, ports, pins)
        for problem in problems:
            print(f"[ERROR] {problem}", file=sys.stderr)
        if problems:
            print(f"[ERROR] {len(problems)} problem(s) found. The symbol does "
                  f"not describe module '{module}'.", file=sys.stderr)
            return 1
        print(f"[INFO] {len(pins)} pins match the {len(ports)} ports of "
              f"'{module}'.")
        return 0

    if os.path.exists(args.symbol) and not args.force:
        print(f"[ERROR] {args.symbol} already exists. The symbol is a source "
              f"file: beautified pin positions and the body drawing live in "
              f"it and would be lost. Use --check to verify "
              f"it, or --force to overwrite it anyway.", file=sys.stderr)
        return 2

    power = {s for s in args.power.split(",") if s}
    ground = {s for s in args.ground.split(",") if s}
    lines = emit_symbol(module, ports, power, ground, args.type, args.rtl)

    directory = os.path.dirname(args.symbol)
    if directory:
        os.makedirs(directory, exist_ok=True)
    with open(args.symbol, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")

    print(f"[INFO] Wrote {args.symbol}: {len(ports)} ports of '{module}' as "
          f"{sum(1 for line in lines if line.startswith('B 5'))} pins.")
    names = "keep the pin names" if args.rtl else "rename the pins if you like"
    print(f"[INFO] It is a scaffold. Open it in Xschem, {names}, arrange them "
          f"and draw the body, then commit it.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError) as e:
        print(f"[ERROR] {e}", file=sys.stderr)
        sys.exit(2)
