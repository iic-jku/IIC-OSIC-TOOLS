# SPDX-FileCopyrightText: 2026 IIC-OSIC-TOOLS contributors
# SPDX-License-Identifier: Apache-2.0

import json
import math
import os
from pathlib import Path
import xml.etree.ElementTree as ET

import gds2openEMS
import gds2palace
import gdstk
from openEMS import openEMS


def routing_layers(pdk):
    # The KLayout maps also contain pin and obstruction purposes.
    names = [f"Metal{i}" for i in range(1, 6)] + [f"Via{i}" for i in range(1, 5)]
    aliases = {}
    if pdk == "sky130A":
        names.extend(["LI", "Mcon"])
        aliases = {"LI": "li1", "Via1": "via", **{f"Metal{i}": f"met{i}" for i in range(1, 6)}}

    tech = Path(os.environ["PDK_ROOT"]) / pdk / "libs.tech/klayout/tech"
    layer_map = tech / ("sky130A.map" if pdk == "sky130A" else "gf180mcu.map")
    pairs = {}
    for line in layer_map.read_text().splitlines():
        fields = line.split()
        if len(fields) >= 4 and {"NET", "VIA"}.intersection(fields[1].split(",")):
            pairs[fields[0].lower()] = (int(fields[2]), int(fields[3]))
    return {name: pairs[aliases.get(name, name).lower()] for name in names}


def build_line(pdk, tool, workflow, pairs):
    xml = Path("/foss/examples/em-stackups") / f"{pdk}.xml"
    print(f"[INFO] Checking {xml} with {tool}")
    layers = ET.parse(xml).findall("ELayers/Layers/Layer")
    actual = {layer.attrib["Name"]: (int(layer.attrib["Layer"]), int(layer.get("Datatype", 0)))
              for layer in layers}
    if len(actual) != len(layers) or actual.keys() != pairs.keys():
        raise ValueError(f"{xml}: missing, duplicate or unexpected layer in {list(actual)}")
    for name, pair in pairs.items():
        if actual[name] != pair:
            raise ValueError(f"{xml}: {name} has {actual[name]}, expected {pair}")

    materials, dielectrics, metals = workflow.stackup_reader.read_substrate(str(xml))
    stack = sorted(metals.metals, key=lambda layer: layer.zmin)
    if len(stack) != len(pairs):
        raise ValueError(f"{xml}: reader returned {len(stack)} layers, expected {len(pairs)}")
    for lower, upper in zip(stack, stack[1:]):
        if not math.isclose(lower.zmax, upper.zmin):
            raise ValueError(f"{xml}: {lower.name} and {upper.name} do not meet")

    # Die and air thickness are variables that a model script can override.
    nominal = {d.name: d.thickness for d in dielectrics.dielectrics}
    _, thinned, _ = workflow.stackup_reader.read_substrate(
        str(xml), variable_overrides={"total_thickness": 100, "air_thickness": 50})
    changed = {d.name: d.thickness for d in thinned.dielectrics}
    back_end = nominal["Oxide"] + nominal["Nitride"]
    if not (math.isclose(nominal["Substrate"] + back_end, 200) and math.isclose(nominal["AIR"], 100)
            and math.isclose(changed["Substrate"] + back_end, 100) and math.isclose(changed["AIR"], 50)):
        raise ValueError(f"{xml}: total_thickness or air_thickness is not applied")

    sim = workflow.simulation_setup
    fdtd = tool == "openems"
    out = Path.cwd() / pdk / tool
    out.mkdir(parents=True)
    lib = gdstk.Library()
    cell = lib.new_cell("LINE")
    cell.add(gdstk.rectangle((-10, -16), (50, 16), *pairs["Metal1"]))
    cell.add(gdstk.rectangle((0, -4), (40, 4), *pairs["Metal5"]))
    ports = sim.all_simulation_ports()
    for number, x in enumerate((0, 40), 1):
        # Palace uses a sheet at the end of the line, openEMS a finite port.
        dx = (2 if x == 0 else -2) if fdtd else 0
        cell.add(gdstk.rectangle((x, -4), (x + dx, 4), layer=200 + number))
        ports.add_port(sim.simulation_port(portnumber=number, voltage=1, port_Z0=50,
                       source_layernum=200 + number, from_layername="Metal1",
                       to_layername="Metal5", direction="z"))
    lib.write_gds(out / "line.gds")
    numbers = metals.getlayernumbers() + ports.portlayers
    polygons = workflow.gds_reader.read_gds(str(out / "line.gds"), numbers, purposelist=[0],
                                           metals_list=metals, preprocess=False, merge_polygon_size=0)
    expected = {int(m.layernum) for m in metals.metals if m.name in ("Metal1", "Metal5")}
    expected.update(ports.portlayers)
    if {int(p.layernum) for p in polygons.polygons} != expected or len(expected) != 4:
        raise ValueError(f"{xml}: expected Metal1, Metal5 and two ports")

    settings = dict(unit=1e-6, margin=20, simulation_ports=ports, materials_list=materials,
                    dielectrics_list=dielectrics, metals_list=metals, layernumbers=numbers,
                    allpolygons=polygons, sim_path=str(out), model_basename="line",
                    preview_only=False, no_gui=True, refined_cellsize=2 if fdtd else 5,
                    fstop=100e9, cells_per_wavelength=10)
    if fdtd:
        settings.update(fstart=0, numfreq=101, Boundaries=["PEC"] * 6,
                        energy_limit=-40, excite_portnumbers=[1])
        solver = openEMS(EndCriteria=1e-4)
        solver.SetGaussExcite(50e9, 50e9)
        solver.SetBoundaryCond(settings["Boundaries"])
        sim.setupSimulation(FDTD=solver, settings=settings)
        solver.GetCSX().Write2XML(str(out / "line.xml"))
        model = ET.parse(out / "line.xml")
        for name in ("Metal1", "Metal5"):
            if model.find(f".//Material[@Name='{name}']//LinPoly") is None:
                raise ValueError(f"{xml}: missing {name} in the openEMS model")
    else:
        settings.update(fstart=90e9, fstep=10e9, meshsize_max=30,
                        adaptive_mesh_iterations=0, order=2, boundary=["PEC"] * 6)
        sim.create_palace(ports.all_active_excitations(), settings)
        config = json.loads((out / "config.json").read_text())
        mesh = out / config["Model"]["Mesh"]
        data = mesh.read_bytes()
        for marker in (b'"Metal1_', b'"Metal5_', b"$Elements"):
            if marker not in data:
                raise ValueError(f"{xml}: missing {marker} in the Palace mesh")
    print(f"[INFO] Built {pdk} {tool} line with {len(pairs)} routing layers.")


for pdk in ("sky130A", "gf180mcuD"):
    pairs = routing_layers(pdk)
    build_line(pdk, "openems", gds2openEMS, pairs)
    build_line(pdk, "palace", gds2palace, pairs)
