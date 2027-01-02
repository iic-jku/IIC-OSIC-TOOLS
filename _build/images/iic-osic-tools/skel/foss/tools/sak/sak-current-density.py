#!/usr/bin/env python3
# ========================================================================
# DC current density of the wires and cuts of a layout against the PDK limits
#
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl and Simon Dorrer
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
# Usage: sak-current-density.py check [--json] [--max <n>] [-t <pdk>] [-c <cell>]
#                                     (-b <budget.yaml> | -v <view.yaml> [-s <state>] [--black-box <glob>...])
#                                     [--pixel <um>]
#                                     [--max-nodes <n>] [--warn <ratio>] [-w <workdir>] <layout>
#        sak-current-density.py view -o <view.yaml> --gds <gds> [--state <state>] --source <text> [--cell <cell>]
#                                    [-t <pdk>] (--data <file> | --current <pin>=<mA>... |
#                                    --sta-power <report> --supply <pin>=<V> --ground <pin>)
#
# This script uses KLayout (https://www.klayout.de), NumPy, SciPy and PyYAML.
# ========================================================================

"""Check the time-averaged DC current of the wires and cuts against the PDK limits.

``check`` takes the currents from a budget (``-b``, a chip, or a macro whose
cells carry its current) or from the current view of the layout itself (``-v``
and ``-s``, a macro) and judges each net in three stages:

  1. Floor: a net whose current is below the weakest single element of the PDK
     (one cut or one wire of minimum width) passes without geometry. DC current
     flows from higher to lower potential through every element but a source,
     so it never circulates, and no wire or cut carries more than the current
     fed into its net. The floor is exact.
  2. Screen: that current against the narrowest section of every wire and
     against every single cut. A net that passes is proven.
  3. Solve: a static resistive solve on a pixel mesh of the drawn metal (pads
     or source labels at 0 V, loads where they enter). The current summed over
     each wire cross-section is held against the limit for its width, and the
     worst single cut of each cut array against the limit per cut. The sections
     lie on the lines of the mesh. Where a neck or a corner between two lines can
     be above its limit, the mesh gets a line there. Contacts and
     the device layers (diffusion, poly) are not in the solve: the floor and the
     screen check the contacts, and a solved net counts the contacts its screen
     could not clear in a note.

Pads and IO cells (chip budgets):

  - Pads: a solved net lists the current through each of its pads (one per
    passivation opening), with the split between near and far pads, and the
    IO cell next to the pad (the stack's io_cells, the nearest within a
    quarter of the opening's size). The pad's limit is its current divided
    by the worst ratio between its opening and the far side of that IO cell
    (the bond pad's metal included), so the current it carries when that path
    reaches its limit with all loads scaled. A failing element there, whose
    metal the chip cannot change, asks for one more pad of the net. A net
    that passes at the floor or the screen passes at every pad, since no pad
    carries more than the net. The table also gives the largest IR drop inside
    that span, which bounds what the pad and its IO cell add to the drop at
    the loads.
  - Rated pins: IO cell pins with a published DC rating in the stack (the
    analog pad of IHP: 27 mA on pad, 0.6 mA on padres) are found by their
    labels in each instance and held against it, with the pad current from the
    solve or else the whole net current. A pin behind a series resistor (padres)
    on a net without any other source is that net's source and is rated, and
    above its rating, or where the IO cell's own wiring to it fails first, the
    net belongs on the pin without the resistor (pad). On a net with a pad or
    a named source the current through the resistor is not known and the pin
    is not rated.

A macro checked on its own knows the currents of its pins, not of its devices.
A net that reaches a diffusion or a resistor or inductor body can carry up to
the macro's whole supply current, any other net (gates, capacitor plates) the
current of its pins. Such nets get the floor and the screen, and a net the
screen cannot clear stays unresolved: its wiring is not checked, which a
warning at the top of the report says, naming the unresolved nets with a pin
current. A budget that gives the macro's cells their currents solves them.

Budget (YAML, paths relative to the budget file, currents in mA into the load):

  black_box: [<cell glob>, ...]        cells left out, their pin shapes stay
  keep: [<cell glob>, ...]             cells read although a black_box glob matches
  net_pins: [<cell glob>, ...]         black boxes whose pins are their whole net inside the cell
  views:                               macro current views, their cells become black boxes
    - {view: <view.yaml>, state: <state>}   state: needed only when the view has several
  nets:
    <label>:
      sources: [<label>, ...]          default: every pad of the net, else its pin shapes in the top cell
      loads:
        - {cells: [<glob>], exclude: [<glob>], pin: <pin or list>, current_ma: <mA>, source: <text>}
        - {cells: [<glob>], exclude: [<glob>], pin: <pin>, view: <view.yaml>, state: <state>}
        - {label: <label>, current_ma: <mA>, source: <text>}
  ir_drop:                             static IR drop limits, their nets are always solved
    - {supply: <label>, ground: <label>, cells: [<glob>], max_mv: <mV>, source: <text>}

A ``cells`` load is spread evenly over the black-box instances, and within an
instance over the nets its pin lands on, a ``label`` load enters at the label.
A load with a ``view`` instead of ``current_ma``
takes the current of its pin from the current view of the checked cell itself
(a macro's budget), which must belong to the layout checked. A named source is
the pad under its label, or else the label's point. A net without a pad, as in
a macro's budget, is fed where the pin shapes that the top cell draws overlap
its metal, each held at 0 V: there the parent's grid joins the macro, and the
parent's check takes the same shapes as one ideal node. So neither check
judges the current along a pin shape itself, a long pin stripe needs its whole
net current against its width by hand. A view's pin currents enter each
instance of its cell at the pin shapes of the pin, joined into one node (the
macro inside is taken as ideal). The pin shapes of a black box are named by the label inside them,
or by the labelled pin they connect to inside the cell. A ``net_pins`` cell is
a black box that takes instead every polygon of each pin's net inside the cell
as that pin, on all conductors and joined into one node per net of the cell
(two pins of one name that the cell does not join stay apart): for analog
cells whose label sits on a stub while their rails join the parent and the
abutting cells, so the rails inside the cell are not judged. Its ``cells``
loads enter those nodes, and a pin shape on no net of the cell takes no share.
A ``net_pins`` cell cannot have a view.

An ``ir_drop`` entry holds, at each load instance on its nets, the drop on
``supply`` plus the rise on ``ground`` against ``max_mv``: what the instance
loses of its supply. ``ground`` is optional (a limit on one net), ``cells``
limits the entry to the instances of those cells (a ``label`` load has no
instance and counts only in an entry without ``cells``), and every entry that
matches an instance applies, so a stricter entry for one macro stands beside
the chip-wide one. A load found on only one of the two nets (a ``label`` load,
or a cell without a load on the other net) is judged on that net alone, with a
warning. A net with a limit is solved even when it passes at the
floor or the screen, since only the solve gives voltages. The drop is the
static one of the time-averaged currents, from the sources of the net at 0 V:
the package and the board drop more, and inside a black box its own check
(a macro's budget) adds the macro's part.

``view`` writes a current view: per state the average current into each pin of
a cell (mA, into the cell positive), from a data file of ``<pin> <ampere>``
lines (as ngspice ``echo VDD $&ivdd > file`` writes them), from ``--current``
values, or from the total power of an OpenSTA ``report_power`` divided by the
supply voltage. A state is an operating mode of the cell (``default`` unless
``--state`` names it), writing the view again with another state adds it, and
``check`` and the budget name the state only when the view has several. The
view records a digest of the cell's GDS (SHA-256 of its records without the
time stamps). ``check`` refuses a view whose GDS has changed since, a macro
layout that is not the one of its view, and a chip whose copy of a macro
differs from the macro's GDS.

Outputs of ``check`` in the work directory (``-w``, default: current directory):
``<cell>_current_density.rpt`` and ``<cell>_current_density.lyrdb``.

Exit codes: 0 no element above its limit (unresolved nets are warnings), 1 an
element or an IR drop above its limit, 2 input missing, unreadable,
inconsistent or stale, 3 wrong usage (including a PDK without a metal stack).
"""

import bisect
import fnmatch
import gzip
import hashlib
import itertools
import math
import os
import re
import sys
import time
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import sak_json  # noqa: E402
import sak_tech  # noqa: E402

TOOL = "sak-current-density"

try:
    import numpy as np
    import scipy.sparse as sp
    import scipy.sparse.csgraph as csgraph
    import scipy.sparse.linalg as spla
    import yaml
    import sak_netgraph  # noqa: E402
    from sak_netgraph import pya  # noqa: E402
except ImportError as _exc:
    sak_json.fail(TOOL, f"missing Python module: {_exc}", "--json" in sys.argv[1:])

TILE_UM = 20.0  # the report keeps the worst section per conductor, direction and tile of this size
NECKS_MAX = 2000  # edge pairs per polygon after which the search for wider necks stops
NECK_RATIO = 0.5  # the estimate of its limit from which a neck gets a line in the mesh, or --warn if that is lower
SOLVE_DIGITS = 9  # decimals kept of a ratio or drop (mV): the solve leaves noise of about 1e-15 that differs by CPU


def solved_ratio(current_ma: float, limit_ma: float) -> float:
    """current / limit, rounded so that equal sections tie and a ratio at a threshold gets one verdict everywhere."""
    return round(current_ma / limit_ma, SOLVE_DIGITS)


class BudgetError(Exception):
    """A budget or view is missing, malformed, inconsistent with the layout, or stale."""


# --- limits ---------------------------------------------------------------------------------------------------------

def wire_limit(limit: dict, width_um):
    """The current limit (mA) of a wire section of the given width (scalar or array)."""
    width = np.asarray(width_um, dtype=float)
    value = limit["ma_per_um"] * width
    if limit.get("flat_ma") is not None:
        value = np.where(width <= limit["flat_um"], limit["flat_ma"], value)
    return value


def floor_ma(stack: dict) -> tuple[float, str]:
    """The current the weakest single element of the PDK carries, with a description."""
    best = (math.inf, "")
    for cut in stack["cuts"]:
        if cut.get("imax"):
            best = min(best, (cut["imax"], f"one {cut['name']}"))
    for cond in stack["conductors"]:
        if cond.get("limit"):
            value = float(wire_limit(cond["limit"], cond["min_width"]))
            best = min(best, (value, f"{cond['name']} of {cond['min_width']} um"))
    return best


# --- budget and views -----------------------------------------------------------------------------------------------

BUDGET_KEYS = {"black_box", "keep", "net_pins", "views", "nets", "ir_drop"}
NET_KEYS = {"sources", "loads"}
LOAD_KEYS = {"cells", "exclude", "pin", "label", "current_ma", "source", "view", "state"}
IR_KEYS = {"supply", "ground", "cells", "max_mv", "source"}


def check_keys(where: str, mapping, allowed: set) -> None:
    """Refuse a key a budget does not know (a typo would leave a load out unnoticed), keys starting with _ are free."""
    if not isinstance(mapping, dict):
        raise BudgetError(f"{where} is not a mapping")
    unknown = sorted(str(k) for k in mapping if str(k) not in allowed and not str(k).startswith("_"))
    if unknown:
        raise BudgetError(f"{where}: unknown key {', '.join(unknown)} (known: {', '.join(sorted(allowed))})")


def number(value, where: str) -> float:
    if isinstance(value, bool):  # YAML reads true as a boolean, which float() would take as 1
        raise BudgetError(f"{where}: {value!r} is not a number")
    try:
        result = float(value)
    except (TypeError, ValueError):
        raise BudgetError(f"{where}: {value!r} is not a number") from None
    if not math.isfinite(result):
        raise BudgetError(f"{where}: {value!r} is not a finite number")
    return result


def names(value, where: str) -> list[str]:
    """A glob or name, or a list of them, as a list of strings."""
    if value is None:
        return []
    if isinstance(value, (str, int, float)):
        return [str(value)]
    if isinstance(value, list):
        return [str(v) for v in value]
    raise BudgetError(f"{where}: expected a name or a list of names, got {value!r}")


def read_yaml(path: str) -> dict:
    try:
        with open(path, encoding="utf-8") as fh:
            data = yaml.safe_load(fh)
    except OSError as exc:
        raise BudgetError(f"cannot read {path}: {exc.strerror}") from exc
    except yaml.YAMLError as exc:
        raise BudgetError(f"{path} is not valid YAML: {exc}") from exc
    if not isinstance(data, dict):
        raise BudgetError(f"{path} does not hold a mapping")
    return data


def gds_digest(path: str) -> str:
    """SHA-256 of the records of a GDS file (gzipped or not) without the time stamps of BGNLIB and BGNSTR.

    A layout written again with the same content keeps its digest, although every write stamps the time. A file
    that is no GDS stream is hashed as a whole.
    """
    try:
        with (gzip.open if path.endswith(".gz") else open)(path, "rb") as fh:
            data = fh.read()
    except (OSError, EOFError) as exc:
        raise BudgetError(f"cannot read {path}: {exc}") from exc
    digest = hashlib.sha256()
    pos = 0
    while pos + 4 <= len(data):
        length, rtype = int.from_bytes(data[pos:pos + 2], "big"), data[pos + 2]
        if length < 4 or pos + length > len(data) or (pos == 0 and rtype != 0x00):
            return hashlib.sha256(data).hexdigest()  # no HEADER record first, or a broken record
        # BGNLIB (0x01) and BGNSTR (0x05) carry only the modification and access times
        digest.update(data[pos + 2:pos + 4] if rtype in (0x01, 0x05) else data[pos:pos + length])
        pos += length
        if rtype == 0x04:  # ENDLIB, padding may follow
            return digest.hexdigest()
    return hashlib.sha256(data).hexdigest()


def stack_layers(stack: dict) -> set:
    """The layers that make up the conductors, device bodies and cuts of a stack (not pins, labels or markers)."""
    layers = set()
    for item in stack["conductors"] + stack["cuts"]:
        for key in ("layers", "minus", "body", "metal_body", "and_layers", "terminal_with"):
            layers.update(tuple(spec) for spec in item.get(key) or [])
    return layers


def flat_digest(layout, cell, layers: set) -> str:
    """SHA-256 of the merged polygons on the given layers of a cell and everything below it, whatever the cell names."""
    digest = hashlib.sha256()
    infos = sorted((layout.get_info(li).layer, layout.get_info(li).datatype, li) for li in layout.layer_indexes()
                   if (layout.get_info(li).layer, layout.get_info(li).datatype) in layers)
    for layer, datatype, li in infos:
        region = pya.Region(pya.RecursiveShapeIterator(layout, cell, li))
        if region.is_empty():
            continue
        digest.update(f"{layer}/{datatype}\n".encode())
        for text in sorted(str(p.to_dtype(layout.dbu)) for p in region.merged().each()):
            digest.update(text.encode() + b"\n")
    return digest.hexdigest()


def load_from_view(load: dict, base: str, layout: str, where: str) -> str:
    """Give a budget load the current of its pin in the current view of the checked cell, return the view's path."""
    if "current_ma" in load:
        raise BudgetError(f"{where}: give current_ma or view, not both")
    if "state" in load and not isinstance(load["state"], str):
        raise BudgetError(f"{where}: state {load['state']!r} is not text, quote it")
    pins = names(load.get("pin"), f"{where}, pin")
    if len(pins) != 1:
        raise BudgetError(f"{where}: a load with a view names one pin")
    path = os.path.join(base, str(load["view"]))
    view = read_view(path, load.get("state"))
    if gds_digest(layout) != view["digest"]:
        raise BudgetError(f"{where}: view {path} was written for {view['gds']}, not for {layout}")
    if pins[0] not in view["pins"]:
        raise BudgetError(f"{where}: view {path} has no pin {pins[0]}")
    load["current_ma"] = view["pins"][pins[0]]
    load.setdefault("source", view["source"])
    return path


