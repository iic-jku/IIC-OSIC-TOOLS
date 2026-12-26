# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# A real nwell.6 violation (dnwell encloses the nwell hole by 0.5 um), once in a plain cell and once in a
# cell named like the IO cell that sky130A_mr.drc leaves out of nwell.6. Usage: python3 nwell6_control.py <out.gds>
import sys

import klayout.db as db

ly = db.Layout()
ly.dbu = 0.001
top = ly.create_cell("TOP")
dnwell, nwell = ly.layer(64, 18), ly.layer(64, 20)
for name, x in (("probe_ring", 0), ("sky130_fd_io__gpiov2_amux", 100000)):
    cell = ly.create_cell(name)
    cell.shapes(dnwell).insert(db.DBox(0, 0, 20, 20))
    cell.shapes(nwell).insert(db.Region(db.DBox(-1, -1, 21, 21).to_itype(ly.dbu)) - db.Region(db.DBox(0.5, 0.5, 19.5, 19.5).to_itype(ly.dbu)))
    top.insert(db.CellInstArray(cell.cell_index(), db.Trans(x, 0)))
ly.write(sys.argv[1])
