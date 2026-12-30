# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

"""mom25d in the image: the installed package is the pinned checkout, a board
layout read from DXF is solved and checked against closed-form microstrip
formulas and the H-matrix and FFT solvers, its Touchstone output is read by
scikit-rf and mom25d.sparcheck, the chip solver mom25d.skeleton (numba) agrees
with the dense solver on a line over silicon, and the triangle meshes, the 3D
viewer and de-embedded slot ports work without the package triangle."""

import filecmp
import importlib.util
import json
import math
import subprocess
import sys
from pathlib import Path

import ezdxf
import numpy as np
import skrf
import yaml

import shapely
import mom25d
import mom25d.rfpcb.dxfio  # noqa: F401  (needs ezdxf)
from mom25d import Dielectric, GHz, Layout, Solver, Stackup, Substrate, _fast, mm, view3d
from mom25d.dxf import read_layers
from mom25d.skeleton import Slab, Structure

WORK = Path.cwd()
TOOL = Path("/foss/tools/mom25d")
C0 = 299792458.0

# 50 ohm microstrip on 0.508 mm RO4003C with an open stub, the README example
W, LSTUB, H, EPS_R = 1.137, 6.6, 0.508, 3.55  # mm, mm, mm, 1


def check(cond, msg):
    if not cond:
        raise SystemExit(f"[ERROR] {msg}")
    print(f"[INFO] {msg}")


def hammerstad_jensen(u, er):
    """Static Z0 and eps_eff of a microstrip of width/height u."""
    a = 1 + math.log((u**4 + (u / 52) ** 2) / (u**4 + 0.432)) / 49 + math.log(1 + (u / 18.1) ** 3) / 18.7
    b = 0.564 * ((er - 0.9) / (er + 3)) ** 0.053
    eeff = (er + 1) / 2 + (er - 1) / 2 * (1 + 10 / u) ** (-a * b)
    fu = 6 + (2 * math.pi - 6) * math.exp(-((30.666 / u) ** 0.7528))
    z0 = 60 / math.sqrt(eeff) * math.log(fu / u + math.sqrt(1 + 4 / u**2))
    return z0, eeff


def open_end_extension(u, eeff, h):
    """Hammerstad's length extension of an open microstrip end."""
    return 0.412 * h * (eeff + 0.3) * (u + 0.264) / ((eeff - 0.258) * (u + 0.8))


pkg, src = Path(mom25d.__file__).resolve().parent, TOOL / "Engine" / "mom25d"
files = sorted(f.relative_to(src) for f in src.rglob("*") if f.is_file() and "__pycache__" not in f.parts)
have = sorted(f.relative_to(pkg) for f in pkg.rglob("*") if f.is_file() and "__pycache__" not in f.parts and f.suffix != ".pyc")
check(files == have and all(filecmp.cmp(src / f, pkg / f, shallow=False) for f in files),
      f"installed package {pkg} is the checkout in {src}, {len(files)} files")
check(importlib.util.find_spec("triangle") is None, "triangle, which must not be shipped for its license, is not installed")
check(_fast.ENABLED, "numba imports, so mom25d takes its compiled kernels")
pin = {t["name"]: str(t["commit"]) for t in yaml.safe_load(Path("/tool_metadata.yml").read_text(encoding="utf-8"))}
installed = (TOOL / "SOURCES").read_text(encoding="utf-8").split()[1]
check(installed == pin["mom25d"], f"installed commit {installed} is the pin of /tool_metadata.yml")

# The layout comes from a DXF in mm, as a board export gives it.
doc = ezdxf.new()
doc.header["$INSUNITS"] = 4
msp = doc.modelspace()
line = [(-W / 2 - 2, -W / 2), (W / 2 + 2, -W / 2), (W / 2 + 2, W / 2), (-W / 2 - 2, W / 2)]
stub = [(-W / 2, W / 2), (W / 2, W / 2), (W / 2, W / 2 + LSTUB), (-W / 2, W / 2 + LSTUB)]
for pts in (line, stub):
    msp.add_lwpolyline(pts, close=True, dxfattribs={"layer": "top"})
doc.saveas(WORK / "stub.dxf")
polys = read_layers(str(WORK / "stub.dxf"), 1e-3)["top"]["polygons"]
areas = sorted(p.area for p in polys)
want = sorted([(W + 4) * W * 1e-6, W * LSTUB * 1e-6])
check(len(polys) == 2 and np.allclose(areas, want, rtol=1e-9), f"DXF polygons read in m^2: {areas}")

