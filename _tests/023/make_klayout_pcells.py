# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Builds the layout of tests 023 and 025 with a KLayout PCell:
#   ihp-sg13cmos5l/momkl.gds  cap_cmomi of the SG13_dev library (5 x 5 um, Metal1 to Metal4, feed double), each pin
#                             strapped 1 um out of the cell to a pin PLUS or MINUS of the top cell momkl
# The GDS keeps the PCell context, from which Magic 8.3.720 calls SG13_dev::cap_cmomi_import and _extract.
# Run in the PDK ihp-sg13cmos5l (sak-pdk-script.sh ihp-sg13cmos5l), from any directory:
#   klayout -zz -rd out=<output dir> -r make_klayout_pcells.py
import os
import pya

out = globals().get("out", ".")
os.makedirs(os.path.join(out, "ihp-sg13cmos5l"), exist_ok=True)

ly = pya.Layout()
ly.technology_name = "sg13cmos5l"
top = ly.create_cell("momkl")
cap = ly.create_cell("cap_cmomi", "SG13_dev", {"w": 5e-6, "l": 5e-6, "mmin": 1, "mmax": 4, "feed": "double"})
assert cap is not None, "PCell cap_cmomi not found in SG13_dev"
top.insert(pya.CellInstArray(cap.cell_index(), pya.Trans()))
ly.update()
bb = cap.bbox()
m4, m4pin, m4txt = ly.layer(50, 0), ly.layer(50, 2), ly.layer(50, 25)
pins = [(s.box, s.property("PIN_INFO__PIN_NAME")) for s in cap.shapes(m4pin).each()]
pins.sort(key=lambda p: p[0].center().x)
assert [n for _, n in pins] == ["PLUS", "MINUS"], pins
ext, hw = int(1.0 / ly.dbu), 100  # a 1 um long strap 0.21 um wide, a pin of 0.2 x 0.2 um at its end
for box, name in pins:
    c = box.center()
    x = bb.left - ext if name == "PLUS" else bb.right + ext
    top.shapes(m4).insert(pya.Box(min(x, c.x), c.y - 105, max(x, c.x), c.y + 105))
    x += hw // 2 if name == "PLUS" else -hw // 2
    pin = pya.Box(x - hw // 2, c.y - hw // 2, x + hw // 2, c.y + hw // 2)
    top.shapes(m4pin).insert(pin)
    top.shapes(m4txt).insert(pya.Text(name, pya.Trans(pin.center() - pya.Point())))
ly.write(os.path.join(out, "ihp-sg13cmos5l", "momkl.gds"))