def read_view(path: str, state: str | None) -> dict:
    """A current view and one of its states (None: its only state), after checking that its GDS is unchanged."""
    view = read_yaml(path)
    for key in ("cell", "gds", "gds_digest", "states"):
        if key not in view:
            raise BudgetError(f"{path} has no '{key}', write it with '{TOOL}.py view'")
    states = view["states"] or {}
    if not isinstance(states, dict) or not all(isinstance(k, str) for k in states):
        raise BudgetError(f"{path}: the state names must be text, write the view again")
    if state is None:
        if len(states) != 1:
            raise BudgetError(f"{path} has {len(states)} states ({', '.join(map(str, states))}), name one")
        state = next(iter(states))
    if state not in states:
        raise BudgetError(f"{path} has no state '{state}' (states: {', '.join(states)})")
    gds = os.path.normpath(os.path.join(os.path.dirname(path), str(view["gds"])))
    if gds_digest(gds) != view["gds_digest"]:
        raise BudgetError(f"{path} is stale: {gds} changed since the view was written, write the view again")
    entry = states[state]
    if not isinstance(entry, dict) or not isinstance(entry.get("pins_ma") or {}, dict):
        raise BudgetError(f"{path}: state {state} needs a mapping with pins_ma")
    pins = {str(k): number(v, f"{path}, state {state}, pin {k}") for k, v in (entry.get("pins_ma") or {}).items()}
    return {"path": path, "cell": str(view["cell"]), "state": state, "pins": pins, "gds": gds,
            "digest": view["gds_digest"],
            "source": f"{os.path.basename(path)} state {state}: {entry.get('source', 'no source given')}"}


# --- the nets to judge ----------------------------------------------------------------------------------------------

class Injection:
    """Current entering a net (mA, into the net positive) at a terminal.

    kind ``ideal``: one node joining the pieces under ``polys``, ``spread``: over the pieces under ``polys`` by
    area, ``point``: at the piece under ``point``. ``polys`` holds (node, polygon) pairs. ``inst`` is the black-box
    instance the current enters (None for a label), which pairs its loads on a supply and a ground net.
    """

    def __init__(self, kind, ma, node, what, source, polys=None, point=None, inst=None):
        self.kind, self.ma, self.node, self.what, self.source = kind, ma, node, what, source
        self.polys = polys or []
        self.point = point
        self.inst = inst

    def box(self, half: int):
        """The bounding box of where the current enters, a point grown by half."""
        if self.point is not None:
            x, y = self.point
            return pya.Box(x - half, y - half, x + half, y + half)
        found = pya.Box()
        for _node, poly in self.polys:
            found += poly.bbox()
        return found


class Case:
    """One net to judge, with its loads and sources, or with a bound on its current (a macro on its own)."""

    def __init__(self, net):
        self.net = net
        self.injections: list[Injection] = []
        self.sources: list[tuple] = []  # (node, region or None, point or None, name)
        self.pin_sources: set[int] = set()  # entries of sources that are pin shapes of the top cell, not pads
        self.placed = True
        self.bound = None
        self.pin_ma = None  # the current of the macro's pins on the net (a macro on its own)
        self.source_list: list[str] = []
        self.status = ""
        self.stage = ""
        self.rows: list[dict] = []
        self.notes: list[str] = []
        self.ir_mv: dict[str, float] = {}
        self.ir_at: dict = {}  # per load instance (or label load): its worst drop in mV and that injection
        self.ir_needed = False  # an ir_drop limit names the net, so it is solved even when the screen passes
        self.source_ma: list[float] = []  # per entry of sources, after a solve
        self.pad_spans: list[dict] = []  # per pad source: its IO cell and the span from its opening to the cell
        self.span_worst: list = []  # per pad span: the worst row inside it, from the unreduced rows of the solve
        self.span_drop_mv: list = []  # per pad span: the largest drop inside it
        self.series_fed = False  # the net's only sources are series pins of IO cells (padres)
        self.pads: list[dict] = []

    @property
    def total_ma(self) -> float:
        if self.bound is not None:
            return self.bound
        pos = sum(i.ma for i in self.injections if i.ma > 0)
        neg = -sum(i.ma for i in self.injections if i.ma < 0)
        return max(pos, neg)

    def source_texts(self) -> list[str]:
        seen = list(self.source_list)
        for inj in self.injections:
            if inj.source not in seen:
                seen.append(inj.source)
        return seen


def nets_by_label(ext) -> dict:
    """{label: [net]}. A label on several nets keeps the nets it names, if any: a cell placed twice carries its own
    labels into both copies, and a label of a higher cell names the other copy's net."""
    found = defaultdict(list)
    for net in ext.nets:
        for name in set(net.labels):
            found[name].append(net)
    for name, nets in found.items():
        named = [net for net in nets if name in net.name.split(",")]
        if named:
            found[name] = named
    return found


def instance_pins(ext) -> dict:
    """{instance: {pin name: [pin index]}}"""
    pins = defaultdict(lambda: defaultdict(list))
    for p, pin in enumerate(ext.pins):
        pins[pin[0]][pin[1]].append(p)
    return pins


def default_sources(ext, case) -> None:
    for p in case.net.pads:
        node, area = ext.pads[p]
        labels = sorted({lab[0] for lab in ext.labels if lab[4] == node})
        case.sources.append((node, area, None, ",".join(labels) or "pad"))


def named_sources(ext, case, wanted: list) -> None:
    openings = defaultdict(list)  # node: its pad indices
    for p in case.net.pads:
        openings[ext.pads[p][0]].append(p)
    taken = set()
    for text, _ci, x, y, node, _depth in ext.labels:
        if text in wanted and node >= 0 and ext.node_net[node] == case.net.index:
            if node in openings:
                # the opening under the label, or every opening of the polygon if the label sits beside them, each
                # its own source so that the pad table splits them
                own = [p for p in openings[node] if ext.pads[p][1].bbox().contains(pya.Point(x, y))]
                for p in own or openings[node]:
                    if p not in taken:
                        taken.add(p)
                        case.sources.append((node, ext.pads[p][1], None, text))
            else:
                case.sources.append((node, None, (x, y), text))


def top_pin_shapes(ext) -> dict:
    """{conductor: region} of the pin shapes drawn in the top cell itself."""
    found = {}
    for ci, cond in enumerate(ext.conductors):
        spec = cond.get("pin")
        li = ext.layout.find_layer(spec[0], spec[1]) if spec else None
        if li is None:
            continue
        region = pya.Region()
        for shape in ext.top.shapes(li).each(pya.Shapes.SBoxes | pya.Shapes.SPolygons | pya.Shapes.SPaths):
            region.insert(shape.polygon)
        if not region.is_empty():
            found[ci] = region
    return found


def pin_sources(ext, case, pins: dict) -> None:
    """A net without a pad is fed at the top cell's pin shapes on it (a macro), each overlap with its metal a source."""
    own = []
    for ci, region in pins.items():
        metal = pya.Region([ext.node_poly[n] for n in case.net.nodes if ext.node_cond[n] == ci])
        for piece in (metal & region).each_merged():
            node = ext.index[ci].find(*sak_netgraph.inner_point(piece))
            if node >= 0:
                own.append((node, piece))
    for node, piece in own:
        case.pin_sources.add(len(case.sources))
        case.sources.append((node, pya.Region(piece), None, f"pin of {ext.top.name}"))
    if own:
        case.notes.append(f"fed at its {len(own)} pin shapes in {ext.top.name}, each held at 0 V")


def series_sources(case, rated: list) -> None:
    """A net behind the series resistor of an IO cell (padres) has no pad: its current leaves through that pin."""
    for pin in rated:
        if pin["series"] and pin["net"] == case.net.index:
            case.sources.append((pin["node"], None, pin["point"], f"{pin['cell']}/{pin['pin']}"))
            case.series_fed = True


# --- IO cells -------------------------------------------------------------------------------------------------------

def cell_instances(ext, cells: set) -> list[tuple]:
    """(cell name, box, transformation) of every instance of these cells below the top cell, in top coordinates."""
    found = []
    if not cells:
        return found
    it = pya.RecursiveInstanceIterator(ext.layout, ext.top)
    it.targets = sorted(cells)
    while not it.at_end():
        full = it.trans() * it.inst_trans()
        cell = it.inst_cell()
        found.append((cell.name, cell.bbox().transformed(full), full))
        it.next()
    return found


def io_cells(ext) -> list[tuple]:
    """(cell name, box) of each instance of the stack's IO cells that the extraction reads (not a black box)."""
    pattern = ext.stack.get("io_cells")
    if not pattern:
        return []
    cells = {ci for ci in ext.top.called_cells()
             if ci not in ext.black_box and fnmatch.fnmatchcase(ext.layout.cell(ci).name, pattern)}
    return [(name, box) for name, box, _trans in cell_instances(ext, cells)]


def rated_pins(ext) -> list[dict]:
    """IO cell pins with a published rating, one entry per instance and net under the pin's labels in the cell."""
    found = []
    called = set(ext.top.called_cells())
    for rating in ext.stack.get("pin_ratings") or []:
        cell = ext.layout.cell(rating["cell"])
        if cell is None or cell.cell_index() not in called or cell.cell_index() in ext.black_box:
            continue
        spots = []
        for ci, cond in enumerate(ext.conductors):
            for spec in (cond.get("label"), cond.get("pin")):
                li = ext.layout.find_layer(*spec) if spec else None
                if li is None:
                    continue
                for shape in cell.shapes(li).each(pya.Shapes.STexts):
                    if shape.text_string == rating["pin"]:
                        spots.append((ci, shape.text.x, shape.text.y))
        for _name, box, trans in cell_instances(ext, {cell.cell_index()}):
            nets = {}
            for ci, x, y in spots:
                p = trans * pya.Point(x, y)
                n = ext.index[ci].find(p.x, p.y)
                if n >= 0 and ext.node_net[n] >= 0:
                    nets.setdefault(ext.node_net[n], (n, (p.x, p.y)))
            for k, (n, point) in nets.items():
                found.append(dict(rating, net=k, node=n, point=point, box=box))
    return found


def box_gap(a, b) -> float:
    """The distance between two boxes, 0 if they touch or overlap."""
    dx = max(0, a.left - b.right, b.left - a.right)
    dy = max(0, a.bottom - b.top, b.bottom - a.top)
    return math.hypot(dx, dy)


def pad_cell(box, ios: list):
    """The IO cell next to a pad opening: the nearest within a quarter of the opening's size (the opening sits
    inside the pad metal, a few um from the cell the pad abuts), None if there is none."""
    near = [(box_gap(box, b), n, b) for n, b in ios]
    near = [x for x in near if x[0] <= min(box.width(), box.height()) / 4]
    return min(near, key=lambda x: x[0])[1:] if near else None


def pad_spans(case, ios: list) -> list[dict]:
    """Per pad source: its IO cell and the span from its opening to the far side of that cell, which covers the bond
    pad's own metal (it can be the weaker part). Known before the solve, so that the solve keeps each span's worst."""
    spans = []
    for k, (_node, region, _point, name) in enumerate(case.sources):
        if region is None or k in case.pin_sources:
            continue
        box = region.bbox()
        cell = pad_cell(box, ios)
        spans.append({"source": k, "name": name, "box": box, "cell": cell, "span": cell[1] + box if cell else None})
    return spans


def pad_table(case) -> list[dict]:
    """Per pad of a solved net: its current, its IO cell and the current at which the worst element of its span
    reaches its limit (all loads scaled, which scales every current of the solve alike)."""
    if not case.source_ma:
        return []
    pads = []
    for k, pad in enumerate(case.pad_spans):
        ma = case.source_ma[pad["source"]]
        worst = case.span_worst[k] if k < len(case.span_worst) else None
        drop = case.span_drop_mv[k] if k < len(case.span_drop_mv) else None
        pads.append(dict(pad, current_ma=ma, worst=worst, drop_mv=drop,
                         limit_ma=ma / worst["ratio"] if worst and worst["ratio"] > 0 else None))
    return pads


def rate_pins(ext, case, rated: list) -> None:
    """Hold the current of each rated IO cell pin on the net against its rating."""
    if not case.injections:
        return
    for pin in rated:
        if pin["net"] != case.net.index:
            continue
        if pin["series"] and not case.series_fed:
            # the current through the resistor follows from what feeds the other side: nothing when the chip joins
            # the pin to its own pad, unknown when the net has another source
            own_pad = any(q["net"] == case.net.index and q["box"] == pin["box"] and not q["series"] for q in rated)
            pin["skip"] = "no DC (joined to its own pad)" if own_pad else "not rated (the net has another source)"
            continue
        ma, how = case.total_ma, "the net's whole current"
        if not pin["series"]:
            own = [p for p in case.pads if p["cell"] and p["cell"][1] == pin["box"]]
            if own:
                ma, how = own[0]["current_ma"], "its pad's current from the solve"
        half = ext.to_dbu(0.5)
        x, y = pin["point"]
        row = {"element": "pin", "layer": f"{pin['cell']}/{pin['pin']}", "width_um": None, "cuts": None,
               "current_ma": ma, "limit_ma": pin["limit_ma"], "ratio": solved_ratio(ma, pin["limit_ma"]),
               "box": pya.Box(x - half, y - half, x + half, y + half)}
        case.rows.append(row)
        pin["case"], pin["row"] = case, row
        if row["ratio"] <= 1.0:
            continue
        case.status = "fail"
        at = f"({x * ext.dbu:.2f}, {y * ext.dbu:.2f})"
        if pin["series"]:
            direct = [r["pin"] for r in ext.stack["pin_ratings"] if r["cell"] == pin["cell"] and not r["series"]]
            case.notes.append(f"{row['layer']} at {at} carries {ma:.3f} mA ({how}), above its rating of "
                              f"{pin['limit_ma']} mA: it sits behind a series resistor, connect the net to "
                              f"{'/'.join(direct) or 'the pin without it'} instead")
        else:
            case.notes.append(f"{row['layer']} at {at} carries {ma:.3f} mA ({how}), above its rating of "
                              f"{pin['limit_ma']} mA: spread the current over more pads")


def hint_io_cell(ext, case, ios: list) -> None:
    """A failing element in a pad or its IO cell cannot be widened by the chip, the net needs another pad."""
    if case.status != "fail":
        return
    spans = [(p["cell"][0], p["span"]) for p in case.pad_spans if p["span"] is not None] + ios
    # the worst failing element inside a pad or IO cell, also when something worse fails elsewhere
    inside = []
    for r in case.rows:
        if r["element"] in ("wire", "cut") and r["ratio"] > 1.0:
            cell = next((n for n, b in spans if b.contains(r["box"].center())), None)
            if cell:
                inside.append((r["ratio"], r, cell))
    if not inside:
        return
    _ratio, worst, cell = max(inside, key=lambda x: x[0])
    c = worst["box"].center()
    where = (f"the worst element ({worst['layer']} at ({c.x * ext.dbu:.2f}, {c.y * ext.dbu:.2f}), ratio "
             f"{worst['ratio']:.2f}) lies in a pad or IO cell {cell}, whose metal the chip cannot change")
    if case.series_fed:
        # no pad of its own: the current leaves through a series pin, whose path in the cell is the limit
        case.notes.append(where + ": the net has no pad and leaves through a series pin, move it to the pin "
                          "without the resistor")
    else:
        case.notes.append(where + ": add a pad of this net")


def check_views_against_chip(ext, views: list) -> list[str]:
    """Refuse a chip whose copy of a macro differs from the GDS the macro's view was written for.

    The copies are compared on the conductors, device bodies and cuts only: the chip reads a black box by its pin
    shapes, and its currents follow from its devices and wiring, not from its markers.
    """
    warnings = []
    layers = stack_layers(ext.stack)
    for view in views:
        cell = ext.layout.cell(view["cell"])
        if cell is None:
            # a renamed copy (KLayout writes cell$1 on a clash) would drop the macro's current unnoticed
            raise BudgetError(f"view {view['path']}: no cell {view['cell']} in the layout")
        macro_layout = sak_netgraph.read_layout(view["gds"])
        macro = sak_netgraph.pick_top(macro_layout, view["cell"], view["gds"])
        if flat_digest(ext.layout, cell, layers) != flat_digest(macro_layout, macro, layers):
            raise BudgetError(f"the layout holds another version of {view['cell']} than {view['gds']}, build the "
                              f"chip with the macro again or write the view for the macro the chip holds")
    return warnings


