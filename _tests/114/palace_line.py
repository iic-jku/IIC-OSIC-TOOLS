# SPDX-FileCopyrightText: 2026-2027 Patrick Fath
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# palace_line.py model <stackup.xml>            write the Palace model of a TopMetal1 line over Metal1
# palace_line.py check <port-S.csv>             compare L and C per length of the line with the reference

import cmath
import csv
import json
import math
import os
import sys

WIDTH, LENGTH, GROUND = 6, 400, 40  # in um, the ground plane is 2 x GROUND wide
FREQUENCY = 20e9
PORT_IMPEDANCE = 50

# Own 2D calculations of the cross-section at 20 GHz, with the heights and sheet resistances of the process specification. L includes the skin effect.
# They are not measurements.
L_REFERENCE, L_LIMIT = 338.5, 0.05  # nH/m
C_REFERENCE, C_LIMIT = 137.8, 0.10  # pF/m, the ends of the line and the ports add capacitance in 3D


def model(stackup):
    from gds2palace import gds_reader, simulation_setup, stackup_reader

    ports = simulation_setup.all_simulation_ports()
    for number, voltage in ((1, 1), (2, 0)):  # the line is symmetric, one excitation is enough
        ports.add_port(simulation_setup.simulation_port(
            portnumber=number, voltage=voltage, port_Z0=PORT_IMPEDANCE, source_layernum=200 + number,
            from_layername="Metal1", to_layername="TopMetal1", direction="z"))

    materials, dielectrics, metals = stackup_reader.read_substrate(stackup)
    polygons = gds_reader.all_polygons_list()
    line = metals.getbylayername("TopMetal1").layernum
    ground = metals.getbylayername("Metal1").layernum
    polygons.add_rectangle(x1=0, y1=-GROUND, x2=LENGTH, y2=GROUND, layernum=ground)
    polygons.add_rectangle(x1=0, y1=-WIDTH / 2, x2=LENGTH, y2=WIDTH / 2, layernum=line)
    for number, x in ((1, 0), (2, LENGTH)):
        polygons.add_rectangle(x1=x, y1=-WIDTH / 2, x2=x, y2=WIDTH / 2, layernum=200 + number, is_port=True)

    settings = {
        "unit": 1e-6, "margin": 80, "fstart": FREQUENCY, "fstop": FREQUENCY, "fpoint": [FREQUENCY],
        "refined_cellsize": 2, "cells_per_wavelength": 10, "meshsize_max": 60, "adaptive_mesh_iterations": 0, "no_gui": True,
        "simulation_ports": ports, "materials_list": materials, "dielectrics_list": dielectrics, "metals_list": metals,
        "layernumbers": metals.getlayernumbers() + ports.portlayers, "allpolygons": polygons,
        "sim_path": os.getcwd(), "model_basename": "line",
    }
    config_name, _ = simulation_setup.create_palace(ports.all_active_excitations(), settings)
    with open(config_name) as f:
        config = json.load(f)
    config["Solver"]["Driven"] = {"Samples": [{"Type": "Point", "Freq": [FREQUENCY / 1e9], "SaveStep": 0}], "AdaptiveTol": 0}
    with open("config_line.json", "w") as f:
        json.dump(config, f, indent=1)


def check(path):
    with open(path) as f:
        rows = [{key.strip(): float(value) for key, value in row.items()} for row in csv.DictReader(f)]
    if len(rows) != 1 or abs(rows[0]["f (GHz)"] * 1e9 / FREQUENCY - 1) > 1e-6:
        print(f"{path} does not hold one result at {FREQUENCY / 1e9:g} GHz")
        return False
    row = rows[0]

    def s(i):
        return 10 ** (row[f"|S[{i}][1]| (dB)"] / 20) * cmath.exp(1j * math.radians(row[f"arg(S[{i}][1]) (deg.)"]))

    # chain matrix of a symmetric two-port, A = cosh(gamma l) and B = Z0 sinh(gamma l)
    s11, s21 = s(1), s(2)
    a = (1 - s11**2 + s21**2) / (2 * s21)
    b = PORT_IMPEDANCE * ((1 + s11) ** 2 - s21**2) / (2 * s21)
    gamma_l = cmath.acosh(a)
    z0 = b / cmath.sinh(gamma_l)
    scale = 2 * math.pi * FREQUENCY * LENGTH * 1e-6
    inductance = (gamma_l * z0).imag / scale * 1e9
    capacitance = (gamma_l / z0).imag / scale * 1e12
    print(f"L = {inductance:.1f} nH/m (reference {L_REFERENCE}), C = {capacitance:.1f} pF/m (reference {C_REFERENCE})")
    return abs(inductance / L_REFERENCE - 1) < L_LIMIT and abs(capacitance / C_REFERENCE - 1) < C_LIMIT


if sys.argv[1] == "model":
    model(sys.argv[2])
else:
    sys.exit(0 if check(sys.argv[2]) else 1)
