#!/usr/bin/env python3
# ========================================================================
# Layer names and metal stacks of the supported PDKs for the sak helper commands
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
# Imported by the sak-*.py helpers (not a command itself).
# ========================================================================

"""Layer names of a PDK, read from its KLayout layer properties file, and the metal stacks of the PDKs."""

import os
import re
import xml.etree.ElementTree as ET

# PDK name -> path of the .lyp file below $PDK_ROOT. The same files as the TECHS table of sak-render.py.
LYP_FILES = {
    "ihp-sg13g2": ("ihp-sg13g2", "libs.tech", "klayout", "tech", "sg13g2.lyp"),
    "ihp-sg13cmos5l": ("ihp-sg13cmos5l", "libs.tech", "klayout", "tech", "sg13cmos5l.lyp"),
    "gf180mcud": ("gf180mcuD", "libs.tech", "klayout", "tech", "gf180mcu.lyp"),
    "sky130a": ("sky130A", "libs.tech", "klayout", "tech", "sky130A.lyp"),
    "asap7": ("asap7", "libs.tech", "klayout", "tech", "asap7.lyp"),
}

ALIASES = {
    "sg13g2": "ihp-sg13g2",
    "sg13cmos5l": "ihp-sg13cmos5l",
    "cmos5l": "ihp-sg13cmos5l",
    "gf180mcu": "gf180mcud",
    "gf180": "gf180mcud",
    "sky130": "sky130a",
    "asap7sc7p5t": "asap7",
}

# The source of a .lyp entry is "[name ]layer/datatype@view"
SOURCE_RE = re.compile(r"^(?:(?P<name>.*\S)\s+)?(?P<layer>\d+)/(?P<datatype>\d+)(?:@.*)?$")


def tech_key(pdk: str) -> str | None:
    """The key of LYP_FILES for a PDK name or alias, None if the PDK is unknown."""
    key = re.sub(r"[-_.\s]", "", (pdk or "").lower())
    keys = {re.sub(r"[-_.\s]", "", k): k for k in LYP_FILES}
    keys.update({re.sub(r"[-_.\s]", "", a): t for a, t in ALIASES.items()})
    return keys.get(key)


def layer_names(pdk: str, pdk_root: str) -> dict[tuple[int, int], str]:
    """Map (layer, datatype) to the layer name of the PDK's .lyp file.

    The name is the part before ``" - "``, as ``lyp_names_of()`` of sak-render.py takes it (IHP names its entries
    ``Metal1.drawing``, sky130A appends the numbers). gf180mcu leaves the name empty and carries the name in the
    source specification instead. An unknown PDK or a missing or unreadable file gives an empty dict.
    """
    tech = tech_key(pdk)
    if tech is None:
        return {}
    path = os.path.join(pdk_root, *LYP_FILES[tech])
    try:
        root = ET.parse(path).getroot()
    except (OSError, ET.ParseError):
        return {}
    names: dict[tuple[int, int], str] = {}
    for entry in root.iter("properties"):
        match = SOURCE_RE.match((entry.findtext("source") or "").strip())
        if not match:
            continue  # group entries carry a wildcard source
        name = (entry.findtext("name") or "").split(" - ")[0].strip() or (match.group("name") or "")
        if name:
            names.setdefault((int(match.group("layer")), int(match.group("datatype"))), name)
    return names


