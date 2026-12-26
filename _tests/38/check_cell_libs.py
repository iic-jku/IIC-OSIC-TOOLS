# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Run inside KLayout (klayout -zz -r) after sak-pdk-script.sh has set up the PDK.
# The IHP PDKs register their cell libraries as KLayout libraries through
# autorun macros in libs.tech/klayout/tech/pymacros (install_ez130.sh adds the
# one of EZ130). Checks that the LV and HV standard cells, the IO cells, the
# SRAM macros and EZ130 of the active PDK are registered and contain a known
# cell, that the SRAM library holds each macro as in its own GDS, and that the
# IO library has every cell of the IO LEF. Exits 1 on any failure.

import glob
import os
import re
import sys

import pya

# Library name -> a cell it must contain. CMOS5L's HV library and SRAM reuse
# the SG13G2 cells, so their cells keep the SG13G2 names.
EXPECTED = {
    "ihp-sg13g2": {
        "sg13g2_stdcell": "sg13g2_inv_1",
        "sg13g2_stdcell_hv": "sg13g2_hv_inv_1",
        "sg13g2_io": "sg13g2_IOPadIn",
        "sg13g2_sram": "RM_IHPSG13_1P_1024x16_c2_bm_bist",
        "ez130_8t": "INVX1",
    },
    "ihp-sg13cmos5l": {
        "sg13cmos5l_stdcell": "sg13cmos5l_inv_1",
        "sg13cmos5l_stdcell_hv": "sg13g2_hv_inv_1",
        "sg13cmos5l_io": "sg13cmos5l_IOPadIn",
        "sg13cmos5l_sram": "RM_IHPSG13_1P_1024x16_c2_bm_bist",
        "ez130_8t": "INVX1",
    },
}

pdk = os.environ.get("PDK", "")
if pdk not in EXPECTED:
    print(f"[ERROR] No expected libraries for PDK <{pdk}>.")
    sys.exit(1)

error = 0
for lib_name, cell_name in EXPECTED[pdk].items():
    lib = pya.Library.library_by_name(lib_name)
    if lib is None:
        print(f"[ERROR] {pdk}: library <{lib_name}> is not registered.")
        error = 1
        continue
    layout = lib.layout()
    if layout.cell(cell_name) is None:
        print(f"[ERROR] {pdk}: library <{lib_name}> has no cell <{cell_name}>.")
        error = 1
        continue
    print(f"[INFO] {pdk}: library <{lib_name}> registered with {layout.cells()} cells.")


def hierarchy_shapes(layout, cell):
    """Shapes of a cell and all cells below it, each cell counted once."""
    cells = [cell.cell_index()] + list(cell.called_cells())
    return sum(layout.cell(ci).shapes(li).size() for ci in cells for li in layout.layer_indexes())


# The SRAM macros come one GDS per macro and share subcells. The library must
# hold every macro as a top cell (no orphans), and each macro must have the
# shapes of its own file: AddToCell adds a shared cell's shapes again,
# OverwriteCell gives every macro the shared cells of the last file.
lib_ref = os.path.join(os.environ.get("PDK_ROOT", ""), pdk, "libs.ref")
sram_name = [n for n in EXPECTED[pdk] if n.endswith("_sram")][0]
sram = pya.Library.library_by_name(sram_name)
if sram is not None:
    files = sorted(glob.glob(os.path.join(lib_ref, sram_name, "gds", "*.gds")))
    stems = {os.path.splitext(os.path.basename(f))[0] for f in files}
    tops = {c.name for c in sram.layout().top_cells()}
    if not files or tops != stems:
        print(f"[ERROR] {pdk}: <{sram_name}> top cells differ from its GDS files: "
              f"missing {sorted(stems - tops)}, extra {sorted(tops - stems)[:5]}.")
        error = 1
    else:
        differ = []
        for path in files:
            alone = pya.Layout()
            alone.read(path)
            top = alone.top_cell()
            want = hierarchy_shapes(alone, top)
            got = hierarchy_shapes(sram.layout(), sram.layout().cell(top.name))
            if got != want:
                differ.append(f"{top.name} {got} against {want}")
        if differ:
            print(f"[ERROR] {pdk}: <{sram_name}> macros whose shapes differ from their GDS: "
                  f"{differ[:3]} ({len(differ)} of {len(files)}).")
            error = 1
        else:
            print(f"[INFO] {pdk}: <{sram_name}> holds all {len(files)} macros "
                  "as in their GDS files.")

# Every IO cell of the LEF must be placeable from the IO library.
io_name = [n for n in EXPECTED[pdk] if n.endswith("_io")][0]
io = pya.Library.library_by_name(io_name)
lef = os.path.join(lib_ref, io_name, "lef", io_name + ".lef")
if io is not None:
    if not os.path.isfile(lef):
        print(f"[ERROR] {pdk}: IO LEF <{lef}> not found.")
        error = 1
    else:
        with open(lef, encoding="utf-8") as f:
            macros = re.findall(r"^MACRO\s+(\S+)", f.read(), re.M)
        missing = [m for m in macros if io.layout().cell(m) is None]
        if not macros or missing:
            print(f"[ERROR] {pdk}: <{io_name}> lacks LEF macros {missing[:5]} "
                  f"(LEF has {len(macros)}).")
            error = 1
        else:
            print(f"[INFO] {pdk}: <{io_name}> has all {len(macros)} cells of its LEF.")

sys.exit(error)