def build_budget_cases(ext, budget: dict, views: list, rated: list) -> tuple[list, list, list]:
    """Cases from a budget: the nets named in it and the nets the views' pins reach. Also the pad nets left out."""
    cases = {}
    warnings = []
    split_pins = []  # pins whose shapes land on nets the chip metal does not join
    by_label = nets_by_label(ext)
    inst_pins = instance_pins(ext)

    def case_of(net):
        if net.index not in cases:
            cases[net.index] = Case(net)
        return cases[net.index]

    for view in views:
        if view["cell"] in ext.net_pin_cells:
            # a view joins all shapes of a pin into one node, which would short rails the cell does not join
            raise BudgetError(f"view {view['path']}: {view['cell']} is a net_pins cell, give it cells loads instead")
        instances = [k for k, (name, _t) in enumerate(ext.bb_instances) if name == view["cell"]]
        if not instances:
            raise BudgetError(f"view {view['path']}: no instance of {view['cell']} in the layout")
        for k in instances:
            for pin, ma in view["pins"].items():
                indexes = [p for p in inst_pins[k].get(pin, []) if ext.pins[p][4] >= 0]
                if not indexes:
                    raise BudgetError(f"view {view['path']}: pin {pin} not found on {view['cell']} (pin shapes "
                                      f"named by a label inside them or by the labelled pin they connect to)")
                by_net = defaultdict(list)
                for p in indexes:
                    by_net[ext.node_net[ext.pins[p][4]]].append(p)
                parts = []
                for k_net, group in by_net.items():
                    inj = Injection("ideal", -ma, ext.pins[group[0]][4], f"{view['cell']}/{pin}", view["source"],
                                    polys=[(ext.pins[p][4], ext.pins[p][3]) for p in group], inst=k)
                    case_of(ext.nets[k_net]).injections.append(inj)
                    parts.append((k_net, inj))
                if len(parts) > 1:
                    split_pins.append((f"pin {pin} of {view['cell']}", parts))

    nets_spec = budget.get("nets") or {}
    check_keys("budget nets", nets_spec, set(map(str, nets_spec)))
    for name, spec in nets_spec.items():
        nets = by_label.get(str(name))
        if not nets:
            raise BudgetError(f"budget net {name}: no net carries this label")
        if len(nets) > 1:
            warnings.append(f"budget net {name}: the label sits on {len(nets)} nets that metal does not join, "
                            f"each is checked on its own")
        spec = spec or {}
        check_keys(f"budget net {name}", spec, NET_KEYS)
        here = [case_of(net) for net in nets]
        if spec.get("sources"):
            wanted = names(spec["sources"], f"budget net {name}, sources")
            for case in here:
                named_sources(ext, case, wanted)
            if not any(case.sources for case in here):
                raise BudgetError(f"budget net {name}: none of the sources {wanted} is a label on it")
        loads = spec.get("loads") or []
        if not isinstance(loads, list):
            raise BudgetError(f"budget net {name}: loads must be a list")
        for load in loads:
            add_budget_load(ext, here, load, name, inst_pins)

    top_pins = None
    for case in cases.values():
        if not case.sources:
            default_sources(ext, case)
        if not case.sources:
            series_sources(case, rated)
        if not case.sources:
            if top_pins is None:
                top_pins = top_pin_shapes(ext)
            pin_sources(ext, case, top_pins)
    # a part of a pin on a net without a source is fed by the macro itself and carries no chip current, every part
    # on a net with a source may take the whole current
    for what, parts in split_pins:
        fed = [(k, inj) for k, inj in parts if cases[k].sources]
        if not fed:
            continue
        for k, inj in parts:
            if not cases[k].sources:
                cases[k].injections.remove(inj)
        if len(fed) > 1:
            warnings.append(f"{what} lands on {len(fed)} nets with a source that the chip metal does not join, "
                            f"each gets the whole current")
    for k in [k for k, case in cases.items() if not case.injections and not case.sources]:
        del cases[k]
    for case in cases.values():
        if not case.injections:
            warnings.append(f"net {case.net.name}: the budget names it but gives it no load")
    budgeted = set(cases)
    left_out = sorted({ext.nets[ext.node_net[node]].name for node, _area in ext.pads
                       if ext.node_net[node] not in budgeted})
    return list(cases.values()), left_out, warnings


def add_budget_load(ext, cases: list, load: dict, net_name, inst_pins) -> None:
    where = f"budget net {net_name}, a load"
    check_keys(where, load, LOAD_KEYS)
    if "current_ma" not in load:
        raise BudgetError(f"{where} has no current_ma")
    ma = number(load["current_ma"], f"{where}, current_ma")
    source = str(load.get("source", "no source given"))
    by_index = {case.net.index: case for case in cases}
    if "label" in load:
        hits = [lab for lab in ext.labels if lab[0] == str(load["label"]) and lab[4] >= 0
                and ext.node_net[lab[4]] in by_index]
        if not hits:
            raise BudgetError(f"{where}: label {load['label']} is not on this net")
        _t, _ci, x, y, node, _depth = hits[0]
        by_index[ext.node_net[node]].injections.append(
            Injection("point", -ma, node, f"label {load['label']}", source, point=(x, y)))
        return
    patterns = names(load.get("cells"), f"{where}, cells")
    excludes = names(load.get("exclude"), f"{where}, exclude")
    pins = names(load.get("pin"), f"{where}, pin")
    if not patterns or not pins:
        raise BudgetError(f"{where} needs 'label', or 'cells' and 'pin'")
    members = []
    for k, (cell, _trans) in enumerate(ext.bb_instances):
        if not any(fnmatch.fnmatchcase(cell, p) for p in patterns) or \
                any(fnmatch.fnmatchcase(cell, e) for e in excludes):
            continue
        net_pins = cell in ext.net_pin_cells
        by_net = defaultdict(list)
        for pin in pins:
            for p in inst_pins[k].get(pin, []):
                node = ext.pins[p][4]
                if net_pins and ext.pin_inner_net[p] < 0:
                    continue  # on no net of the cell, so no device draws through it
                if node >= 0 and ext.node_net[node] in by_index:
                    by_net[(ext.node_net[node], ext.pin_inner_net[p])].append(p)
        if by_net:
            members.append((k, cell, list(by_net.values())))
    if not members:
        raise BudgetError(f"{where}: no black-box instance of {patterns} has pin {'/'.join(pins)} on this net")
    share = ma / len(members)
    for k, cell, groups in members:
        for group in groups:
            node = ext.pins[group[0]][4]
            by_index[ext.node_net[node]].injections.append(Injection(
                "ideal" if cell in ext.net_pin_cells else "spread", -share / len(groups), node,
                f"{cell}/{'+'.join(pins)}", source, polys=[(ext.pins[p][4], ext.pins[p][3]) for p in group], inst=k))


def load_matches(ext, inj, cells: list) -> bool:
    """Whether an ir_drop entry with these cell globs covers a load, every load when it names none."""
    if not cells:
        return True
    return inj.inst is not None and any(fnmatch.fnmatchcase(ext.bb_instances[inj.inst][0], p) for p in cells)


def ir_limits(ext, budget: dict, cases: list) -> list[dict]:
    """The ir_drop entries of a budget with the cases of their nets, which they mark to be solved."""
    entries = budget.get("ir_drop") or []
    if not isinstance(entries, list):
        raise BudgetError("budget ir_drop must be a list")
    by_label = nets_by_label(ext)
    by_index = {case.net.index: case for case in cases}
    limits = []
    for n, entry in enumerate(entries, 1):
        where = f"budget ir_drop, entry {n}"
        check_keys(where, entry, IR_KEYS)
        if "supply" not in entry or "max_mv" not in entry:
            raise BudgetError(f"{where} needs supply and max_mv")
        max_mv = number(entry["max_mv"], f"{where}, max_mv")
        if max_mv <= 0:
            raise BudgetError(f"{where}: max_mv must be positive")
        nets = {}
        for role in ("supply", "ground"):
            if role in entry:
                name = str(entry[role])
                here = [by_index[net.index] for net in by_label.get(name, []) if net.index in by_index]
                if not here:
                    raise BudgetError(f"{where}: {role} {name} is no net the budget checks")
                nets[role] = (name, here)
        # two labels of one net would add its drop twice
        if "ground" in nets and {id(c) for c in nets["ground"][1]} & {id(c) for c in nets["supply"][1]}:
            raise BudgetError(f"{where}: supply and ground are the same net")
        cells = names(entry.get("cells"), f"{where}, cells")
        cases_in = [case for _name, here in nets.values() for case in here]
        # a glob that matches nothing would pass unnoticed
        if not any(load_matches(ext, inj, cells) for case in cases_in for inj in case.injections):
            raise BudgetError(f"{where}: no load {'of ' + ' '.join(cells) + ' ' if cells else ''}on "
                              f"{' or '.join(name for name, _here in nets.values())}")
        for case in cases_in:
            case.ir_needed = True
        limits.append({"supply": nets["supply"][0], "ground": nets["ground"][0] if "ground" in nets else None,
                       "cases": {role: here for role, (_name, here) in nets.items()}, "cells": cells,
                       "max_mv": max_mv, "source": str(entry.get("source", "no source given"))})
    return limits


def judge_ir(ext, limits: list) -> list[str]:
    """The worst load instance of each limit: its drop on the supply plus its rise on the ground, from the solves.
    Returns a warning per limit with a ground that holds loads found on one of its nets only."""
    half = ext.to_dbu(0.5)
    warnings = []
    for n, lim in enumerate(limits, 1):
        per_load = {}  # supply mV, ground mV, and the injection of each
        for i, role in enumerate(("supply", "ground")):
            for case in lim["cases"].get(role, []):
                for key, (mv, inj) in case.ir_at.items():
                    if load_matches(ext, inj, lim["cells"]):
                        entry = per_load.setdefault(key, [0.0, 0.0, None, None])
                        if entry[2 + i] is None or mv > entry[i]:
                            entry[i], entry[2 + i] = mv, inj
        if lim["ground"]:
            # a label load has no instance, and a cell may draw on one net only: their sum holds one net
            alone = [e for e in per_load.values() if e[2] is None or e[3] is None]
            if alone:
                names_alone = sorted({(e[2] or e[3]).what for e in alone})
                warnings.append(f"ir_drop entry {n}: {len(alone)} loads sit on only one of {lim['supply']} and "
                                f"{lim['ground']}, so their sum holds that net alone: " + ", ".join(names_alone[:5]))
        sup, gnd, inj_s, inj_g = max(per_load.values(), key=lambda e: e[0] + e[1])
        inj = inj_s or inj_g
        box = pya.Box()
        for one in (inj_s, inj_g):
            if one is not None:
                box += one.box(half)
        lim.update(supply_mv=sup, ground_mv=gnd, sum_mv=sup + gnd, ratio=(sup + gnd) / lim["max_mv"], box=box,
                   load=ext.bb_instances[inj.inst][0] if inj.inst is not None else inj.what,
                   verdict="fail" if sup + gnd > lim["max_mv"] else "pass")
    return warnings


def build_view_cases(ext, view: dict) -> list:
    """Cases of a macro checked on its own, each net with a bound on its current."""
    into = sum(v for v in view["pins"].values() if v > 0)
    out = -sum(v for v in view["pins"].values() if v < 0)
    total = max(into, out)
    pin_ma = defaultdict(float)
    by_label = nets_by_label(ext)
    for pin, ma in view["pins"].items():
        nets = by_label.get(pin)
        if not nets:
            raise BudgetError(f"view {view['path']}: no net carries the pin label {pin}")
        for net in nets:
            pin_ma[net.index] += abs(ma)
    cases = []
    # device terminals that pass DC current: the diffusion and the resistor and inductor bodies
    dc_names = {c["name"] for c in ext.conductors if c.get("dc_terminal")} | {"body"}
    for net in ext.nets:
        terms = {t for n in net.nodes for t in ext.node_terms.get(n, ())}
        dc = any(kind == "device" and name in dc_names for kind, name in terms)
        if not dc and net.index not in pin_ma:
            continue  # gates and capacitor plates only, without a pin: no DC current
        case = Case(net)
        case.placed = False
        case.bound = total if dc else pin_ma[net.index]
        case.pin_ma = pin_ma.get(net.index)
        case.source_list = ["the macro's whole current (a DC path to its devices)" if dc else "its pins' current"]
        cases.append(case)
    return cases


# --- stage 2: screen ------------------------------------------------------------------------------------------------