# Metal stacks for sak_netgraph.py: the conductors and cuts as the KLayout LVS deck of the PDK derives them (drawing
# plus filler, minus slit, minus device bodies), the per-cut rules for the room test and the DC current limits.
# Lengths in um, currents in mA (time-averaged DC), resistances in Ohm.
#
# Conductor keys: layers (joined), minus (subtracted), body (device bodies cut out of the conductor, a polygon that
# touches one is a device terminal that passes DC), metal_body (markers of metal resistors and inductors: the metal
# stays in the net and carries current, as it is metal, and is a device terminal that passes DC, but the pins of a
# black box stay apart across one, as LVS keeps them), terminal ("all": every polygon is a device terminal),
# dc_terminal (those terminals pass DC: the diffusion), terminal_with (a polygon that interacts with these layers is
# a device terminal without DC, a gate or a capacitor plate), pin_terminal_with (the same where its pin layer lies on
# them, which leaves out a wire that only crosses the device, and as terminal_with on a shape of these layers without
# any pin), dc_terminal_with (the same as terminal_with for a terminal that passes DC and has no conductor of this
# table under it, as the base and emitter of an HBT), pin and label (pin shapes and net labels), rs (sheet resistance
# in Ohm/sq, None keeps the conductor out of the resistive solve), min_width, limit (flat_ma up to flat_um wide,
# ma_per_um x width above, None if the PDK publishes no limit).
# Cut keys: layers (joined), and_layers (intersected), minus, lower (conductor names), upper, r (Ohm per cut),
# imax (mA per cut), size, space, enc_lower and enc_upper as (all sides, endcap on two opposite sides).
# Stack keys for pads: io_cells (pattern of the IO cells, a pad belongs to the nearest within a quarter of its
# opening's size), pin_ratings (published DC ratings of IO cell pins, found by their labels: cell, pin, limit_ma,
# series (behind a series resistor, so a net on it alone has no pad and the pin is its source)),
# pin_ratings_source. label_pins: a black box's metal under a label outside its pin shapes is a pin too.

_IHP_LIMIT_M1 = {"flat_ma": 0.36, "flat_um": 0.36, "ma_per_um": 1.0}
_IHP_LIMIT_MN = {"flat_ma": 0.6, "flat_um": 0.3, "ma_per_um": 2.0}
# the markers of cap_cmomi and cap_cmomf, in which LVS also takes the pin shapes of the thin metals as the plates
_IHP_MOM = ((99, 39), (99, 40))


def _ihp_metal(name: str, layer: int, rs: float, min_width: float, limit: dict | None, body: tuple = (),
               terminal_with: tuple = (), pin_terminal_with: tuple = (), dc_terminal_with: tuple = ()) -> dict:
    """An IHP metal: drawing plus filler minus slit, its resistor marker (datatype 29) a metal device."""
    return {"name": name, "layers": [(layer, 0), (layer, 22)], "minus": [(layer, 24)], "body": [],
            "metal_body": [(layer, 29), *body], "terminal_with": list(terminal_with),
            "pin_terminal_with": list(pin_terminal_with), "dc_terminal_with": list(dc_terminal_with), "pin": (layer, 2),
            "label": (layer, 25), "rs": rs, "min_width": min_width, "limit": limit}


def _ihp_cut(name: str, layer: int, lower: str, upper: str, r: float, imax: float, size: float, space: float,
             enc_lower: tuple, enc_upper: tuple, minus: tuple = ()) -> dict:
    """An IHP via layer between two conductors."""
    return {"name": name, "layers": [(layer, 0)], "and_layers": [], "minus": list(minus), "lower": [lower],
            "upper": upper, "r": r, "imax": imax, "size": size, "space": space, "enc_lower": enc_lower,
            "enc_upper": enc_upper}


# Activ minus GatPoly gives the source/drain and tap regions, GatPoly minus the resistor markers the gates and the
# resistor heads (general_derivations.lvs). The process specification gives no limit for either conductor, and the
# resistor bodies, which have one, are devices and not checked here.
_IHP_FEOL = [
    {"name": "Activ", "layers": [(1, 0), (1, 22)], "minus": [(5, 0), (5, 22)], "body": [], "terminal": "all",
     "dc_terminal": True, "terminal_with": [], "pin": (1, 2), "label": None, "rs": None, "min_width": 0.15, "limit": None},
    {"name": "GatPoly", "layers": [(5, 0), (5, 22)], "minus": [], "body": [(128, 0), (24, 0)],
     "terminal_with": [(1, 0), (1, 22)], "pin": (5, 2), "label": None, "rs": None, "min_width": 0.13,
     "limit": None},
]
_IHP_MIM = {"name": "MIM", "layers": [(36, 0)], "minus": [], "body": [], "terminal": "all", "terminal_with": [],
            "pin": None, "label": None, "rs": None, "min_width": 1.14, "limit": None}
