#!/usr/bin/env python3
# ========================================================================
# Port check of netlists from parasitic extraction (PEX)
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
# Usage: sak-check-pex-ports.py [-v] [--open-port <port>]... <netlist.spice>...
# ========================================================================

"""Check that every port of an extracted netlist is connected to the circuit.

Parasitic extraction can lose the connection between a port and the devices
behind it, and a simulator then runs a circuit with a floating pin without an
error. For every subcircuit with elements this command reports

  - a port that no element connects to,
  - a port whose net was split into resistance fragments (``<net>.t<n>`` and
    ``<net>.n<n>`` of Magic ``extresist``) that it reaches none of,
  - a port that reaches no device while a device terminal is driven by nothing,
    so the extraction lost the connection between the two,

and a subcircuit without elements that nothing instantiates, so the extraction
is empty. ``--open-port`` names a port the layout leaves open on purpose, also an
unused pin next to device terminals that float in the layout itself.

A passing check does not prove the netlist. It cannot find a lost net that looks
like an internal one:

  - terminals of different kinds share it, like the input or the output of an
    inverter,
  - it holds the same end of MOS or resistors whose other ends lie on different
    nets, as between devices in series: the tap of a divider, the tail of a
    differential pair, a supply of several gates that have their bulk on another
    pin.

Two ports that the extraction joined on one node are connected for it, and the
pin order is the matter of ``sak-pin-reorder.py``.

Exit codes: see ``EXIT_CODES``.
"""

import argparse
import re
import sys

EXIT_CODES = ("Exit codes: 0 no finding, 1 findings, 2 a netlist is missing or has no subcircuit, "
              "3 wrong usage.")

# Elements whose first two nodes are the only nodes.
TWO_NODE = ("r", "c", "l", "v", "i", "d")

# Models of the PDKs: MOS with drain, gate, source and bulk, and resistors with their two ends first.
# The RF models of sky130 left out have another order. A search for "mos" anywhere would take the cell
# `sg13cmos5l_inv_1` for a transistor.
MOS = re.compile(r"(sg13_[lh]v_(rf)?|sky130_fd_pr__(?!rf_pfet_|rf_nfet_\w+_withptap)(\w+_)?)?"
                 r"[np](mos|fet)(_\w+)?")
RESISTOR = re.compile(r"r(ppd|sil|high)|sky130_fd_pr__res_\w+|mrd[np]_hv|"
                      r"[np]plus_[su]|[np]polyf_[su]\w*|nwell|rm\d|tm\d+k|efuse")


def logical_lines(path):
    """Return the netlist lines with SPICE continuation lines ("+") joined."""
    out = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for raw in f:
            # inline comments: `;`, and `$` between blanks (kpex names devices X$1)
            line = re.split(r";|\s\$\s", raw, maxsplit=1)[0].strip()
            if not line or line.startswith("*"):
                continue
            if line.startswith("+") and out:
                out[-1] += " " + line[1:].strip()
            else:
                out.append(line)
    # blanks around "=" would split a parameter
    return [re.sub(r"\s*=\s*", "=", line) for line in out]


def nodes_of(tokens, with_model=False):
    """Return the node names of one element line, or also the model name."""
    params = len(tokens)
    for i, t in enumerate(tokens):
        if "=" in t:
            params = i
            break
    fields = tokens[1:params]
    if tokens[0][0] in TWO_NODE:
        return fields[:2]
    if tokens[0][0] == "k":
        return []  # couples two inductors, not nodes
    # x (subcircuit call) and m/q (device): the last field is the model or subcircuit name
    return fields[:-1] if len(fields) > 1 and not with_model else fields


def subcircuits(path):
    """Split the netlist into (name, ports, elements, names) blocks.

    SPICE ignores the case, so everything is lower case but the values of
    names, which holds the spelling of the netlist for the messages.
    """
    blocks, stack, names = [], [], {}
    for line in logical_lines(path):
        tokens = line.lower().split()
        names.update(zip(tokens, line.split()))
        if tokens[0] == ".subckt" and len(tokens) > 1:
            ports = []
            for token in tokens[2:]:
                if "=" in token or token == "params:":
                    break
                ports.append(token)
            stack.append((tokens[1], ports, [], names))
        elif tokens[0] == ".ends":
            if stack:
                blocks.append(stack.pop())
        elif stack and not line.startswith("."):
            stack[-1][2].append(tokens)
    if stack:
        raise ValueError(f"{path} ends inside subcircuit '{names[stack[-1][0]]}'")
    return blocks


def current_path(kind, model, nodes):
    """Return the two nodes between which a device passes current, or nothing."""
    if (kind == "m" and len(nodes) > 2) or (kind == "x" and len(nodes) > 3 and MOS.fullmatch(model)):
        return (0, 2)
    if kind == "x" and len(nodes) > 1 and RESISTOR.fullmatch(model):
        return (0, 1)
    return ()


class ArgumentParser(argparse.ArgumentParser):
    """ArgumentParser that keeps exit code 2 for input errors."""

    def error(self, message):
        self.print_usage(sys.stderr)
        print(f"[ERROR] {message}", file=sys.stderr)
        sys.exit(3)


class Union:
    def __init__(self):
        self.parent = {}

    def find(self, x):
        self.parent.setdefault(x, x)
        while self.parent[x] != x:
            self.parent[x] = self.parent[self.parent[x]]
            x = self.parent[x]
        return x

    def union(self, a, b):
        ra, rb = self.find(a), self.find(b)
        if ra != rb:
            self.parent[ra] = rb

    def same(self, a, b):
        return self.find(a) == self.find(b)