def cut_arrays(ext, cuts: list) -> list[list[int]]:
    """Group cuts of one cut layer between the same two polygons into arrays of neighbors within two pitches."""
    groups = defaultdict(list)
    for c in cuts:
        groups[(ext.cut_spec[c], ext.cut_lower[c], ext.cut_upper[c])].append(c)
    arrays = []
    for (k, _lo, _up), members in groups.items():
        spec = ext.cut_specs[k]
        reach = ext.to_dbu(2 * (spec["size"] + spec["space"]) if spec.get("size") else 1.0)
        parent = {c: c for c in members}

        def find(a):
            while parent[a] != a:
                parent[a] = parent[parent[a]]
                a = parent[a]
            return a

        buckets = defaultdict(list)
        for c in members:
            x, y = ext.cut_center[c]
            buckets[(x // reach, y // reach)].append(c)
        for (bx, by), here in buckets.items():
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    for d in buckets.get((bx + dx, by + dy), ()):
                        for c in here:
                            if c < d:
                                x1, y1 = ext.cut_center[c]
                                x2, y2 = ext.cut_center[d]
                                if abs(x1 - x2) <= reach and abs(y1 - y2) <= reach:
                                    parent[find(c)] = find(d)
        clusters = defaultdict(list)
        for c in members:
            clusters[find(c)].append(c)
        arrays.extend(clusters.values())
    return arrays


def screen(ext, case, current_ma: float) -> list[dict]:
    """The elements of the net that cannot carry the whole net current (empty: the net passes)."""
    failures = []
    by_cond = defaultdict(list)
    for n in case.net.nodes:
        by_cond[ext.node_cond[n]].append(n)
    for ci, nodes in by_cond.items():
        cond = ext.conductors[ci]
        limit = cond.get("limit")
        if not limit:
            continue
        if limit.get("flat_ma") is not None and current_ma <= limit["flat_ma"]:
            continue
        need = current_ma / limit["ma_per_um"]
        need_dbu = int(math.ceil(need / ext.dbu))
        # a polygon whose bounding box is narrower than that is narrower everywhere across it: the screen fails
        # without width_check, which is slow at the large distances a big net current asks for
        thin = min(nodes, key=lambda n: min(ext.node_poly[n].bbox().width(), ext.node_poly[n].bbox().height()))
        if min(ext.node_poly[thin].bbox().width(), ext.node_poly[thin].bbox().height()) < need_dbu:
            failures.append({"element": f"{cond['name']} narrower than {need:.3f} um",
                             "box": ext.node_poly[thin].bbox()})
            continue
        region = pya.Region()
        for n in nodes:
            region.insert(ext.node_poly[n])
        narrow = region.width_check(need_dbu)
        if not narrow.is_empty():
            failures.append({"element": f"{cond['name']} narrower than {need:.3f} um", "box": narrow.bbox()})
    # every single cut: the outer cuts of an array carry more than the mean, so an array's summed capacity is no bound
    for c in case.net.cuts:
        spec = ext.cut_specs[ext.cut_spec[c]]
        if spec.get("imax") and ext.cut_neq[c] * spec["imax"] < current_ma:
            failures.append({"element": f"one {spec['name']}", "box": ext.cut_poly[c].bbox(), "cut": c})
    return failures


# --- stage 3: resistive solve ---------------------------------------------------------------------------------------

class Lines:
    """The lines of the pixel grid of one conductor in x or y, as positions in the list ``at`` of all conductors."""

    def __init__(self, at: list, low: int, high: int, pixel: int, extra=()):
        # two pixels more on each side, so that every piece has a neighbor
        own = {k * pixel for k in range(low // pixel - 2, -(-high // pixel) + 3)}
        self.at = at
        self.first = len(at)
        at.extend(sorted(own | set(extra)))
        self.last = len(at)

    def floor(self, v) -> int:
        """The line at or before v."""
        return bisect.bisect_right(self.at, v, self.first, self.last) - 1

    def ceil(self, v) -> int:
        """The line at or behind v."""
        return bisect.bisect_left(self.at, v, self.first, self.last)


def trap_slices(trap, lines: Lines) -> list:
    """The rows of a trapezoid (its horizontal edges on top and bottom) on the pixel grid.

    Each slice is (row, y1, y2, bottom left x, bottom right x, top left x, top right x, slanted), so a slanted side
    keeps its exact extent on the row boundary, where the slice meets the next one.
    """
    pts = [(p.x, p.y) for p in trap.each_point()]
    yb = min(p[1] for p in pts)
    yt = max(p[1] for p in pts)
    if yt <= yb:
        return []
    bottom = sorted(p[0] for p in pts if p[1] == yb)
    top = sorted(p[0] for p in pts if p[1] == yt)
    xbl, xbr, xtl, xtr = bottom[0], bottom[-1], top[0], top[-1]
    slanted = xbl != xtl or xbr != xtr
    out = []
    for row in range(max(lines.floor(yb), lines.first), min(lines.ceil(yt), lines.last - 1)):
        y1 = max(yb, lines.at[row])
        y2 = min(yt, lines.at[row + 1])
        if y2 <= y1:
            continue
        t1 = (y1 - yb) / (yt - yb)
        t2 = (y2 - yb) / (yt - yb)
        out.append((row, y1, y2, xbl + (xtl - xbl) * t1, xbr + (xtr - xbr) * t1,
                    xbl + (xtl - xbl) * t2, xbr + (xtr - xbr) * t2, slanted))
    return out


def edge_length(xb, y1, y2, xb1, xb2, xt1, xt2):
    """Length of a slice on the vertical line x = xb (arrays).

    The slice's left side runs from xb1 (bottom) to xt1 (top), its right side from xb2 to xt2. With t from 0 at the
    bottom to 1 at the top, the line is inside where the left side is at most xb and the right side at least xb.
    """
    xb = np.asarray(xb, dtype=float)
    lo = np.zeros(xb.shape)
    hi = np.ones(xb.shape)
    dl = np.asarray(xt1 - xb1, dtype=float)
    dr = np.asarray(xt2 - xb2, dtype=float)
    tl = (xb - xb1) / np.where(dl != 0, dl, 1.0)
    tr = (xb - xb2) / np.where(dr != 0, dr, 1.0)
    hi = np.where(dl > 0, np.minimum(hi, tl), hi)  # left side moves right: inside below tl
    lo = np.where(dl < 0, np.maximum(lo, tl), lo)  # left side moves left: inside above tl
    hi = np.where((dl == 0) & (xb1 > xb), -1.0, hi)
    lo = np.where(dr > 0, np.maximum(lo, tr), lo)  # right side moves right: inside above tr
    hi = np.where(dr < 0, np.minimum(hi, tr), hi)  # right side moves left: inside below tr
    hi = np.where((dr == 0) & (xb2 < xb), -1.0, hi)
    return np.clip(hi - lo, 0.0, None) * (y2 - y1)


def shortest_lines(pairs) -> tuple:
    """The shortest line between the two edges of each edge pair as (x1, y1, x2, y2), in the middle where several are,
    and the range of the centers of these as (x from, y from, x to, y to)."""
    e = np.array([(a.x1, a.y1, a.x2, a.y2, b.x1, b.y1, b.x2, b.y2)
                  for a, b in ((pair.first, pair.second) for pair in pairs.each())], dtype=float).reshape(-1, 8)
    one, two = (e[:, 0:2], e[:, 2:4]), (e[:, 4:6], e[:, 6:8])
    lines = []
    for (a, b), others, swap in (one, two, False), (two, one, True):
        along = b - a
        for end in others:
            at = ((end - a) * along).sum(axis=1) / np.maximum((along ** 2).sum(axis=1), 1)
            foot = a + np.clip(at, 0, 1)[:, None] * along
            lines.append(np.hstack([end, foot] if swap else [foot, end]))
    lines = np.stack(lines)
    length = np.hypot(lines[..., 2] - lines[..., 0], lines[..., 3] - lines[..., 1])
    near = (length <= length.min(axis=0) + 0.5)[..., None]
    center = (lines[..., :2] + lines[..., 2:]) / 2
    return (lines * near).sum(axis=0) / near.sum(axis=0), \
        np.hstack([np.where(near, center, np.inf).min(axis=0), np.where(near, center, -np.inf).max(axis=0)])


class Mesh:
    """The metal of one net as convex pieces per pixel, solved for its loads.

    Each trapezoid of a merged polygon is cut into the rows of the pixel grid (slices) and each slice into the
    columns (pieces), and every piece is a node. Two pieces conduct across the pixel edge they share, with the length
    of metal on that edge, so two parts of one polygon closer than a pixel stay apart unless their metal touches.
    The grid has more lines where a neck lies between two of its lines.
    """

    def __init__(self, ext, case, pixel_um: float, max_nodes: int, warn: float):
        self.ext = ext
        self.case = case
        self.max_nodes = max_nodes
        self.neck_ratio = min(warn, NECK_RATIO)
        self.narrow = {}  # node: the lines across its narrow parts and the ranges of their centers
        self.nodes = [n for n in case.net.nodes if ext.conductors[ext.node_cond[n]].get("rs")]
        self.node_set = set(self.nodes)
        if not self.nodes:
            raise BudgetError(f"net {case.net.name}: no metal with a sheet resistance to solve")
        conds = sorted({ext.node_cond[n] for n in self.nodes})
        start = pixel_um
        for _ in range(6):
            self.pix = {ci: ext.to_dbu(max(pixel_um, ext.conductors[ci]["min_width"] / 2)) for ci in conds}
            self._set_lines({})
            count = self._count()
            if count <= max_nodes:
                break
            pixel_um *= math.sqrt(count / max_nodes) * 1.1
        else:
            raise BudgetError(f"net {case.net.name}: more than {max_nodes} nodes even at {pixel_um:.2f} um pixels")
        if pixel_um > start:
            case.notes.append(f"pixel raised from {start} to {pixel_um:.3f} um to stay below {max_nodes} nodes")
        self.pixel_um = pixel_um
        self._build()

    def _set_lines(self, extra: dict) -> None:
        """The pixel lines of each conductor, with the ``extra`` ones by (conductor, 0 for x or 1 for y)."""
        ext = self.ext
        self.at_x, self.at_y, self.lines = [], [], {}
        for ci, p in self.pix.items():
            box = pya.Box()
            for n in self.nodes:
                if ext.node_cond[n] == ci:
                    box += ext.node_poly[n].bbox()
            self.lines[ci] = (Lines(self.at_x, box.left, box.right, p, extra.get((ci, 0), ())),
                              Lines(self.at_y, box.bottom, box.top, p, extra.get((ci, 1), ())))

    def _count(self) -> int:
        count = 0
        for n in self.nodes:
            in_x, in_y = self.lines[self.ext.node_cond[n]]
            for trap in self.ext.node_traps[n]:
                for s in trap_slices(trap, in_y):
                    count += max(0, in_x.ceil(max(s[4], s[6])) - in_x.floor(min(s[3], s[5])))
        return count

    def _build(self) -> None:
        ext = self.ext
        cols = defaultdict(list)
        self.by_row = defaultdict(list)  # (node, row) -> slices
        first = 0
        for n in self.nodes:
            p = self.pix[ext.node_cond[n]]
            in_x, in_y = self.lines[ext.node_cond[n]]
            for trap in ext.node_traps[n]:
                for row, y1, y2, xb1, xb2, xt1, xt2, slanted in trap_slices(trap, in_y):
                    c0 = in_x.floor(min(xb1, xt1))
                    c1 = in_x.ceil(max(xb2, xt2))
                    if c1 <= c0:
                        continue
                    self.by_row[(n, row)].append(len(cols["node"]))
                    for key, value in (("node", n), ("row", row), ("y1", y1), ("y2", y2), ("xb1", xb1),
                                       ("xb2", xb2), ("xt1", xt1), ("xt2", xt2), ("slanted", slanted),
                                       ("c0", c0), ("c1", c1), ("first", first), ("pix", p)):
                        cols[key].append(value)
                    first += c1 - c0
        self.count = first
        self.s = {k: np.array(v) for k, v in cols.items()}
        self._rows = {}  # (node, row): its slices by first column, those columns, the running max of the last

    def row_slices(self, node: int, row: int, c0: int, c1: int) -> list:
        """The slices of a node in a row whose columns overlap [c0, c1). A merged rail holds thousands of slices in
        one row, and a budget spreads a load over tens of thousands of cells on it."""
        entry = self._rows.get((node, row))
        if entry is None:
            order = sorted(self.by_row.get((node, row), ()), key=lambda k: self.s["c0"][k])
            entry = (order, [int(self.s["c0"][k]) for k in order],
                     list(itertools.accumulate((int(self.s["c1"][k]) for k in order), max)))
            self._rows[(node, row)] = entry
        order, firsts, reach = entry
        i = bisect.bisect_left(firsts, c1)
        found = []
        while i > 0 and reach[i - 1] > c0:
            i -= 1
            if self.s["c1"][order[i]] > c0:
                found.append(order[i])
        return found

    def solves_cut(self, c: int) -> bool:
        """Whether the solve holds cut c, a cut between two conductors with a sheet resistance."""
        ext = self.ext
        return bool(ext.cut_specs[ext.cut_spec[c]].get("r")) and ext.cut_lower[c] in self.node_set and \
            ext.cut_upper[c] in self.node_set

    def piece(self, s: int, col: int) -> int:
        return int(self.s["first"][s] + col - self.s["c0"][s])

    def piece_at(self, node: int, x: int, y: int) -> int:
        """The piece of a node under a point, -1 if none."""
        s_ = self.s
        in_x, in_y = self.lines[self.ext.node_cond[node]]
        for row in (in_y.floor(y), in_y.floor(y) - 1):
            for s in self.by_row.get((node, row), ()):
                y1, y2 = s_["y1"][s], s_["y2"][s]
                if not y1 <= y <= y2:
                    continue
                t = (y - y1) / (y2 - y1)
                xl = s_["xb1"][s] + (s_["xt1"][s] - s_["xb1"][s]) * t
                xr = s_["xb2"][s] + (s_["xt2"][s] - s_["xb2"][s]) * t
                if xl <= x <= xr:
                    col = min(max(in_x.floor(x), s_["c0"][s]), s_["c1"][s] - 1)
                    return self.piece(s, col)
        return -1

    def pieces_under(self, node: int, poly) -> tuple:
        """Pieces of a node covered by a polygon or region, with the covered area as weight."""
        s_ = self.s
        in_x, in_y = self.lines[self.ext.node_cond[node]]
        polys = list(poly.each()) if isinstance(poly, pya.Region) else [poly]
        weights = defaultdict(float)
        for q in polys:
            for trap in q.decompose_trapezoids(pya.Polygon.TD_htrapezoids):
                for row, y1, y2, xb1, xb2, xt1, xt2, _sl in trap_slices(trap, in_y):
                    c0, c1 = in_x.floor(min(xb1, xt1)) - 1, in_x.ceil(max(xb2, xt2)) + 1
                    for s in self.row_slices(node, row, c0, c1):
                        lo, hi = max(y1, s_["y1"][s]), min(y2, s_["y2"][s])
                        if hi <= lo:
                            continue
                        ym = (lo + hi) / 2
                        tq = (ym - y1) / (y2 - y1)
                        ts = (ym - s_["y1"][s]) / (s_["y2"][s] - s_["y1"][s])
                        ox1 = max(xb1 + (xt1 - xb1) * tq, s_["xb1"][s] + (s_["xt1"][s] - s_["xb1"][s]) * ts)
                        ox2 = min(xb2 + (xt2 - xb2) * tq, s_["xb2"][s] + (s_["xt2"][s] - s_["xb2"][s]) * ts)
                        if ox2 <= ox1:
                            continue
                        for col in range(max(in_x.floor(ox1), s_["c0"][s]), min(in_x.ceil(ox2), s_["c1"][s])):
                            w = (min(ox2, self.at_x[col + 1]) - max(ox1, self.at_x[col])) * (hi - lo)
                            if w > 0:
                                weights[self.piece(s, col)] += w
        idx = np.fromiter(weights.keys(), dtype=np.int64, count=len(weights))
        return idx, np.fromiter(weights.values(), dtype=float, count=len(weights))

    def _links(self):
        """Wire links: (a, b, g) arrays, the horizontal links with their slice, column and edge length, the vertical
        links with their pair, center and edge length, the joins of touching pieces, and the section unions."""
        ext, s_ = self.ext, self.s
        at_x, at_y = np.array(self.at_x), self.at_y
        rs = np.array([ext.conductors[ext.node_cond[n]]["rs"] for n in s_["node"]])
        # horizontal: across the column boundaries inside each slice
        ncol = s_["c1"] - s_["c0"]
        hs = np.repeat(np.arange(len(ncol)), np.maximum(ncol - 1, 0))
        offs = np.arange(len(hs)) - np.repeat(np.cumsum(np.maximum(ncol - 1, 0)) - np.maximum(ncol - 1, 0),
                                               np.maximum(ncol - 1, 0))
        hcol = s_["c0"][hs] + offs
        xb = at_x[hcol + 1]
        hlen = edge_length(xb, s_["y1"][hs], s_["y2"][hs], s_["xb1"][hs], s_["xb2"][hs], s_["xt1"][hs],
                           s_["xt2"][hs])
        keep = hlen > 0
        hs, hcol, hlen = list(hs[keep]), list(hcol[keep]), list(hlen[keep])
        ha = list(s_["first"][hs] + np.array(hcol, dtype=np.int64) - s_["c0"][hs]) if hs else []
        hb = [x + 1 for x in ha]
        # the links of a slice across a line, each with the part of the line it takes in y where it is not all of it
        hid = defaultdict(list)
        for i, (s, c) in enumerate(zip(hs, hcol)):
            hid[(int(s), int(c))].append((i, -math.inf, math.inf))

        va, vb, vg, vpair, vx, vlen = [], [], [], [], [], []
        pairs = []  # (slice below, slice above, overlap from, overlap to, boundary y)
        join_a, join_b, unions = [], [], []

        def x_at(s, side, y):
            """x of the left (0) or right (1) side of a slice at height y."""
            y1, y2 = s_["y1"][s], s_["y2"][s]
            t = (y - y1) / (y2 - y1)
            if side == 0:
                return s_["xb1"][s] + (s_["xt1"][s] - s_["xb1"][s]) * t
            return s_["xb2"][s] + (s_["xt2"][s] - s_["xb2"][s]) * t

        # slices of one row that touch side by side (the decomposition also splits at vertical and slanted edges)
        for (n, row), members in self.by_row.items():
            if len(members) < 2:
                continue
            in_x = self.lines[ext.node_cond[n]][0]
            lefts = sorted((min(s_["xb1"][s], s_["xt1"][s]), s) for s in members)
            keys = [k for k, _s in lefts]
            for sa in members:
                lo_x = min(s_["xb2"][sa], s_["xt2"][sa]) - 1
                hi_x = max(s_["xb2"][sa], s_["xt2"][sa]) + 1
                j = bisect.bisect_left(keys, lo_x)
                while j < len(lefts) and lefts[j][0] <= hi_x:
                    sb = lefts[j][1]
                    j += 1
                    if sb == sa:
                        continue
                    ylo, yhi = max(s_["y1"][sa], s_["y1"][sb]), min(s_["y2"][sa], s_["y2"][sb])
                    if yhi <= ylo:
                        continue
                    xa = (x_at(sa, 1, ylo), x_at(sa, 1, yhi))
                    xs = (x_at(sb, 0, ylo), x_at(sb, 0, yhi))
                    if abs(xa[0] - xs[0]) > 1 or abs(xa[1] - xs[1]) > 1:
                        continue
                    ex1, ex2 = min(xa), max(xa)
                    if ex2 - ex1 <= 1 and at_x[in_x.floor(round(ex1))] == round(ex1):
                        # on a pixel line: a link across it, which is also a section of that line
                        col = in_x.floor(round(ex1)) - 1
                        for s in (sa, sb):
                            hid[(int(s), col)].append((len(ha), ylo, yhi))
                        ha.append(self.piece(sa, col))
                        hb.append(self.piece(sb, col + 1))
                        hs.append(sa)
                        hcol.append(col)
                        hlen.append(float(yhi - ylo))
                    else:
                        for col in range(in_x.floor(ex1), in_x.floor(ex2) + 1):
                            if s_["c0"][sa] <= col < s_["c1"][sa] and s_["c0"][sb] <= col < s_["c1"][sb]:
                                join_a.append(self.piece(sa, col))
                                join_b.append(self.piece(sb, col))
        hs = np.array(hs, dtype=np.int64)
        hcol = np.array(hcol, dtype=np.int64)
        hlen = np.array(hlen, dtype=float)
        ha = np.array(ha, dtype=np.int64)
        hb = np.array(hb, dtype=np.int64)
        # the centers of two pixels are half of both away from each other
        hg = hlen / ((at_x[hcol + 2] - at_x[hcol]) / 2) / rs[hs] if len(hs) else np.array([])

        def connect(sa, sb, o1, o2, y, same_pixel):
            in_x = self.lines[ext.node_cond[int(s_["node"][sa])]][0]
            row = s_["row"][sa]
            for col in range(in_x.floor(o1), in_x.ceil(o2)):
                from_x, to_x = max(o1, self.at_x[col]), min(o2, self.at_x[col + 1])
                length = to_x - from_x
                if length <= 0:
                    continue
                a, b = self.piece(sa, col), self.piece(sb, col)
                if same_pixel:
                    join_a.append(a)
                    join_b.append(b)
                else:
                    va.append(a)
                    vb.append(b)
                    vg.append(length / ((at_y[row + 2] - at_y[row]) / 2) / rs[sa])
                    vpair.append(len(pairs))
                    vx.append((from_x + to_x) / 2)
                    vlen.append(length)
            if not same_pixel:
                pairs.append((sa, sb, o1, o2, y))
            # a vertical cut line that passes from one slice into the other keeps one section, but along the edge of a
            # plate only where the metal on its other side passes too: necks side by side are sections of their own
            for col in range(in_x.floor(o1) - 1, in_x.ceil(o2) + 1):
                xbound = self.at_x[col + 1]
                if o1 <= xbound <= o2:
                    unions.extend((a, b) for a, _low, high in hid.get((sa, col), ()) if high >= y
                                  for b, low, _high in hid.get((sb, col), ()) if low <= y)

        def sweep(below, above, y, same_pixel):
            below = sorted(below, key=lambda s: s_["xt1"][s])
            above = sorted(above, key=lambda s: s_["xb1"][s])
            j0 = 0
            for sa in below:
                a1, a2 = s_["xt1"][sa], s_["xt2"][sa]
                while j0 < len(above) and s_["xb2"][above[j0]] <= a1:
                    j0 += 1
                for sb in above[j0:]:
                    if s_["xb1"][sb] >= a2:
                        break
                    o1, o2 = max(a1, s_["xb1"][sb]), min(a2, s_["xb2"][sb])
                    if o2 > o1:
                        connect(sa, sb, o1, o2, y, same_pixel)

        for (n, row), members in self.by_row.items():
            top = at_y[row + 1]
            # slices of different trapezoids that touch inside one row of pixels
            inner = defaultdict(lambda: ([], []))
            for s in members:
                if s_["y2"][s] < top:
                    inner[s_["y2"][s]][0].append(s)
            for s in members:
                if s_["y1"][s] > at_y[row] and s_["y1"][s] in inner:
                    inner[s_["y1"][s]][1].append(s)
            for y, (below, above) in inner.items():
                if above:
                    sweep(below, above, y, True)
            above = [s for s in self.by_row.get((n, row + 1), ()) if s_["y1"][s] == top]
            below = [s for s in members if s_["y2"][s] == top]
            if above and below:
                sweep(below, above, top, False)
        return (ha, hb, hg, hs, hcol, hlen), (np.array(va, dtype=np.int64), np.array(vb, dtype=np.int64),
                                          np.array(vg), np.array(vpair, dtype=np.int64), np.array(vx),
                                          np.array(vlen), pairs), \
            (join_a, join_b), unions

    def _solve_mesh(self) -> tuple:
        """Solve the mesh as it is: what both ``solve`` and the search for necks read."""
        ext, case = self.ext, self.case
        (ha, hb, hg, hs, hcol, hlen), (va, vb, vg, vpair, vx, vlen, pairs), (join_a, join_b), unions = self._links()
        cut_ids, cut_a, cut_b, cut_g = [], [], [], []
        for c in case.net.cuts:
            spec = ext.cut_specs[ext.cut_spec[c]]
            lo, up = ext.cut_lower[c], ext.cut_upper[c]
            if not spec.get("r") or not ext.conductors[ext.node_cond[lo]].get("rs") or \
                    not ext.conductors[ext.node_cond[up]].get("rs"):
                continue
            x, y = ext.cut_center[c]
            pa, pb = self.piece_at(lo, x, y), self.piece_at(up, x, y)
            if pa < 0 or pb < 0:
                raise BudgetError(f"net {case.net.name}: cut {spec['name']} at ({x * ext.dbu:.3f}, "
                                  f"{y * ext.dbu:.3f}) lands on no piece of the mesh")
            cut_ids.append(c)
            cut_a.append(pa)
            cut_b.append(pb)
            cut_g.append(ext.cut_neq[c] / spec["r"])
        a = np.concatenate([ha, va, np.array(cut_a, dtype=np.int64)])
        b = np.concatenate([hb, vb, np.array(cut_b, dtype=np.int64)])
        g = np.concatenate([hg, vg, np.array(cut_g, dtype=float)])
        n_h, n_v = len(ha), len(va)

        inject = np.zeros(self.count)
        groups = []
        for inj in case.injections:
            if inj.kind == "point":
                pix = self.piece_at(inj.node, *inj.point) if inj.node in self.node_set else -1
                if pix < 0:
                    raise BudgetError(f"net {case.net.name}: load {inj.what} is on no metal of the solve")
                inject[pix] += inj.ma
                groups.append((inj, np.array([pix])))
                continue
            idx_all, w_all = [], []
            for node, poly in inj.polys:
                if node in self.node_set:
                    idx, w = self.pieces_under(node, poly)
                    idx_all.append(idx)
                    w_all.append(w)
            idx = np.concatenate(idx_all) if idx_all else np.array([], dtype=np.int64)
            w = np.concatenate(w_all) if w_all else np.array([])
            if not len(idx):
                raise BudgetError(f"net {case.net.name}: load {inj.what} covers no piece of the solve")
            if inj.kind == "ideal":
                join_a.extend([int(idx[0])] * (len(idx) - 1))
                join_b.extend(int(i) for i in idx[1:])
                inject[idx[0]] += inj.ma
            else:
                np.add.at(inject, idx, inj.ma * w / w.sum())
            groups.append((inj, idx))
        fixed = np.zeros(self.count, dtype=bool)
        src_idx = []  # the pieces of each source
        for node, region, point, name in case.sources:
            idx = np.array([], dtype=np.int64)
            if node in self.node_set:
                if region is not None:
                    idx, _w = self.pieces_under(node, region)
                else:
                    pix = self.piece_at(node, *point)
                    if pix < 0:
                        raise BudgetError(f"net {case.net.name}: source {name} is on no metal of the solve")
                    idx = np.array([pix], dtype=np.int64)
                fixed[idx] = True
            src_idx.append(np.asarray(idx, dtype=np.int64))
        if not fixed.any():
            raise BudgetError(f"net {case.net.name}: no source on the metal of the solve (no pad, no source label, "
                              f"no pin shape)")

        # join the pieces of an ideal terminal and the pieces that touch inside a pixel, keep what a source reaches
        join = sp.coo_matrix((np.ones(len(join_a)), (join_a, join_b)), shape=(self.count, self.count))
        _n, alias = csgraph.connected_components(join, directed=False)
        m = int(alias.max()) + 1
        fixed_m = np.zeros(m, dtype=bool)
        fixed_m[alias[fixed]] = True
        inject_m = np.bincount(alias, weights=inject, minlength=m)
        am, bm = alias[a], alias[b]
        keep = am != bm
        adj = sp.coo_matrix((np.ones(int(keep.sum())), (am[keep], bm[keep])), shape=(m, m))
        _n, comp = csgraph.connected_components(adj, directed=False)
        live = np.zeros(int(comp.max()) + 1, dtype=bool)
        live[comp[fixed_m]] = True
        dead = ~live[comp]
        if (np.abs(inject_m[dead]) > 0).any():
            lost = sorted({inj.what for inj, idx in groups if dead[alias[idx]].any()})
            raise BudgetError(f"net {case.net.name}: no metal path from a source to {', '.join(lost[:5])}")
        on_source = sorted({inj.what for inj, idx in groups if fixed_m[alias[idx]].any()})
        if on_source:
            self._note(f"{', '.join(on_source[:5])} touch a source, their current does not flow through the metal of "
                       f"the net")
        free = ~fixed_m & ~dead
        nf = int(free.sum())
        order = -np.ones(m, dtype=np.int64)
        order[free] = np.arange(nf)
        ga, gb, gg = am[keep], bm[keep], g[keep]
        both = free[ga] & free[gb]
        diag = np.bincount(order[ga[free[ga]]], weights=gg[free[ga]], minlength=nf) + \
            np.bincount(order[gb[free[gb]]], weights=gg[free[gb]], minlength=nf)
        rows = np.concatenate([order[ga[both]], order[gb[both]], np.arange(nf)])
        cols = np.concatenate([order[gb[both]], order[ga[both]], np.arange(nf)])
        vals = np.concatenate([-gg[both], -gg[both], diag])
        volt = np.zeros(m)
        if nf:
            lap = sp.csc_matrix((vals, (rows, cols)), shape=(nf, nf))
            volt[free] = spla.splu(lap, permc_spec="COLAMD").solve(inject_m[free] * 1e-3)
        self.nodes_solved = nf
        current = g * (volt[am] - volt[bm]) * 1e3  # mA
        return groups, src_idx, (a, b, am, bm, current), (alias, volt, inject, inject_m, fixed_m), cut_ids, \
            (hs, hcol, hlen, unions), (vpair, vx, vlen, pairs)

    def solve(self, spans: list = ()) -> list[dict]:
        case = self.case
        solved = self._solve_mesh()
        necks, extra, slanted_necks = [], {}, []
        # lines through the necks move current to other necks
        for _ in range(4):
            found = sorted(self._necks(solved, {neck[1:3] for neck in necks}), key=lambda neck: -neck[0])
            if not found:
                break
            kept, extra, slanted_necks = self._neck_mesh(necks, found, extra, slanted_necks)
            if kept:
                solved = self._solve_mesh()
            if kept < len(found):
                break
            necks += found
        groups, src_idx, (_a, _b, am, bm, current), (alias, volt, _inject, inject_m, _fixed), cut_ids, \
            (hs, hcol, hlen, unions), (vpair, vx, vlen, pairs) = solved
        n_h, n_v = len(hs), len(vpair)
        for inj, idx in groups:
            if len(idx):
                mv = round(float(np.abs(volt[alias[idx]]).max()) * 1e3, SOLVE_DIGITS)
                case.ir_mv[inj.what] = max(case.ir_mv.get(inj.what, 0.0), mv)
                # keyed by instance, so that its loads on a supply and a ground net meet in an ir_drop limit
                key = ("inst", inj.inst) if inj.inst is not None else ("load", case.net.index, inj.what)
                if key not in case.ir_at or mv > case.ir_at[key][0]:
                    case.ir_at[key] = (mv, inj)
        case.span_drop_mv = self._span_drops(volt[alias], list(spans))
        case.source_ma = self._source_currents(src_idx, alias, am, bm, current, inject_m)
        rows_h = self._h_sections(current[:n_h], hs, hcol, hlen, unions)
        rows_v = self._v_sections(current[n_h:n_h + n_v], vpair, vlen, pairs)
        rows_n = self._neck_rows(slanted_necks, current, hs, hcol, vpair, vx, pairs)
        rows_c = self._cut_rows(current[n_h + n_v:], cut_ids)
        case.span_worst = self._span_worst(rows_h + rows_v + rows_n + rows_c, list(spans))
        kept = self._worst_per_tile(rows_h + rows_v + rows_n)
        # a span's worst section can lose its tile to a worse one outside the span, keep it for the report
        ids = {id(r) for r in kept + rows_c}
        kept += [r for r in case.span_worst if r is not None and id(r) not in ids]
        return kept + rows_c

    def _flow(self, solved: tuple) -> tuple:
        """A bound on the current in any section of each node, which is what its cuts and loads bring in or take out,
        and the current through each piece."""
        groups, _src, (a, b, _am, _bm, current), (alias, _volt, inject, _inject_m, fixed_m), cut_ids, *_ = solved
        node_of = self.s["node"][np.repeat(np.arange(len(self.s["first"])), self.s["c1"] - self.s["c0"])]
        into, out = defaultdict(float), defaultdict(float)
        cuts = slice(len(a) - len(cut_ids), None)
        for pieces, ma in (a[cuts], -current[cuts]), (b[cuts], current[cuts]):
            for node, value in zip(node_of[pieces].tolist(), ma.tolist()):
                (into if value > 0 else out)[node] += abs(value)
        fixed = fixed_m[alias]
        for inj, idx in groups:
            for node in np.unique(node_of[idx]).tolist():
                (into if inj.ma > 0 else out)[node] += abs(inj.ma)
            if inj.kind == "ideal":
                fixed[idx] = True
        flow = np.bincount(a, np.abs(current), self.count) + np.bincount(b, np.abs(current), self.count)
        # what flows in also flows out, unless a source or a pin shape feeds the piece
        flow = np.where(fixed, flow, (flow + np.abs(inject)) / 2)
        return {node: max(into[node], out[node]) for node in sorted(into.keys() | out.keys())}, flow

    def _flow_under(self, node: int, flow: np.ndarray, rows: slice) -> tuple:
        """The largest current through a pixel of a node, and a function for the sum over the pixels below each of some
        lines.

        ``flow`` is the current through each piece, ``rows`` the slices of the node.
        """
        s_ = {k: self.s[k][rows] for k in ("row", "c0", "c1", "first")}
        cols = s_["c1"] - s_["c0"]
        at = np.arange(cols.sum()) + s_["first"][0]
        pixel = np.repeat(s_["row"], cols) * 2 ** 32 + at - np.repeat(s_["first"] - s_["c0"], cols)
        pixels, of = np.unique(pixel, return_inverse=True)
        flows = np.append(np.bincount(of, flow[at]), 0)  # the last one for a point beside the metal
        grid = [(own.first, np.array(own.at[own.first:own.last])) for own in self.lines[self.ext.node_cond[node]]]

        def under(lines: np.ndarray) -> np.ndarray:
            # cut each line where it meets the grid, so that no pixel is left out however short its part is
            line, part = [np.arange(len(lines))], [np.zeros(len(lines))]
            for k, (_first, own) in enumerate(grid):
                a, b = lines[:, k], lines[:, k + 2]
                start = np.searchsorted(own, np.minimum(a, b), "right")
                count = np.maximum(np.searchsorted(own, np.maximum(a, b), "left") - start, 0)
                line.append(np.repeat(line[0], count))
                met = own[np.arange(count.sum()) + np.repeat(start - np.cumsum(count) + count, count)]
                part.append((met - a[line[-1]]) / (b - a)[line[-1]])
            line, part = np.concatenate(line), np.concatenate(part)
            order = np.lexsort((part, line))
            line, part = line[order], part[order]
            end = np.append(part[1:], 1)
            end[np.append(line[1:] != line[:-1], True)] = 1
            points = lines[line, :2] + ((part + end) / 2)[:, None] * (lines[line, 2:] - lines[line, :2])
            x, y = (first + np.searchsorted(own, v, "right") - 1 for (first, own), v in zip(grid, points.T))
            key = y * 2 ** 32 + x
            k = np.minimum(np.searchsorted(pixels, key), len(pixels) - 1)
            k[pixels[k] != key] = len(pixels)
            return np.bincount(line, weights=flows[k], minlength=len(lines))

        return flows.max(), under

    def _narrow_parts(self, node: int, ma: float, most: float) -> tuple:
        """The lines across the parts of a node that can be too narrow for its current, and the ranges of their centers.

        ``ma`` bounds the current in a section of the node, ``most`` the current through a pixel of the first mesh.
        """
        if node in self.narrow:
            return self.narrow[node]
        ext, cond = self.ext, self.ext.conductors[self.ext.node_cond[node]]
        p = self.pix[ext.node_cond[node]]
        need = self.neck_ratio * cond["limit"]["ma_per_um"] * ext.dbu
        reach = int(math.ceil(ma / need))
        region, far, pairs = pya.Region(ext.node_poly[node]), 0, pya.EdgePairs()
        # A narrow part longer than a pixel has a line across it, but between slanted edges it can be short.
        longest = None if region.non_rectilinear().count() else p + 1
        # width_check gets slow with the distance, so widen it only while the pixels below a line, at most 1.5 per
        # pixel of its length and 3 more, can hold the current that it takes
        while far < reach and (1.5 * far / p + 3) * most >= need * far:
            if pairs.count() > NECKS_MAX:
                self._note(f"necks of {cond['name']} wider than {far * ext.dbu:.1f} um are checked only on the lines "
                           f"of the mesh, since the net has too many edges")
                break
            far = min(max(2 * far, 2 * p), reach)
            pairs = region.width_check(far, max_projection=longest)
        lines, at = shortest_lines(pairs)
        lines, first = np.unique(lines.round(1), axis=0, return_index=True)
        self.narrow[node] = lines, at[first]
        return self.narrow[node]

    def _necks(self, solved: tuple, known: set) -> list:
        """The necks that can be above their limit and that no line of the mesh crosses, without the ``known`` ones, as
        (estimate of the ratio, node, line across it, range of its center)."""
        ext = self.ext
        through, flow = self._flow(solved)
        of_slice = self.s["node"]
        starts = [0, *(np.nonzero(np.diff(of_slice))[0] + 1).tolist(), len(of_slice)]
        rows = {int(of_slice[i]): slice(i, j) for i, j in zip(starts, starts[1:])}
        found = []
        for node, ma in through.items():
            limit = ext.conductors[ext.node_cond[node]].get("limit")
            if not limit or ma < self.neck_ratio * (limit.get("flat_ma") or 0.0):
                continue
            most, under = self._flow_under(node, flow, rows[node])
            lines, at = self._narrow_parts(node, ma, most)
            dx, dy = np.abs(lines[:, 2] - lines[:, 0]), np.abs(lines[:, 3] - lines[:, 1])
            length = np.hypot(dx, dy)
            # a line of the mesh from edge to edge needs half of the slant on both sides
            crossed = np.zeros(len(lines), dtype=bool)
            for k, (slant, along) in enumerate(((dx, dy), (dy, dx))):
                grid = self.lines[ext.node_cond[node]][k]
                own = np.array(grid.at[grid.first:grid.last])
                following = own[np.minimum(np.searchsorted(own, at[:, k] + slant / 2), len(own) - 1)]
                crossed |= (along > 1) & (following >= at[:, k] + slant / 2) & (following <= at[:, k + 2] - slant / 2)
            use = (length >= 1) & ~crossed
            lines, at = lines[use], at[use]
            ratio = np.minimum(under(lines), ma) / wire_limit(limit, length[use] * ext.dbu)
            found += [(ratio[i], node, tuple(lines[i]), tuple(at[i])) for i in np.nonzero(ratio >= self.neck_ratio)[0]]
        return [neck for neck in found if neck[1:3] not in known]

    def _neck_mesh(self, necks: list, found: list, extra: dict, slanted: list) -> tuple:
        """Build the mesh with lines through the necks it has and the ``found`` ones, the first of these if not all fit
        into --max-nodes.

        Returns how many of the ``found`` ones have lines, and the lines and the slanted necks of the mesh. ``extra``
        and ``slanted`` are those it has now, and keeps if none fits.
        """
        kept = len(found)
        while kept:
            lines, across = self._neck_lines(necks + found[:kept])
            self._set_lines(lines)
            if self._count() <= self.max_nodes:
                self._build()
                extra, slanted = lines, across
                break
            kept //= 2
        else:
            self._set_lines(extra)
        if kept < len(found):
            _ratio, _node, (x1, y1, x2, y2), _at = found[kept]
            self._note(f"{len(found) - kept} of {len(necks) + len(found)} places that can be a neck are checked only "
                       f"on the lines of the mesh, since more lines need more than {self.max_nodes} nodes, first the "
                       f"one at {at_um(self.ext, pya.Point(round((x1 + x2) / 2), round((y1 + y2) / 2)))}")
        return kept, extra, slanted

    def _note(self, text: str) -> None:
        """A note on the net, once."""
        if text not in self.case.notes:
            self.case.notes.append(text)

    def _neck_lines(self, necks: list) -> tuple:
        """The lines across some necks, as few as possible. A slanted neck gets the four sides of its box."""
        extra, slanted, ranges = defaultdict(set), [], defaultdict(list)
        for _ratio, node, (x1, y1, x2, y2), (ax, ay, bx, by) in necks:
            ci = self.ext.node_cond[node]
            if min(abs(x2 - x1), abs(y2 - y1)) <= 1:
                upright = abs(x2 - x1) <= 1
                ranges[(ci, 0 if upright else 1)].append((bx, ax) if upright else (by, ay))
                continue
            box = [round(v) for v in (min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2))]
            extra[(ci, 0)].update(box[0::2])
            extra[(ci, 1)].update(box[1::2])
            slanted.append((node, (x1, y1, x2, y2), box))
        for key, members in ranges.items():
            low, high = -math.inf, -math.inf
            for end, start in [*sorted(members), (math.inf, math.inf)]:
                if start > high:
                    if high > -math.inf:
                        extra[key].add(round((low + high) / 2))
                    low, high = start, end
                low = max(low, start)
        return extra, slanted

    def _neck_rows(self, necks: list, current, hs, hcol, vpair, vx, pairs) -> list:
        """The section of each slanted neck: what flows into its box over the two sides on one side of the neck, or out
        over the other two. Both are the same without a source or load in the box, with one the larger one counts."""
        if not necks:
            return []
        s_, ext = self.s, self.ext

        def over(node, line, along, ma):
            """A function for the current over a part of a line, from the links sorted by node, line and position."""
            order = np.lexsort((along, line, node))
            node, line, along = node[order], line[order], along[order]
            total = np.append(0, np.cumsum(ma[order]))
            starts = np.nonzero(np.diff(node, prepend=-1) | np.diff(line, prepend=0))[0]
            members = {(int(node[i]), int(line[i])): (i, j) for i, j in zip(starts, [*starts[1:], len(node)])}

            def part(at_node, at_line, low, high):
                i, j = members.get((at_node, at_line), (0, 0))
                return float(total[i + np.searchsorted(along[i:j], high)] - total[i + np.searchsorted(along[i:j], low)])

            return part

        n_h, n_v = len(hs), len(vpair)
        below = np.array([(s_["node"][sa], y) for sa, *_, y in pairs], dtype=np.int64).reshape(-1, 2)[vpair]
        to_right = over(s_["node"][hs], np.array(self.at_x)[hcol + 1], (s_["y1"][hs] + s_["y2"][hs]) / 2, current[:n_h])
        upwards = over(below[:, 0], below[:, 1], vx, current[n_h:n_h + n_v])
        rows = []
        for node, (x1, y1, x2, y2), (left, bottom, right, top) in necks:
            # the left side with the bottom if the neck falls to the right, else with the top
            sides = (bottom, top) if (x2 - x1) * (y2 - y1) < 0 else (top, bottom)
            way = 1 if sides[0] == bottom else -1
            through = max(abs(to_right(node, x, bottom, top) + way * upwards(node, y, left, right))
                          for x, y in zip((left, right), sides))
            if round(through, SOLVE_DIGITS):
                rows.append(self._section_row(ext.node_cond[node], through, math.hypot(x2 - x1, y2 - y1), False,
                                              pya.Box(left, bottom, right, top)) | {"dir": 2})
        return rows

    @staticmethod
    def _span_worst(rows: list, spans: list) -> list:
        """The worst row whose center lies in each span (None for no span or no row), from the unreduced rows."""
        if not rows or not any(s is not None for s in spans):
            return [None] * len(spans)
        cx = np.array([r["box"].center().x for r in rows])
        cy = np.array([r["box"].center().y for r in rows])
        ratio = np.array([r["ratio"] for r in rows])
        found = []
        for span in spans:
            if span is None:
                found.append(None)
                continue
            hit = np.nonzero((cx >= span.left) & (cx <= span.right) & (cy >= span.bottom) & (cy <= span.top))[0]
            found.append(rows[int(hit[np.argmax(ratio[hit])])] if len(hit) else None)
        return found

    def _span_drops(self, volt, spans: list) -> list:
        """The largest drop (mV) over the pieces whose center lies in each span (None for no span or no piece)."""
        if not any(s is not None for s in spans):
            return [None] * len(spans)
        s_ = self.s
        ncol = s_["c1"] - s_["c0"]
        sl = np.repeat(np.arange(len(ncol)), ncol)
        col = s_["c0"][sl] + np.arange(self.count) - s_["first"][sl]
        at_x = np.array(self.at_x)
        px = (at_x[col] + at_x[col + 1]) / 2
        py = (s_["y1"][sl] + s_["y2"][sl]) / 2
        found = []
        for span in spans:
            hit = None if span is None else \
                (px >= span.left) & (px <= span.right) & (py >= span.bottom) & (py <= span.top)
            found.append(round(float(np.abs(volt[hit]).max()) * 1e3, SOLVE_DIGITS) if hit is not None and hit.any()
                         else None)
        return found

    @staticmethod
    def _source_currents(src_idx, alias, am, bm, current, inject_m) -> list[float]:
        """The current each source feeds into the net: what leaves its pieces over the links, plus loads on them."""
        owner = -np.ones(len(inject_m), dtype=np.int64)
        for k, idx in enumerate(src_idx):
            if len(idx):
                mk = np.unique(alias[idx])
                owner[mk[owner[mk] < 0]] = k
        out = np.zeros(len(src_idx))
        oa, ob = owner[am], owner[bm]
        cross = oa != ob
        sel = cross & (oa >= 0)
        np.add.at(out, oa[sel], current[sel])
        sel = cross & (ob >= 0)
        np.add.at(out, ob[sel], -current[sel])
        on = owner >= 0
        np.add.at(out, owner[on], -inject_m[on])
        return [abs(float(v)) for v in out]

    def _section_row(self, ci, current, width_dbu, slanted, box):
        # sections run along the pixel grid, so a 45 degree wire is crossed over its width times sqrt 2
        width = width_dbu * self.ext.dbu / (math.sqrt(2.0) if slanted else 1.0)
        limit = float(wire_limit(self.ext.conductors[ci]["limit"], width))
        return {"element": "wire", "layer": self.ext.conductors[ci]["name"], "width_um": width, "cuts": None,
                "current_ma": current, "limit_ma": limit, "ratio": solved_ratio(current, limit), "box": box}

    def _h_sections(self, current, hs, hcol, hlen, unions) -> list:
        """Sections on the vertical pixel lines: links joined by the cut line passing from slice to slice."""
        if not len(hs):
            return []
        s_, ext = self.s, self.ext
        if unions:
            u = np.array(unions, dtype=np.int64)
            graph = sp.coo_matrix((np.ones(len(u)), (u[:, 0], u[:, 1])), shape=(len(hs), len(hs)))
            _n, label = csgraph.connected_components(graph, directed=False)
        else:
            label = np.arange(len(hs))
        cur = np.bincount(label, weights=np.abs(current))
        width = np.bincount(label, weights=hlen)
        slanted = np.bincount(label, weights=s_["slanted"][hs].astype(float)) > 0
        y_lo = np.full(len(cur), np.inf)
        y_hi = np.full(len(cur), -np.inf)
        np.minimum.at(y_lo, label, s_["y1"][hs])
        np.maximum.at(y_hi, label, s_["y2"][hs])
        first = np.full(len(cur), -1)
        first[label[::-1]] = np.arange(len(hs))[::-1]
        rows = []
        for k in np.nonzero(cur > 0)[0]:
            i = first[k]
            ci = ext.node_cond[int(s_["node"][hs[i]])]
            if not ext.conductors[ci].get("limit"):
                continue
            p = int(s_["pix"][hs[i]])
            x = self.at_x[int(hcol[i]) + 1]
            box = pya.Box(x - p // 4, int(y_lo[k]), x + p // 4, int(y_hi[k]))
            rows.append(self._section_row(ci, float(cur[k]), float(width[k]), bool(slanted[k]), box) | {"dir": 0})
        return rows

    def _v_sections(self, current, vpair, vlen, pairs) -> list:
        """Sections on the horizontal pixel lines: the links of one pair of slices."""
        if not len(vpair):
            return []
        s_, ext = self.s, self.ext
        # pairs on one pixel line whose overlaps touch are one cross-section (the decomposition splits side by side)
        label = np.arange(len(pairs))
        by_line = defaultdict(list)
        for k, (sa, _sb, o1, o2, y) in enumerate(pairs):
            by_line[(int(s_["node"][sa]), int(y))].append((o1, o2, k))
        for members in by_line.values():
            members.sort()
            for (_a1, a2, ka), (b1, _b2, kb) in zip(members, members[1:]):
                if b1 - a2 <= 1:
                    label[kb] = label[ka]
        sec = label[vpair]
        cur = np.bincount(sec, weights=np.abs(current), minlength=len(pairs))
        width = np.bincount(sec, weights=vlen, minlength=len(pairs))
        span = {}
        for k, (sa, sb, o1, o2, y) in enumerate(pairs):
            lo, hi, slanted = span.get(label[k], (o1, o2, False))
            span[label[k]] = (min(lo, o1), max(hi, o2), slanted or bool(s_["slanted"][sa] or s_["slanted"][sb]))
        rows = []
        for k in np.nonzero(cur > 0)[0]:
            sa, _sb, _o1, _o2, y = pairs[k]
            ci = ext.node_cond[int(s_["node"][sa])]
            if not ext.conductors[ci].get("limit"):
                continue
            lo, hi, slanted = span[k]
            p = int(s_["pix"][sa])
            box = pya.Box(int(lo), int(y) - p // 4, int(math.ceil(hi)), int(y) + p // 4)
            rows.append(self._section_row(ci, float(cur[k]), float(width[k]), slanted, box) | {"dir": 1})
        return rows

    def _worst_per_tile(self, rows: list) -> list:
        """The worst section per conductor, direction and tile, so one wide strap is not listed a hundred times."""
        best = {}
        dbu = self.ext.dbu
        for r in rows:
            c = r["box"].center()
            key = (r["layer"], r["dir"], int(c.x * dbu // TILE_UM), int(c.y * dbu // TILE_UM))
            if key not in best or r["ratio"] > best[key]["ratio"]:
                best[key] = r
        return list(best.values())

    def _cut_rows(self, current, cut_ids) -> list[dict]:
        ext = self.ext
        per_cut = {c: abs(float(i)) / ext.cut_neq[c] for c, i in zip(cut_ids, current)}
        rows = []
        for members in cut_arrays(ext, cut_ids):
            spec = ext.cut_specs[ext.cut_spec[members[0]]]
            if not spec.get("imax"):
                continue
            worst = max(members, key=lambda c: per_cut[c])
            box = pya.Box()
            for c in members:
                box += ext.cut_poly[c].bbox()
            rows.append({"element": "cut", "layer": spec["name"], "width_um": None,
                         "cuts": sum(ext.cut_neq[c] for c in members),
                         "current_ma": per_cut[worst], "limit_ma": spec["imax"],
                         "ratio": solved_ratio(per_cut[worst], spec["imax"]), "box": box})
        return rows


# --- check ----------------------------------------------------------------------------------------------------------

def judge(ext, case, floor: float, pixel_um: float, max_nodes: int, warn: float, ios: list = ()) -> None:
    if case.bound is None and not case.injections:
        case.status, case.stage = "no load", "-"
        return
    total = case.total_ma
    failures = [] if total <= floor else screen(ext, case, total)
    passed = "floor" if total <= floor else ("screen" if not failures else None)
    if passed and not case.ir_needed:
        case.status, case.stage = "pass", passed
        return
    if not case.placed:
        case.status, case.stage = "unresolved", "screen"
        case.notes.append(f"{len(failures)} elements cannot carry the whole {total:.3f} mA, and solving the net "
                          f"needs the current of each device")
        case.rows = [{"element": f["element"], "layer": "", "width_um": None, "cuts": None, "current_ma": total,
                      "limit_ma": None, "ratio": None, "box": f["box"]} for f in failures]
        return
    case.pad_spans = pad_spans(case, list(ios))
    mesh = Mesh(ext, case, pixel_um, max_nodes, warn)
    case.rows = mesh.solve([pad["span"] for pad in case.pad_spans])
    unjudged = [f for f in failures if f.get("cut") is not None and not mesh.solves_cut(f["cut"])]
    if unjudged:
        case.notes.append(f"{len(unjudged)} cuts to device layers (contacts) fail the screen and are not in the "
                          f"solve, so they are not judged")
    case.stage = f"solve ({mesh.pixel_um:.3f} um pixels, {mesh.nodes_solved} nodes" + \
        (f", for the IR limit, passes at the {passed})" if passed else ")")
    worst = max((r["ratio"] for r in case.rows), default=0.0)
    case.status = "fail" if worst > 1.0 else "pass"


def fmt(value, digits=3) -> str:
    return "-" if value is None else f"{value:.{digits}f}"


def row_line(ext, case, row) -> str:
    box = row["box"]
    at = f"({box.center().x * ext.dbu:.2f}, {box.center().y * ext.dbu:.2f})"
    element = row["layer"] or row["element"]
    return (f"| {case.net.name} | {element} | {fmt(row['width_um'])} | "
            f"{row['cuts'] if row['cuts'] is not None else '-'} | {fmt(row['current_ma'], 4)} | "
            f"{fmt(row['limit_ma'], 4)} | {fmt(row['ratio'], 2)} | {at} |")


TABLE_HEAD = ["| Net | Layer | W (um) | Cuts | I avg (mA) | Limit (mA) | Ratio | At (um) |",
              "|---|---|---|---|---|---|---|---|"]


def at_um(ext, point) -> str:
    return f"({point.x * ext.dbu:.2f}, {point.y * ext.dbu:.2f})"


def pad_lines(ext, cases, rated) -> list[str]:
    """The pad table of the solved nets and the rated IO cell pins."""
    lines = []
    pads = [(c, p) for c in cases for p in c.pads]
    if pads:
        lines += ["", "Pads of the solved nets (current from the solve, drop: the largest IR drop between its opening "
                  "and the far side of its IO cell, limit: the pad's current when the worst element there reaches "
                  "its limit):",
                  "| Net | Pad at (um) | IO cell | I (mA) | Drop (mV) | Worst from opening to cell | Ratio | "
                  "Limit (mA) |",
                  "|---|---|---|---|---|---|---|---|"]
        for c, p in sorted(pads, key=lambda cp: (cp[0].net.name, -cp[1]["current_ma"])):
            worst = p["worst"]
            lines.append(f"| {c.net.name} | {at_um(ext, p['box'].center())} | {p['cell'][0] if p['cell'] else '-'} | "
                         f"{p['current_ma']:.4f} | {fmt(p['drop_mv'], 2)} | "
                         f"{worst['layer'] + ' at ' + at_um(ext, worst['box'].center()) if worst else '-'} | "
                         f"{fmt(worst['ratio'] if worst else None, 2)} | {fmt(p['limit_ma'], 1)} |")
    if rated:
        lines += ["", f"IO cell pins with a published rating ({ext.stack['pin_ratings_source']}):",
                  "| Pin | At (um) | Net | I (mA) | Rating (mA) | Ratio |", "|---|---|---|---|---|---|"]
        for pin in sorted(rated, key=lambda p: (p["cell"], p["pin"], p["point"])):
            row = pin.get("row")
            net = ext.nets[pin["net"]].name
            current = fmt(row["current_ma"], 4) if row else pin.get("skip", "no current in the budget")
            lines.append(f"| {pin['cell']}/{pin['pin']} | {at_um(ext, pya.Point(*pin['point']))} | {net} | {current} | "
                         f"{pin['limit_ma']} | {fmt(row['ratio'] if row else None, 2)} |")
    return lines


def ir_lines(ext, limits: list) -> list[str]:
    """The ir_drop limits of the budget with the worst load instance of each."""
    if not limits:
        return []
    lines = ["", "IR drop against the limits (at the worst load instance, the drop on the supply plus the rise on the "
             "ground):",
             "| Supply | Ground | Cells | Worst at | Supply (mV) | Ground (mV) | Sum (mV) | Limit (mV) | Ratio | "
             "Verdict | Source of the limit |",
             "|---|---|---|---|---|---|---|---|---|---|---|"]
    for lim in limits:
        lines.append(f"| {lim['supply']} | {lim['ground'] or '-'} | {' '.join(lim['cells']) or 'all'} | "
                     f"{lim['load']} at {at_um(ext, lim['box'].center())} | {lim['supply_mv']:.2f} | "
                     f"{lim['ground_mv']:.2f} | {lim['sum_mv']:.2f} | {lim['max_mv']:.2f} | {lim['ratio']:.2f} | "
                     f"{lim['verdict']} | {lim['source']} |")
    return lines


def report(ext, cases, header, floor, warn, left_out, warnings, limit, rated, ir=()) -> list[str]:
    lines = list(header)
    lines.append(f"Floor: {floor[0]:.3f} mA ({floor[1]}), a net below it passes without geometry")
    lines.extend(f"[WARNING] {w}" for w in warnings)
    lines.append("")
    lines.append("| Net | I (mA) | Verdict | Stage | Worst ratio | Source of I |")
    lines.append("|---|---|---|---|---|---|")
    # a macro on its own has a case per net, most of them pass at the floor: count those, list the others
    quiet = [c for c in cases if c.bound is not None and c.stage == "floor"]
    for case in sorted((c for c in cases if c not in quiet), key=lambda c: c.net.name):
        worst = max((r["ratio"] for r in case.rows if r["ratio"] is not None), default=None)
        lines.append(f"| {case.net.name} | {case.total_ma:.4f} | {case.status} | {case.stage} | {fmt(worst, 2)} | "
                     f"{'; '.join(case.source_texts())} |")
    if quiet:
        more = "more " if len(quiet) < len(cases) else ""
        lines.append(f"| {len(quiet)} {more}nets | at most {max(c.total_ma for c in quiet):.4f} | pass | floor | - | |")
    fails = [(c, r) for c in cases for r in c.rows if r["ratio"] is not None and r["ratio"] > 1.0]
    warns = [(c, r) for c in cases for r in c.rows if r["ratio"] is not None and warn < r["ratio"] <= 1.0]
    for title, items in ((f"Above the limit ({len(fails)})", fails),
                         (f"Between {warn} and 1 of the limit ({len(warns)})", warns)):
        if not items:
            continue
        items.sort(key=lambda cr: -cr[1]["ratio"])
        shown = items if limit == 0 else items[:limit]
        lines += ["", f"{title}:"] + TABLE_HEAD + [row_line(ext, c, r) for c, r in shown]
    worst_rows = []
    for case in cases:
        per_layer = {}
        for r in case.rows:
            if r["ratio"] is not None and (r["layer"] not in per_layer or r["ratio"] > per_layer[r["layer"]]["ratio"]):
                per_layer[r["layer"]] = r
        worst_rows += [(case, r) for r in per_layer.values()]
    if worst_rows:
        worst_rows.sort(key=lambda cr: (cr[0].net.name, -cr[1]["ratio"]))
        lines += ["", "Worst element per net and layer:"] + TABLE_HEAD + [row_line(ext, c, r) for c, r in worst_rows]
    lines += pad_lines(ext, cases, rated)
    unresolved = [c for c in cases if c.status == "unresolved"]
    if unresolved:
        lines += ["", "Unresolved (the screen fails and the currents of the devices are not known):"]
        for case in unresolved[:UNRESOLVED_LISTED]:
            lines.append(f"  {case.net.name}: {'; '.join(case.notes)}")
            for r in case.rows[:5]:
                box = r["box"]
                lines.append(f"    {r['element']} at ({box.center().x * ext.dbu:.2f}, {box.center().y * ext.dbu:.2f})")
        if len(unresolved) > UNRESOLVED_LISTED:
            lines.append(f"  and {len(unresolved) - UNRESOLVED_LISTED} more unresolved nets")
    notes = [(c, n) for c in cases if c.status != "unresolved" for n in c.notes]
    if notes:
        lines += [""] + [f"Note on {c.net.name}: {n}" for c, n in notes]
    lines += ir_lines(ext, ir)
    drops = [(c, k, v) for c in cases for k, v in c.ir_mv.items()]
    if drops:
        lines += ["", "Static IR drop at the loads (mV, from the sources of the net):"]
        for c, k, v in sorted(drops, key=lambda x: -x[2])[: (limit or len(drops))]:
            lines.append(f"  {c.net.name} {k}: {v:.2f}")
    if left_out:
        lines += ["", "Pad nets without a current in the budget (not checked): " + ", ".join(left_out)]
    return lines


MARKERS_PER_NET = 100  # per net and category, the worst first, so a screen that cannot clear does not bloat the file
MARKERS_TOTAL = 20000  # over all nets, so a macro read with its library cells does not write hundreds of MB
UNRESOLVED_LISTED = 50  # unresolved nets listed with their elements in the report


def write_markers(path, ext, cases, warn, ir=()) -> tuple[int, int]:
    """The worst MARKERS_PER_NET per net and category, over all nets the fails first, then the warnings, then the
    unresolved elements, at most MARKERS_TOTAL, and the worst load instance of each ir_drop limit above warn.
    Returns how many were written and how many were due."""
    due = []  # (rank, -ratio, category, box, text)
    for case in cases:
        count = defaultdict(int)
        for r in sorted(case.rows, key=lambda r: -(r["ratio"] or 0)):
            if r["ratio"] is None:
                rank, category = 2, "unresolved (screen fails)"
            elif r["ratio"] > 1.0:
                rank, category = 0, "above the limit"
            elif r["ratio"] > warn:
                rank, category = 1, f"between {warn} and 1 of the limit"
            else:
                continue
            count[category] += 1
            if count[category] <= MARKERS_PER_NET:
                due.append((rank, -(r["ratio"] or 0), category, r["box"],
                            f"net {case.net.name}, {r['layer'] or r['element']}, I {fmt(r['current_ma'], 4)} mA, "
                            f"limit {fmt(r['limit_ma'], 4)} mA, ratio {fmt(r['ratio'], 2)}"))
    for lim in ir:
        if lim["ratio"] > warn:
            rank, category = (0, "IR drop above its limit") if lim["ratio"] > 1.0 else \
                (1, f"IR drop between {warn} and 1 of its limit")
            due.append((rank, -lim["ratio"], category, lim["box"],
                        f"{lim['load']}: {lim['supply_mv']:.2f} mV on {lim['supply']}"
                        + (f" plus {lim['ground_mv']:.2f} mV on {lim['ground']}" if lim["ground"] else "")
                        + f", limit {lim['max_mv']:.2f} mV, ratio {lim['ratio']:.2f}"))
    due.sort(key=lambda d: d[:2])
    markers = sak_netgraph.Markers(TOOL, ext.top.name, ext.dbu)
    for _rank, _ratio, category, box, text in due[:MARKERS_TOTAL]:
        markers.add(category, box, text)
    markers.save(path)
    return markers.count, len(due)


def debug(args, start: float, text: str) -> None:
    if args.debug:
        print(f"[INFO] {time.time() - start:7.1f} s  {text}", file=sys.stderr, flush=True)


def cmd_check(args) -> None:
    as_json = args.json
    stack = sak_tech.stack(args.tech)
    if stack is None:
        sak_json.fail(TOOL, f"No metal stack for PDK '{args.tech}' (known: {', '.join(sorted(sak_tech.STACKS))})",
                      as_json, sak_json.EXIT_USAGE)
    if bool(args.budget) == bool(args.view):
        sak_json.fail(TOOL, "Give either -b <budget> or -v <view>", as_json, sak_json.EXIT_USAGE)
    if args.state and not args.view:
        sak_json.fail(TOOL, "-s names a state of the view of -v", as_json, sak_json.EXIT_USAGE)
    if (args.black_box or args.keep) and not args.view:
        sak_json.fail(TOOL, "--black-box and --keep are for -v, a budget names its black_box and keep",
                      as_json, sak_json.EXIT_USAGE)
    if args.pixel <= 0 or args.max_nodes <= 0 or not 0 < args.warn <= 1:
        sak_json.fail(TOOL, "--pixel and --max-nodes must be positive, --warn in (0, 1]", as_json,
                      sak_json.EXIT_USAGE)
    if not os.path.isdir(args.workdir):
        sak_json.fail(TOOL, f"Work directory {args.workdir} does not exist", as_json, sak_json.EXIT_USAGE)
    start = time.time()
    try:
        inputs = [sak_json.input_entry(args.layout)]
        black_box, keep, net_pins, views, budget = [], [], [], [], {}
        if args.budget:
            inputs.append(sak_json.input_entry(args.budget))
            budget = read_yaml(args.budget)
            check_keys(args.budget, budget, BUDGET_KEYS)
            base = os.path.dirname(os.path.abspath(args.budget))
            black_box = names(budget.get("black_box"), f"{args.budget}, black_box")
            keep = names(budget.get("keep"), f"{args.budget}, keep")
            net_pins = names(budget.get("net_pins"), f"{args.budget}, net_pins")
            black_box += [p for p in net_pins if p not in black_box]
            for entry in budget.get("views") or []:
                if not isinstance(entry, dict) or "view" not in entry or set(entry) - {"view", "state"}:
                    raise BudgetError(f"{args.budget}: each views entry needs 'view', 'state' is optional")
                if "state" in entry and not isinstance(entry["state"], str):
                    raise BudgetError(f"{args.budget}: state {entry['state']!r} of {entry['view']} is not text, "
                                      f"quote it (YAML reads on, off, yes, no and numbers as other types)")
                path = os.path.join(base, str(entry["view"]))
                inputs.append(sak_json.input_entry(path))
                views.append(read_view(path, entry.get("state")))
            black_box += [v["cell"] for v in views if v["cell"] not in black_box]
            for name, spec in (budget.get("nets") or {}).items():
                for load in (spec.get("loads") or [] if isinstance(spec, dict) else []):
                    if isinstance(load, dict) and "view" in load:
                        where = f"budget net {name}, a load"
                        inputs.append(sak_json.input_entry(load_from_view(load, base, args.layout, where)))
        else:
            inputs.append(sak_json.input_entry(args.view))
            black_box, keep = list(args.black_box), list(args.keep)
            own = read_view(args.view, args.state)
            if gds_digest(args.layout) != own["digest"]:
                raise BudgetError(f"view {args.view} was written for {own['gds']}, not for {args.layout}")
        layout = sak_netgraph.read_layout(args.layout)
        top = sak_netgraph.pick_top(layout, args.cell, args.layout)
        ext = sak_netgraph.Extraction(layout, top, stack, black_box, keep, net_pins=net_pins)
        debug(args, start, f"extraction: {len(ext.node_cond)} polygons, {len(ext.cut_spec)} cuts, {len(ext.nets)} nets")
        ios, rated, limits = [], [], []
        if args.budget:
            warnings = check_views_against_chip(ext, views)
            ios, rated = io_cells(ext), rated_pins(ext)
            cases, left_out, more = build_budget_cases(ext, budget, views, rated)
            limits = ir_limits(ext, budget, cases)
            warnings += more
        else:
            if own["cell"] != top.name:
                raise BudgetError(f"view {args.view} is for cell {own['cell']}, the layout's cell is {top.name}")
            cases, left_out, warnings = build_view_cases(ext, own), [], []
        checked = {case.net.index for case in cases}
        lost = ext.cuts_on_pinless_black_boxes([c for c in ext.dangling_cuts() if any(
            n >= 0 and ext.node_net[n] in checked for n in (ext.cut_lower[c], ext.cut_upper[c]))])
        if lost:
            warnings.append(f"{sum(lost.values())} cuts land on black boxes without pin shapes, whose metal the black "
                            f"box drops, so those connections are lost: "
                            + ", ".join(f"{k} {v}" for k, v in list(lost.items())[:5])
                            + " (keep those cells or give them pins)"
                            + (" (the first 5000 dangling cuts looked at)" if ext.pinless_truncated else ""))
        landed = ext.lost_landings(checked)
        if landed:
            warnings.append("parent metal of a checked net lands on black boxes outside their pin shapes, so those "
                            "connections are lost and the current takes the pins: "
                            + ext.lost_text(landed, 5)
                            + " (keep those cells, read their sub-blocks as black boxes, or extend their pins)")
        floor = floor_ma(stack)
        for case in cases:
            judge(ext, case, floor[0], args.pixel, args.max_nodes, args.warn, ios)
            case.pads = pad_table(case)
            rate_pins(ext, case, rated)
            hint_io_cell(ext, case, ios)
            debug(args, start, f"{case.net.name}: {case.total_ma:.4f} mA, {case.status} at {case.stage}")
        warnings += judge_ir(ext, limits)
        unresolved = [c for c in cases if c.status == "unresolved"]
        if unresolved:
            # an unresolved supply net reads like a pass in a table, so say at the top what it means
            pinned = sorted((c for c in unresolved if c.pin_ma), key=lambda c: -c.pin_ma)
            warnings.append(f"{len(unresolved)} nets stay unresolved, so their wiring is not checked, since the "
                            f"current of each device is not known"
                            + (": among them the nets with a pin current, "
                               + ", ".join(f"{c.net.name} {c.pin_ma:.3f} mA" for c in pinned[:5]) if pinned else "")
                            + " (a budget that gives the cells their currents solves them)")
    except (sak_json.InputError, sak_netgraph.LayoutError, BudgetError) as exc:
        sak_json.fail(TOOL, str(exc), as_json)

    seconds = round(time.time() - start, 1)
    stem = os.path.join(args.workdir, f"{top.name}_current_density")
    header = [f"Current density of {top.name} in {args.layout} (PDK {sak_tech.tech_key(args.tech)}, {seconds} s)",
              f"Limits: {stack['limits_source']}, resistance: {stack['resistance_source']}",
              f"Currents: {args.budget or (args.view + ', ' + own['source'])}"]
    if black_box:
        header.append(f"Black boxes: {' '.join(black_box)}" + (f", kept: {' '.join(keep)}" if keep else "")
                      + (f", pins as whole nets: {' '.join(net_pins)}" if net_pins else ""))
    written, due = write_markers(stem + ".lyrdb", ext, cases, args.warn, limits)
    if written < due:
        warnings.append(f"the marker file holds {written} of {due} markers (the cap), the fails first")
    with open(stem + ".rpt", "w", encoding="utf-8") as fh:
        fh.write("\n".join(report(ext, cases, header, floor, args.warn, left_out, warnings, 0, rated, limits)) + "\n")

    failed = [c for c in cases if c.status == "fail"]
    ir_failed = [lim for lim in limits if lim["verdict"] == "fail"]
    body = {
        "cell": top.name, "pdk": sak_tech.tech_key(args.tech), "seconds": seconds,
        "floor_ma": floor[0], "warn": args.warn, "report": stem + ".rpt", "markers": stem + ".lyrdb",
        "markers_written": written, "markers_due": due,
        "nets": sak_json.cap([{
            "net": c.net.name, "current_ma": round(c.total_ma, 6), "verdict": c.status, "stage": c.stage,
            "worst_ratio": max((r["ratio"] for r in c.rows if r["ratio"] is not None), default=None),
            "sources_of_current": c.source_texts(), "notes": c.notes,
            "pads": [{"at_um": [round(p["box"].center().x * ext.dbu, 3), round(p["box"].center().y * ext.dbu, 3)],
                      "io_cell": p["cell"][0] if p["cell"] else None, "current_ma": round(p["current_ma"], 6),
                      "drop_mv": None if p["drop_mv"] is None else round(p["drop_mv"], 4),
                      "limit_ma": None if p["limit_ma"] is None else round(p["limit_ma"], 4)} for p in c.pads]}
            for c in cases], args.max),
        "nets_total": len(cases),
        "ir_drop": [{
            "supply": lim["supply"], "ground": lim["ground"], "cells": lim["cells"], "max_mv": lim["max_mv"],
            "worst_load": lim["load"], "at_um": [round(lim["box"].center().x * ext.dbu, 3),
                                                 round(lim["box"].center().y * ext.dbu, 3)],
            "supply_mv": round(lim["supply_mv"], 4), "ground_mv": round(lim["ground_mv"], 4),
            "sum_mv": round(lim["sum_mv"], 4), "ratio": round(lim["ratio"], 4), "verdict": lim["verdict"],
            "source": lim["source"]} for lim in limits],
        "rated_pins": sak_json.cap([{
            "pin": f"{p['cell']}/{p['pin']}", "net": ext.nets[p["net"]].name, "rating_ma": p["limit_ma"],
            "at_um": [round(p["point"][0] * ext.dbu, 3), round(p["point"][1] * ext.dbu, 3)],
            "current_ma": round(p["row"]["current_ma"], 6) if p.get("row") else None,
            "ratio": round(p["row"]["ratio"], 4) if p.get("row") else None} for p in rated], args.max),
        "failed": [c.net.name for c in failed],
        "unresolved": [c.net.name for c in cases if c.status == "unresolved"],
        "pad_nets_without_current": left_out, "warnings": warnings, "cap": args.max,
    }
    status = "findings" if failed or ir_failed else "ok"
    text = "\n".join(report(ext, cases, header, floor, args.warn, left_out, warnings, args.max, rated, limits)
                     + ["", f"Report: {body['report']}", f"Markers: {body['markers']}"])
    sak_json.emit(TOOL, status, inputs, body, as_json, text)
    sys.exit(sak_json.EXIT_FINDINGS if failed or ir_failed else sak_json.EXIT_OK)


# --- view -----------------------------------------------------------------------------------------------------------

NUMBER = r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?"


def read_data(path: str) -> dict:
    """Pin currents in A from lines '<pin> <value>' (or '<pin> = <value>')."""
    values = {}
    try:
        with open(path, encoding="utf-8") as fh:
            for raw in fh:
                line = raw.strip()
                if not line or line.startswith("#"):
                    continue
                match = re.fullmatch(rf"(\S+?)\s*=?\s*({NUMBER})", line)
                if not match:
                    raise BudgetError(f"{path}: cannot read line '{line}', expected '<pin> <ampere>'")
                values[match.group(1)] = float(match.group(2))
    except OSError as exc:
        raise BudgetError(f"cannot read {path}: {exc.strerror}") from exc
    if not values:
        raise BudgetError(f"{path} holds no '<pin> <ampere>' line")
    return values


def sta_total_power(path: str) -> float:
    """The total power (W) of the first Total line of an OpenSTA report_power."""
    try:
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                match = re.match(rf"\s*Total\s+({NUMBER})\s+({NUMBER})\s+({NUMBER})\s+({NUMBER})", line)
                if match:
                    return float(match.group(4))
    except OSError as exc:
        raise BudgetError(f"cannot read {path}: {exc.strerror}") from exc
    raise BudgetError(f"{path} has no 'Total' line of report_power")


def cell_pins(gds: str, cell: str | None, stack: dict) -> tuple[str, set]:
    layout = sak_netgraph.read_layout(gds)
    top = sak_netgraph.pick_top(layout, cell, gds)
    found = set()
    for cond in stack["conductors"]:
        for spec in (cond.get("label"), cond.get("pin")):
            if spec is None:
                continue
            li = layout.find_layer(spec[0], spec[1])
            if li is None:
                continue
            for shape in top.shapes(li).each():
                if shape.is_text():
                    found.add(shape.text.string)
    return top.name, found


def scalar(text) -> str:
    """A YAML scalar that reads back as the same text (quoted where YAML would read another type)."""
    return yaml.safe_dump(str(text), width=1000).strip().splitlines()[0]


def cmd_view(args) -> None:
    as_json = args.json
    stack = sak_tech.stack(args.tech)
    if stack is None:
        sak_json.fail(TOOL, f"No metal stack for PDK '{args.tech}' (known: {', '.join(sorted(sak_tech.STACKS))})",
                      as_json, sak_json.EXIT_USAGE)
    if sum(1 for x in (args.data, args.current, args.sta_power) if x) != 1:
        sak_json.fail(TOOL, "Give exactly one of --data, --current or --sta-power", as_json, sak_json.EXIT_USAGE)
    if args.sta_power and (not args.supply or not args.ground):
        sak_json.fail(TOOL, "--sta-power needs --supply <pin>=<V> and --ground <pin>", as_json, sak_json.EXIT_USAGE)
    if not re.fullmatch(r"[A-Za-z0-9_.-]+", args.state) or yaml.safe_load(args.state) != args.state:
        sak_json.fail(TOOL, f"State '{args.state}' must be letters, digits, '_', '.' or '-' and read back as text "
                      f"in YAML (not on, off, yes, no, true, false or a number)", as_json, sak_json.EXIT_USAGE)
    try:
        inputs = [sak_json.input_entry(args.gds)]
        name, pins = cell_pins(args.gds, args.cell, stack)
        if args.data:
            inputs.append(sak_json.input_entry(args.data))
            amps = read_data(args.data)
        elif args.current:
            amps = {}
            for item in args.current:
                match = re.fullmatch(rf"(\S+)=({NUMBER})", item)
                if not match:
                    raise BudgetError(f"--current {item}: expected <pin>=<mA>")
                amps[match.group(1)] = float(match.group(2)) * 1e-3
        else:
            inputs.append(sak_json.input_entry(args.sta_power))
            match = re.fullmatch(rf"(\S+)=({NUMBER})", args.supply)
            if not match or float(match.group(2)) <= 0:
                raise BudgetError(f"--supply {args.supply}: expected <pin>=<volt> with a positive voltage")
            amp = sta_total_power(args.sta_power) / float(match.group(2))
            amps = {match.group(1): amp, args.ground: -amp}
        by_lower = {p.lower(): p for p in pins}
        pins_ma = {}
        for key, value in amps.items():
            pin = key if key in pins else by_lower.get(key.lower())
            if pin is None:
                raise BudgetError(f"'{key}' is no pin label of {name} in {args.gds} (pins: {', '.join(sorted(pins))})")
            pins_ma[pin] = value * 1e3
        digest = gds_digest(args.gds)
    except (sak_json.InputError, sak_netgraph.LayoutError, BudgetError) as exc:
        sak_json.fail(TOOL, str(exc), as_json)

    warnings = []
    balance = sum(pins_ma.values())
    if abs(balance) > 0.01 * max(abs(v) for v in pins_ma.values()) + 1e-6:
        warnings.append(f"the pin currents of state {args.state} sum to {balance:.6f} mA, not to 0")
    states = {}
    if os.path.exists(args.output):
        try:
            old = read_yaml(args.output)
        except BudgetError:
            old = {}
        if old.get("cell") == name and old.get("gds_digest") == digest:
            states = dict(old.get("states") or {})
        elif old.get("states"):
            dropped = sorted(str(s) for s in old["states"] if str(s) != args.state)
            if dropped:
                warnings.append(f"the GDS changed since {args.output} was written, its states "
                                f"{', '.join(dropped)} are dropped, write them again")
    states[args.state] = {"source": args.source, "pins_ma": pins_ma}
    rel = os.path.relpath(os.path.abspath(args.gds), os.path.dirname(os.path.abspath(args.output)))
    lines = [f"# Current view of {name}: the average current into each pin (mA) per state.",
             f"# Written by {TOOL}.py view, do not edit, write it again instead.",
             f"cell: {scalar(name)}", f"gds: {scalar(rel)}", f"gds_digest: {digest}", "states:"]
    for state in sorted(states, key=str):
        entry = states[state]
        lines.append(f"  {scalar(state)}:")
        lines.append(f"    source: {scalar(entry.get('source', ''))}")
        lines.append("    pins_ma:")
        for pin in sorted(entry.get("pins_ma") or {}, key=str):
            lines.append(f"      {scalar(pin)}: {float(entry['pins_ma'][pin]):.6g}")
    try:
        with open(args.output, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    except OSError as exc:
        sak_json.fail(TOOL, f"cannot write {args.output}: {exc.strerror}", as_json, sak_json.EXIT_USAGE)
    body = {"view": args.output, "cell": name, "state": args.state, "pins_ma": pins_ma, "warnings": warnings}
    text = "\n".join([f"[WARNING] {w}" for w in warnings]
                     + [f"Wrote state {args.state} of {name} to {args.output}: "
                        + ", ".join(f"{p} {v:.6g} mA" for p, v in sorted(pins_ma.items()))])
    sak_json.emit(TOOL, "ok", inputs, body, as_json, text)


def main() -> None:
    parser = sak_json.SakArgumentParser(tool=TOOL, description="Check the DC current density of the wires and cuts "
                                        "of a layout against the PDK limits, or write a current view.")
    # the subcommand parsers are SakArgumentParsers too and bring their own --json and --max
    sub = parser.add_subparsers(dest="command", required=True)
    check = sub.add_parser("check", help="check a layout", tool=TOOL)
    check.add_argument("layout", help="GDS2 or OASIS layout (optionally gzipped)")
    check.add_argument("-t", "--tech", default=os.getenv("PDK"), metavar="PDK",
                       help="PDK of the metal stack (default: environment variable PDK)")
    check.add_argument("-c", "--cell", metavar="CELL", help="cell to check (default: the single top cell)")
    check.add_argument("-b", "--budget", metavar="YAML",
                       help="current budget of a chip, or of a macro whose cells carry its current")
    check.add_argument("-v", "--view", metavar="YAML", help="current view of the cell itself (a macro)")
    check.add_argument("-s", "--state", metavar="STATE", help="state of the view (default: its only state)")
    check.add_argument("--black-box", action="append", default=[], metavar="GLOB",
                       help="with -v: cells read only by their pin shapes, such as the standard cells of a digital "
                            "macro (repeatable)")
    check.add_argument("--keep", action="append", default=[], metavar="GLOB",
                       help="with -v: cells read in full although a --black-box glob matches (repeatable)")
    check.add_argument("--pixel", type=float, default=0.5, metavar="UM",
                       help="pixel of the resistive solve on the thin metals (default: 0.5)")
    check.add_argument("--max-nodes", type=int, default=1000000, metavar="N",
                       help="raise the pixel until one net has at most N mesh nodes (default: 1000000)")
    check.add_argument("--warn", type=float, default=0.5, metavar="RATIO",
                       help="list elements above this fraction of their limit as warnings (default: 0.5)")
    check.add_argument("-w", "--workdir", default=".", metavar="DIR",
                       help="directory for the report and the marker database (default: current directory)")
    check.add_argument("-d", "--debug", action="store_true", help="print the time of each stage on stderr")
    view = sub.add_parser("view", help="write a current view", tool=TOOL)
    view.add_argument("-o", "--output", required=True, metavar="YAML", help="view file to write or update")
    view.add_argument("--gds", required=True, help="GDS of the cell, its digest goes into the view")
    view.add_argument("--cell", help="cell in the GDS (default: the single top cell)")
    view.add_argument("--state", default="default", help="name of the operating state (default: default)")
    view.add_argument("--source", required=True, help="where the currents come from (bench, corner, temperature)")
    view.add_argument("-t", "--tech", default=os.getenv("PDK"), metavar="PDK",
                      help="PDK of the pin label layers (default: environment variable PDK)")
    view.add_argument("--data", metavar="FILE", help="lines '<pin> <ampere>', current into the cell positive")
    view.add_argument("--current", action="append", metavar="PIN=MA", help="a pin current in mA (repeatable)")
    view.add_argument("--sta-power", metavar="REPORT", help="OpenSTA report_power, its total power")
    view.add_argument("--supply", metavar="PIN=V", help="supply pin and voltage for --sta-power")
    view.add_argument("--ground", metavar="PIN", help="ground pin for --sta-power")
    args = parser.parse_args()
    # a --json before the subcommand lands in the main parser, whose value the subcommand's default overwrites
    args.json = args.json or "--json" in sys.argv[1:]
    if args.command == "check":
        cmd_check(args)
    else:
        cmd_view(args)


if __name__ == "__main__":
    sak_json.run(TOOL, main)