_IHP_CONT = {"name": "Cont", "layers": [(6, 0)], "and_layers": [], "minus": [], "lower": ["Activ", "GatPoly"],
             "upper": "Metal1", "r": 22.0, "imax": 0.3, "size": 0.16, "space": 0.18, "enc_lower": (0.07, 0.07),
             "enc_upper": (0.0, 0.05)}
# Vmim joins the MIM top plate to TopMetal1, the deck takes TopVia1 over MIM as Vmim too (cap_derivations.lvs)
_IHP_VMIM = {"name": "Vmim", "layers": [(129, 0), (125, 0)], "and_layers": [(36, 0)], "minus": [],
             "lower": ["MIM"], "upper": "TopMetal1", "r": None, "imax": None, "size": None, "space": None,
             "enc_lower": None, "enc_upper": None}
_IHP_VIA_ENC = (0.005, 0.05)  # Mn.c, Mn.c1 and Vn.c, Vn.c1


def _ihp_pin_ratings(lib: str) -> list[dict]:
    """The analog pad of the IHP IO library: 27 mA on pad, 600 uA on padres (behind the secondary protection)."""
    return [{"cell": f"{lib}_IOPadAnalog", "pin": "pad", "limit_ma": 27.0, "series": False},
            {"cell": f"{lib}_IOPadAnalog", "pin": "padres", "limit_ma": 0.6, "series": True}]


def _linear(ma_per_um: float) -> dict:
    """A wire limit proportional to the drawn width, without a flat band at the minimum width."""
    return {"flat_ma": None, "flat_um": 0.0, "ma_per_um": ma_per_um}


def _sky_metal(name: str, layer: int, rs: float, min_width: float, ma_per_um: float | None,
               body: tuple = (), terminal_with: tuple = ()) -> dict:
    """A sky130 metal: drawing, its resistor marker (datatype 13) a metal device, a MOM capacitor (vpp, 82/64) on it
    a device terminal."""
    return {"name": name, "layers": [(layer, 20)], "minus": [], "body": [], "metal_body": [(layer, 13), *body],
            "terminal_with": [(82, 64), *terminal_with], "pin": (layer, 16), "label": (layer, 5), "rs": rs,
            "min_width": min_width, "limit": _linear(ma_per_um) if ma_per_um else None}


def _sky_cut(name: str, layer: int, lower: str, upper: str, r: float, imax: float, size: float, space: float,
             enc_lower: tuple, enc_upper: tuple, minus: tuple = ()) -> dict:
    """A sky130 via layer (datatype 44) between two conductors."""
    return {"name": name, "layers": [(layer, 44)], "and_layers": [], "minus": list(minus), "lower": [lower],
            "upper": upper, "r": r, "imax": imax, "size": size, "space": space, "enc_lower": enc_lower,
            "enc_upper": enc_upper}


def _plate(name: str, layer: tuple, min_width: float) -> dict:
    """The top plate of a MIM capacitor: every polygon is a device terminal, outside the resistive solve."""
    return {"name": name, "layers": [layer], "minus": [], "body": [], "terminal": "all", "terminal_with": [],
            "pin": None, "label": None, "rs": None, "min_width": min_width, "limit": None}


def _plate_cut(name: str, cut: tuple, plate: tuple, lower: str, upper: str) -> dict:
    """The via that lands on a MIM top plate, without published rules or limits."""
    return {"name": name, "layers": [cut], "and_layers": [plate], "minus": [], "lower": [lower], "upper": upper,
            "r": None, "imax": None, "size": None, "space": None, "enc_lower": None, "enc_upper": None}