lay = Layout()
for p in polys:
    lay.add_polygon(p)
w = W * mm
lay.add_port("P1", ref=(-w / 2 - 2 * mm, 0), direction="-x", width=w, length=15 * mm)
lay.add_port("P2", ref=(w / 2 + 2 * mm, 0), direction="+x", width=w, length=15 * mm)
mesh = lay.mesh(max_cell=0.5 * mm, edge_cell=0.08 * mm)
sub = Substrate(eps_r=EPS_R, h=H * mm, tand=0.0027, sigma=5.8e7)
sol = Solver(mesh, sub)
# 0.1 GHz steps around the stub notch, coarse elsewhere
freqs = np.concatenate([[1, 2, 3, 4, 5, 5.5], np.arange(6, 7.55, 0.1), [8, 9, 10]]) * GHz
res = sol.sweep(freqs)
S = res.renormalize(50)

z0_hj, eeff_hj = hammerstad_jensen(W / H, EPS_R)
z0, eeff = float(np.real(res.z0_line[0, 0])), float(np.real(res.eeff[0, 0]))
check(abs(z0 / z0_hj - 1) < 0.03, f"Z0 at 1 GHz {z0:.2f} ohm, Hammerstad-Jensen {z0_hj:.2f} ohm")
check(abs(eeff / eeff_hj - 1) < 0.03, f"eps_eff at 1 GHz {eeff:.3f}, Hammerstad-Jensen {eeff_hj:.3f}")

# Quarter-wave resonance of the stub with its open end, without the T-junction
s21 = 20 * np.log10(np.abs(S[:, 1, 0]))
i = int(np.argmin(s21))
f_qw = C0 / (4 * (LSTUB + open_end_extension(W / H, eeff_hj, H)) * 1e-3 * math.sqrt(eeff_hj))
check(abs(freqs[i] / f_qw - 1) < 0.05 and s21[i] < -20,
      f"stub notch {s21[i]:.1f} dB at {freqs[i] / GHz:.2f} GHz, quarter wave {f_qw / GHz:.2f} GHz")
check(s21[0] > -0.3, f"S21 at 1 GHz {s21[0]:.2f} dB")
recip = float(np.max(np.abs(S[:, 0, 1] - S[:, 1, 0])))
check(recip < 1e-5, f"reciprocal, max |S12 - S21| {recip:.1e}")
sv = float(np.max(np.linalg.svd(S, compute_uv=False)))
check(sv < 1 + 1e-6, f"passive, largest singular value {sv:.6f}")

# The solvers that method="auto" takes for large models, against dense at the same frequencies
f2 = np.array([1, 6.5]) * GHz
S2 = Solver(mesh, sub).sweep(f2).renormalize(50)
for method in ("hmatrix", "pfft"):
    dev = float(np.max(np.abs(Solver(mesh, sub, method=method).sweep(f2).renormalize(50) - S2)))
    check(dev < 1e-4, f"{method} solver equals dense, max |dS| {dev:.1e}")

# Triangle meshes come from the mesher of mom25d, since the package triangle is not installed
tri = Solver(lay.mesh(max_cell=0.5 * mm, edge_cell=0.08 * mm, kind="tri"), sub)
dev = float(np.max(np.abs(tri.sweep(f2).renormalize(50) - S2)))
check(dev < 0.01, f"triangle mesh equals grid mesh, max |dS| {dev:.1e}")
page = Path(view3d.model_view(tri, str(WORK / "stub_3d.html")))
check(page.stat().st_size > 10000, f"3D view written, {page.stat().st_size} bytes")

res.write_touchstone(str(WORK / "stub.s2p"))
ntw = skrf.Network(str(WORK / "stub.s2p"))
dev = float(np.max(np.abs(ntw.s - S)))
check(np.allclose(ntw.f, freqs) and dev < 1e-6, f"Touchstone read by scikit-rf, max deviation {dev:.1e}")

run = subprocess.run([sys.executable, "-m", "mom25d.sparcheck", str(WORK / "stub.s2p"), "--out", str(WORK / "sparcheck")],
                     capture_output=True, text=True, encoding="utf-8")