def check(path, verbose=False, open_ports=()):
    """Return the list of problems found in one netlist."""
    problems = []
    blocks = subcircuits(path)
    if not blocks:
        raise ValueError(f"{path} has no subcircuit")
    own_cells = {cell for cell, _, _, _ in blocks}
    used_cells = {cell for _, _, elements, _ in blocks for t in elements if t[0][0] == "x"
                  for cell in nodes_of(t, True)[-1:]}
    for name, ports, elements, names in blocks:
        if not elements:
            # a black-box stub is instantiated somewhere
            if name not in used_cells:
                problems.append(f"{path}: subcircuit '{names[name]}' has {len(ports)} ports, but no "
                                f"element. The extraction is empty.")
            continue

        used, dc = set(), Union()
        for tokens in elements:
            nodes = nodes_of(tokens)
            used.update(nodes)
            # the third node of a resistor model, before or after its value
            if tokens[0][0] in TWO_NODE:
                used.update(t for t in tokens[3:] if t in ports)
            # only resistors carry DC current, capacitors do not
            if tokens[0][0] == "r" and len(nodes) == 2:
                dc.union(nodes[0], nodes[1])

        # device terminals on each net, nets being nodes joined through resistors
        terminals, far = {}, {}
        for tokens in elements:
            if tokens[0][0] not in ("r", "c"):
                nodes = nodes_of(tokens)
                model = tokens[len(nodes) + 1] if len(tokens) > len(nodes) + 1 else "?"
                for i, node in enumerate(nodes):
                    terminals.setdefault(dc.find(node), []).append((tokens[0], node, (model, i)))
                path_ends = () if model in own_cells else current_path(tokens[0][0], model, nodes)
                for i, j in zip(path_ends, reversed(path_ends)):
                    far[tokens[0], i] = dc.find(nodes[j])
        port_nets = {dc.find(port) for port in ports}
        # internal nets with one device terminal, or with the same one of several devices (the
        # bulk of all fingers): nothing drives them. The node between devices in series is driven
        # through them, also when the netlist names it the same end of each. In parallel, their
        # other ends share one net.
        loose = [t[0] for net, t in terminals.items()
                 if net not in port_nets and len({kind for _, _, kind in t}) == 1
                 and len({far.get((device, i)) for device, _, (_, i) in t}) < 2]

        for port in ports:
            if port in open_ports:
                continue
            shown, cell = names[port], names[name]
            if port not in used:
                problems.append(
                    f"{path}: subcircuit '{cell}' declares port '{shown}', but no element "
                    f"connects to it. Anything wired to this pin is left floating."
                )
                continue
            # extresist splits a net into <net>.t<n> and <net>.n<n> fragments. If those
            # fragments exist, the port has to reach at least one of them through resistors.
            frags = [n for n in used if n.startswith(port + ".")]
            if frags and not any(dc.same(port, f) for f in frags):
                problems.append(
                    f"{path}: subcircuit '{cell}' has {len(frags)} resistance fragments "
                    f"'{shown}.*', but none of them is connected to port '{shown}'."
                )
                continue
            # A port that reaches no device is fine by itself (the well or substrate of an
            # isolated device). With a loose device terminal next to it, the extraction has lost
            # a connection. A lost net that looks like an internal one is not found, see the
            # docstring.
            if loose and dc.find(port) not in terminals:
                problems.append(
                    f"{path}: port '{shown}' of subcircuit '{cell}' reaches no device, and "
                    f"nothing drives "
                    + ", ".join(f"node '{names[node]}' of {names[device]}" for device, node, _ in loose)
                    + ". The extraction has lost a connection."
                )

        if verbose:
            res = sum(1 for t in elements if t[0][0] == "r")
            print(f"    {names[name]}: {len(ports)} ports, {len(elements)} elements, "
                  f"{res} resistors, {len(used)} nodes")
    return problems


def main():
    parser = ArgumentParser(
        description="Check that every port of a PEX netlist is connected to the circuit. "
                    "It does not find a lost net that looks like an internal one: terminals of "
                    "different kinds share it, or it holds the same end of MOS or resistors whose "
                    "other ends lie on different nets (the tap of a divider, the tail of a "
                    "differential pair, a supply of several gates without their bulk).",
        epilog=EXIT_CODES)
    parser.add_argument("netlist", nargs="+", help="SPICE netlist(s) to check")
    parser.add_argument("--open-port", action="append", default=[], metavar="PORT",
                        help="port the layout leaves open on purpose, so it may reach no device, "
                             "also an unused pin next to terminals that float in the layout "
                             "(repeatable)")
    parser.add_argument("-v", "--verbose", action="store_true",
                        help="print the size of every subcircuit")
    args = parser.parse_args()

    problems, unreadable = [], 0
    open_ports = {p.lower() for p in args.open_port}
    for path in args.netlist:
        print(f"[INFO] Checking PEX netlist ports in {path} ...", flush=True)
        try:
            problems += check(path, args.verbose, open_ports)
        except (ValueError, OSError) as e:
            print(f"[ERROR] {e}", file=sys.stderr)
            unreadable += 1

    for problem in problems:
        print(f"[ERROR] {problem}", file=sys.stderr)
    if problems:
        print(f"[ERROR] {len(problems)} problem(s) found. The netlist is not usable for "
              f"simulation.", file=sys.stderr)
    if problems or unreadable:
        return 2 if unreadable else 1
    print("[INFO] All ports are connected.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