# sky130 (sky130.lvs): diff and tap minus poly give the source/drain and tap regions, poly minus its resistor marker
# the gates and resistor heads, licon joins them to li1. The deck cuts the bottom plates of the MIM capacitors (met3
# under capm, met4 under capm2) and the MOM capacitors (under vpp) out of the nets for its devices, here they stay
# metal and mark a terminal without DC. via3 and via4 on a top plate join it to the metal above.
_SKY_FEOL = [
    {"name": "diff", "layers": [(65, 20), (65, 44)], "minus": [(66, 20)], "body": [], "terminal": "all",
     "dc_terminal": True, "terminal_with": [], "pin": None, "label": None, "rs": None, "min_width": 0.15, "limit": None},
    {"name": "poly", "layers": [(66, 20)], "minus": [], "body": [(66, 13)],
     "terminal_with": [(65, 20)], "pin": (66, 16), "label": (66, 5), "rs": None, "min_width": 0.15, "limit": None},
]
# licon has no published limit and no resistance in the tech LEF, and diff and poly stay out of the solve anyway.
# Its enclosures are the larger of diff (licon.5a/c) and poly (licon.8/8a), and li1's of two adjacent edges (li.5).
_SKY_LICON = {"name": "licon", "layers": [(66, 44)], "and_layers": [], "minus": [], "lower": ["diff", "poly"],
              "upper": "li1", "r": None, "imax": None, "size": 0.17, "space": 0.17, "enc_lower": (0.05, 0.08),
              "enc_upper": (0.0, 0.08)}

# gf180mcuD, 5 metals with the 11 kA top metal on Metal5 (gf180mcu.lvs with METAL_LEVEL 5LM): COMP minus Poly2 gives
# the source/drain and tap regions, Poly2 minus res_mk and the poly fuse the gates. A metal is drawing plus dummy fill,
# minus its resistor marker, and the deck reads labels and pin shapes from one datatype (10), with no pin shapes in
# the standard cells (label_pins). The MIM top plate FuseTop sits between Metal4 and Metal5.
_GF_FEOL = [
    {"name": "COMP", "layers": [(22, 0)], "minus": [(30, 0)], "body": [], "terminal": "all", "dc_terminal": True,
     "terminal_with": [],
     "pin": None, "label": None, "rs": None, "min_width": 0.22, "limit": None},
    {"name": "Poly2", "layers": [(30, 0)], "minus": [], "body": [(110, 5), (125, 5)], "terminal_with": [(22, 0)],
     "pin": None, "label": None, "rs": None, "min_width": 0.18, "limit": None},
]


def _gf_metal(name: str, layer: int, res: int, rs: float, min_width: float, ma_per_um: float,
              terminal_with: tuple = ()) -> dict:
    """A gf180mcu metal: drawing plus dummy fill (datatype 4) minus slot (3), its resistor marker a metal device."""
    return {"name": name, "layers": [(layer, 0), (layer, 4)], "minus": [(layer, 3)], "body": [],
            "metal_body": [(110, res)],
            "terminal_with": list(terminal_with), "pin": (layer, 10), "label": None, "rs": rs,
            "min_width": min_width, "limit": _linear(ma_per_um)}


def _gf_cut(name: str, layer: int, lower: str, upper: str, minus: tuple = ()) -> dict:
    """A gf180mcu via (Vn.1 0.26 um, Vn.2a 0.26 um, 4.5 Ohm, 0.18 mA)."""
    return {"name": name, "layers": [(layer, 0)], "and_layers": [], "minus": list(minus), "lower": [lower],
            "upper": upper, "r": 4.5, "imax": 0.18, "size": 0.26, "space": 0.26,
            "enc_lower": (0.0, 0.06) if lower == "Metal1" else (0.01, 0.06), "enc_upper": (0.01, 0.06)}