print(run.stdout, run.stderr)
check(run.returncode == 0, f"sparcheck exit code {run.returncode}")
rep = json.loads((WORK / "sparcheck" / "stub_check.json").read_text(encoding="utf-8"))
errors = [t for lv, t in rep["verdict"] if lv == "error"]
check(not errors and rep["fit"] and rep["fit"]["converged"],
      f"sparcheck: no errors, vector fit with {rep['fit'] and rep['fit']['n_poles']} poles converged")

# A thin line over a meshed ground on conducting silicon, from upstream's test_skeleton.py
um = 1e-6
chip = Structure([Slab(100 * um, 11.9, sigma=2.0), Slab(2 * um, 4.1), Slab(8 * um, 4.1, 1e-3)], bottom="air")
chip.add_metal("ground", 101 * um, 1 * um, 3e7, ground=True)
chip.add_metal("signal", 107 * um, 1 * um, 3e7)
chip.add_polygon("ground", shapely.box(-20 * um, -30 * um, 170 * um, 30 * um))
chip.add_polygon("signal", shapely.box(0, -4 * um, 150 * um, 4 * um))
for name, x in (("P1", 0), ("P2", 150 * um)):
    chip.add_port(name, "signal", "ground", line=((x, -4 * um), (x, 4 * um)))
cmesh = chip.mesh(edge=0.8 * um, cell=8 * um)
cfreqs = [5 * GHz, 110 * GHz]
Sk, err = chip.solver(cmesh, tol=1e-3).solve(cfreqs)
dev = float(np.max(np.abs(Sk - chip.solve_dense(cmesh, cfreqs))))
check(dev < 5e-3 and err.max() < 1e-3, f"chip solver equals dense on a line over silicon, max |dS| {dev:.1e}")
sv = float(np.max(np.linalg.svd(Sk, compute_uv=False)))
recip = float(np.max(np.abs(Sk - Sk.transpose(0, 2, 1))))
check(sv < 1 + 1e-5 and recip < 1e-6, f"chip solver passive and reciprocal, largest singular value {sv:.6f}")

# A grounded coplanar line in an opening of the top plane, from upstream's test_metal_in_void.py, with the 2-D values given there
wl, gap, length = 0.5561 * mm, 0.2 * mm, 4 * mm
gcpw = Layout()
void = shapely.box(-length / 2 - gap, -wl / 2 - gap, length / 2 + gap, wl / 2 + gap)
gcpw.add_aperture("L1", void.difference(shapely.box(-length / 2, -wl / 2, length / 2, wl / 2)))
for y in (-0.878 * mm, 0.878 * mm):
    for x in range(-3, 4):
        gcpw.add_via(x * mm, y, drill=0.3 * mm, pad=0.5 * mm, top="L1", bottom="gnd")
for name, e in (("P1", -1), ("P2", 1)):
    gcpw.add_slot_port(name, (e * (length / 2 + gap + 0.05 * mm), 0), (e * (length / 2 - 0.05 * mm), 0), "L1", width=0.3 * mm, deembed=True)
gmesh = gcpw.mesh(max_cell=0.2 * mm, edge_cell=0.05 * mm, kind="tri")
lost = []
for sigma in (None, 5.8e7):
    stack = Stackup([Dielectric(0.254 * mm, 3.66), Dielectric(0.01 * mm, 1.0)], metals={}, top="air", planes={"L1": 1}, sigma=sigma)
    gres = Solver(gmesh, stack).sweep([3 * GHz])
    Sg = gres.renormalize(46.55)[0]
    lost.append(1 - float(np.sum(np.abs(Sg[:, 0]) ** 2)))
z0, eeff = float(np.real(gres.z0_line[0, 0])), float(np.real(gres.eeff[0, 0]))
check(abs(z0 / 46.55 - 1) < 0.03 and abs(eeff / 2.693 - 1) < 0.03,
      f"line between de-embedded slot ports: Z0 {z0:.2f} ohm, eps_eff {eeff:.3f}, 2-D 46.55 ohm, 2.693")
check(abs(Sg[0, 0]) < 0.02, f"line between de-embedded slot ports is matched, |S11| {abs(Sg[0, 0]):.4f}")
check(lost[0] < 5e-4 and 1e-3 < lost[1] < 6e-3, f"copper loss of the plane around the opening: {lost[1]:.1e} of the power, {lost[0]:.1e} without")