# CO.1 0.22 um, CO.2a 0.25 um, COMP and Poly2 overlap 0.07 um (CO.3, CO.4), Metal1 0.005 um and 0.06 um at a line end
# (CO.6, CO.6a). The tech LEF gives no contact resistance, and COMP and Poly2 stay out of the solve anyway.
_GF_CONTACT = {"r": None, "size": 0.22, "space": 0.25, "enc_lower": (0.07, 0.07), "enc_upper": (0.005, 0.06),
               "upper": "Metal1"}

STACKS = {
    "ihp-sg13g2": {
        "limits_source": "SG13G2 Process Specification Rev. 1.2, section 2.15 (11 years at 105 C)",
        "resistance_source": "sg13g2_tech.lef (RPERSQ and RESISTANCE)",
        "rules_source": "SG13G2 Layout Rules Rev. 0.4",
        "temperature_c": 105,
        "pad": {"layers": [(9, 0)], "conductor": "TopMetal2"},
        "io_cells": "sg13g2_IOPad*",
        "pin_ratings": _ihp_pin_ratings("sg13g2"),
        "pin_ratings_source": "sg13g2_io.v, cell_description of sg13g2_IOPadAnalog",
        "conductors": [
            *_IHP_FEOL,
            _ihp_metal("Metal1", 8, 0.135, 0.16, _IHP_LIMIT_M1, pin_terminal_with=_IHP_MOM,
                       dc_terminal_with=((26, 0),)),  # TRANS, the marker of the HBTs
            _ihp_metal("Metal2", 10, 0.103, 0.20, _IHP_LIMIT_MN, pin_terminal_with=_IHP_MOM),
            _ihp_metal("Metal3", 30, 0.103, 0.20, _IHP_LIMIT_MN, pin_terminal_with=_IHP_MOM),
            _ihp_metal("Metal4", 50, 0.103, 0.20, _IHP_LIMIT_MN, pin_terminal_with=_IHP_MOM),
            _ihp_metal("Metal5", 67, 0.103, 0.20, _IHP_LIMIT_MN, terminal_with=((36, 0),),
                       pin_terminal_with=_IHP_MOM),
            _ihp_metal("TopMetal1", 126, 0.021, 1.64, {"flat_ma": None, "flat_um": 0.0, "ma_per_um": 15.0},
                       body=((27, 0),)),
            _ihp_metal("TopMetal2", 134, 0.0145, 2.0, {"flat_ma": None, "flat_um": 0.0, "ma_per_um": 16.0},
                       body=((27, 0),)),
            _IHP_MIM,
        ],
        "cuts": [
            _IHP_CONT,
            _ihp_cut("Via1", 19, "Metal1", "Metal2", 20.0, 0.4, 0.19, 0.22, (0.01, 0.05), _IHP_VIA_ENC),
            _ihp_cut("Via2", 29, "Metal2", "Metal3", 20.0, 0.4, 0.19, 0.22, _IHP_VIA_ENC, _IHP_VIA_ENC),
            _ihp_cut("Via3", 49, "Metal3", "Metal4", 20.0, 0.4, 0.19, 0.22, _IHP_VIA_ENC, _IHP_VIA_ENC),
            _ihp_cut("Via4", 66, "Metal4", "Metal5", 20.0, 0.4, 0.19, 0.22, _IHP_VIA_ENC, _IHP_VIA_ENC),
            _ihp_cut("TopVia1", 125, "Metal5", "TopMetal1", 4.0, 1.4, 0.42, 0.42, (0.10, 0.10), (0.42, 0.42),
                     minus=((36, 0),)),
            _ihp_cut("TopVia2", 133, "TopMetal1", "TopMetal2", 2.2, 10.0, 0.90, 1.06, (0.50, 0.50),
                     (0.50, 0.50)),
            _IHP_VMIM,
        ],
    },
    "ihp-sg13cmos5l": {
        "limits_source": "SG13CMOS5L Process Specification Rev. 0.2, section 3.5 (11 years at 105 C)",
        "resistance_source": "sg13cmos5l_tech.lef (RPERSQ and RESISTANCE)",
        "rules_source": "SG13CMOS5L Layout Rules Rev. 0.1",
        "temperature_c": 105,
        "pad": {"layers": [(9, 0)], "conductor": "TopMetal1"},
        "io_cells": "sg13cmos5l_IOPad*",
        "pin_ratings": _ihp_pin_ratings("sg13cmos5l"),
        "pin_ratings_source": "sg13cmos5l_io.v, cell_description of sg13cmos5l_IOPadAnalog",
        "conductors": [
            *_IHP_FEOL,
            _ihp_metal("Metal1", 8, 0.135, 0.16, _IHP_LIMIT_M1, pin_terminal_with=_IHP_MOM),
            _ihp_metal("Metal2", 10, 0.103, 0.20, _IHP_LIMIT_MN, pin_terminal_with=_IHP_MOM),
            _ihp_metal("Metal3", 30, 0.103, 0.20, _IHP_LIMIT_MN, pin_terminal_with=_IHP_MOM),
            _ihp_metal("Metal4", 50, 0.103, 0.20, _IHP_LIMIT_MN, pin_terminal_with=_IHP_MOM),
            _ihp_metal("TopMetal1", 126, 0.021, 1.64, {"flat_ma": None, "flat_um": 0.0, "ma_per_um": 15.0},
                       body=((27, 0),)),
            _IHP_MIM,
        ],
        "cuts": [
            _IHP_CONT,
            _ihp_cut("Via1", 19, "Metal1", "Metal2", 20.0, 0.4, 0.19, 0.22, (0.01, 0.05), _IHP_VIA_ENC),
            _ihp_cut("Via2", 29, "Metal2", "Metal3", 20.0, 0.4, 0.19, 0.22, _IHP_VIA_ENC, _IHP_VIA_ENC),
            _ihp_cut("Via3", 49, "Metal3", "Metal4", 20.0, 0.4, 0.19, 0.22, _IHP_VIA_ENC, _IHP_VIA_ENC),
            _ihp_cut("TopVia1", 125, "Metal4", "TopMetal1", 4.0, 1.4, 0.42, 0.42, (0.10, 0.10), (0.42, 0.42),
                     minus=((36, 0),)),
            _IHP_VMIM,
        ],
    },
    # li1 has a sheet resistance but no published limit, so it is solved and not judged
    "sky130a": {
        "limits_source": "sky130_fd_sc_hd__nom.tlef (DCCURRENTDENSITY AVERAGE, Iavg_max at Tj = 90 C)",
        "resistance_source": "sky130_fd_sc_hd__nom.tlef (RPERSQ and RESISTANCE)",
        "rules_source": "sky130_fd_sc_hd__nom.tlef (WIDTH, SPACING, ENCLOSURE), licon and li1 from sky130A_mr.drc",
        "temperature_c": 90,
        "pad": {"layers": [(76, 20)], "conductor": "met5"},
        "io_cells": "sky130_ef_io__*_pad",
        "pin_ratings": [],
        "label_pins": True,  # the SRAM and the IO cells mark pins by labels on their metal, without pin shapes
        "conductors": [
            *_SKY_FEOL,
            _sky_metal("li1", 67, 12.8, 0.17, None),
            _sky_metal("met1", 68, 0.125, 0.14, 2.8),
            _sky_metal("met2", 69, 0.125, 0.14, 2.8, body=((82, 24), (69, 17))),
            _sky_metal("met3", 70, 0.047, 0.30, 6.8, body=((82, 24), (70, 17)), terminal_with=((89, 44),)),
            _sky_metal("met4", 71, 0.047, 0.30, 6.8, body=((71, 17),), terminal_with=((97, 44),)),
            _sky_metal("met5", 72, 0.0285, 1.60, 10.17),
            _plate("capm", (89, 44), 1.0),
            _plate("capm2", (97, 44), 1.0),
        ],
        "cuts": [
            _SKY_LICON,
            _sky_cut("mcon", 67, "li1", "met1", 9.30, 0.36, 0.17, 0.19, (0.0, 0.0), (0.03, 0.06)),
            _sky_cut("via", 68, "met1", "met2", 4.50, 0.29, 0.15, 0.17, (0.055, 0.085), (0.055, 0.085)),
            _sky_cut("via2", 69, "met2", "met3", 3.41, 0.48, 0.20, 0.20, (0.04, 0.085), (0.065, 0.065)),
            _sky_cut("via3", 70, "met3", "met4", 3.41, 0.48, 0.20, 0.20, (0.06, 0.09), (0.065, 0.065),
                     minus=((89, 44),)),
            _sky_cut("via4", 71, "met4", "met5", 0.38, 2.49, 0.80, 0.80, (0.19, 0.19), (0.31, 0.31),
                     minus=((97, 44),)),
            _plate_cut("via3_capm", (70, 44), (89, 44), "capm", "met4"),
            _plate_cut("via4_capm2", (71, 44), (97, 44), "capm2", "met5"),
        ],
    },
    "gf180mcud": {
        "limits_source": "GF180MCU Design Manual, section 14.2, tables 14.3 and 14.4 at 125 C, unidirectional "
                         "(the values of the tech LEF gf180mcu_fd_sc_mcu7t5v0__nom.tlef)",
        "resistance_source": "gf180mcu_fd_sc_mcu7t5v0__nom.tlef (RPERSQ and RESISTANCE)",
        "rules_source": "gf180mcu_fd_sc_mcu7t5v0__nom.tlef (WIDTH, SPACING, ENCLOSURE), contacts from the "
                        "KLayout DRC deck (CO rules)",
        "temperature_c": 125,
        "pad": {"layers": [(37, 0)], "conductor": "Metal5"},
        "io_cells": "gf180mcu_fd_io__[!f]*",  # not the fill cells
        "pin_ratings": [],
        "label_pins": True,
        "conductors": [
            *_GF_FEOL,
            _gf_metal("Metal1", 34, 11, 0.090, 0.23, 0.67),
            _gf_metal("Metal2", 36, 12, 0.090, 0.28, 0.67),
            _gf_metal("Metal3", 42, 13, 0.090, 0.28, 0.67),
            _gf_metal("Metal4", 46, 14, 0.090, 0.28, 0.67, terminal_with=((75, 0),)),
            _gf_metal("Metal5", 81, 15, 0.060, 0.44, 1.5),
            _plate("FuseTop", (75, 0), 5.0),  # MIMTM.8a: 25 um2
        ],
        "cuts": [
            {"name": "Contact", "layers": [(33, 0)], "and_layers": [(22, 0)], "minus": [(30, 0)],
             "lower": ["COMP"], "imax": 0.18, **_GF_CONTACT},
            {"name": "PolyContact", "layers": [(33, 0)], "and_layers": [(30, 0)], "minus": [],
             "lower": ["Poly2"], "imax": 0.14, **_GF_CONTACT},
            _gf_cut("Via1", 35, "Metal1", "Metal2"),
            _gf_cut("Via2", 38, "Metal2", "Metal3"),
            _gf_cut("Via3", 40, "Metal3", "Metal4"),
            _gf_cut("Via4", 41, "Metal4", "Metal5", minus=((75, 0),)),
            _plate_cut("Via4_FuseTop", (41, 0), (75, 0), "FuseTop", "Metal5"),
        ],
    },
}


def stack(pdk: str) -> dict | None:
    """The metal stack of a PDK name or alias from STACKS, None if the PDK has none."""
    tech = tech_key(pdk)
    return STACKS.get(tech) if tech else None
