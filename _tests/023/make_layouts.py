# Builds the layouts of test 023 that are not a plain copy of a standard cell:
#   <pdk>/inv.gds                  the inverter standard cell with the top cell renamed to "inv" (for inv.sch)
#   ihp-sg13g2/invchain.gds        two sg13g2_inv_1 instances in series, hierarchical (for invchain.v)
#   ihp-sg13g2/invchain_psd.gds    invchain with the pSD implant of the inverters drawn in the top cell (for -F)
#   ihp-sg13g2/invchain_joined.gds invchain with a second label VSS2 on the VSS strap (for -J)
#   ihp-sg13g2/invchain_wrap.gds   invchain inside a top cell without labels (for -W)
#   ihp-sg13g2/invchain_wrap_nolabel.gds the same with the label of pin A missing (the blind spot of -W)
#   ihp-sg13g2/invchain_wrap_joined.gds  the same with a second label A2 on pin A (for -W with -J)
#   ihp-sg13g2/antennanp_r90.gds   the antenna diode cell turned by 90 degrees and flattened (for -D)
#   sky130A/invpair.gds            two separate inverters with a second label on every signal net (for -k)
#   gf180mcuD/rdiv.gds             two rm1 metal resistors in series with a labelled tap MID (for rdiv.cdl)
# usage: python3 make_layouts.py <dir with the test 023 data> <output dir>
import sys, os
import klayout.db as kdb
src, out = sys.argv[1], sys.argv[2]
cells = {'ihp-sg13g2': 'sg13g2_inv_1', 'ihp-sg13cmos5l': 'sg13cmos5l_inv_1',
         'gf180mcuD': 'gf180mcu_fd_sc_mcu7t5v0__inv_1', 'sky130A': 'sky130_fd_sc_hd__inv_1'}
for pdk, cell in cells.items():
    ly = kdb.Layout(); ly.read(os.path.join(src, pdk, cell + '.gds'))
    assert ly.top_cell().name == cell
    ly.top_cell().name = 'inv'
    os.makedirs(os.path.join(out, pdk), exist_ok=True)
    ly.write(os.path.join(out, pdk, 'inv.gds'))

# invchain: instance 0 at x=0, instance 1 one cell width to the right. Y of instance 0 and A of instance 1 are
# connected by a Metal1 strap between the two pin shapes. The top cell repeats the pin shapes it labels.
W = 1440


def invchain(ly, inv, name):
    top = ly.create_cell(name)
    top.insert(kdb.CellInstArray(inv.cell_index(), kdb.Trans(0, 0)))
    top.insert(kdb.CellInstArray(inv.cell_index(), kdb.Trans(W, 0)))
    m1, m1pin, m1txt = ly.layer(8, 0), ly.layer(8, 2), ly.layer(8, 25)
    top.shapes(m1).insert(kdb.Box(1085, 1520, W + 310, 1850))                       # Y(0) to A(1)
    pins = {'A': kdb.Box(310, 1520, 625, 1850), 'Y': kdb.Box(W + 855, 610, W + 1085, 3175),
            'VDD': kdb.Box(0, 3560, 2 * W, 4000), 'VSS': kdb.Box(0, -220, 2 * W, 220)}
    for pin, box in pins.items():
        top.shapes(m1).insert(box); top.shapes(m1pin).insert(box)
        top.shapes(m1txt).insert(kdb.Text(pin, kdb.Trans(box.center().x, box.center().y)))
    return top


def read_inv():
    ly = kdb.Layout(); ly.read(os.path.join(src, 'ihp-sg13g2', 'sg13g2_inv_1.gds'))
    return ly, ly.top_cell()


ly, inv = read_inv()
invchain(ly, inv, 'invchain')
ly.write(os.path.join(out, 'ihp-sg13g2', 'invchain.gds'))

# invchain_psd: the pSD implant of the inverters moves into the top cell, as in IO cells that take an implant from a
# neighbour. Magic extracts the inverter cell on its own without it, KLayout and a flat read see it.
ly, inv = read_inv()
inv.name = 'inv_psd'
psd = ly.layer(14, 0)
implant = kdb.Region(inv.shapes(psd))
assert not implant.is_empty()
inv.shapes(psd).clear()
top = invchain(ly, inv, 'invchain_psd')
for x in (0, W):
    top.shapes(psd).insert(implant.moved(x, 0))
ly.write(os.path.join(out, 'ihp-sg13g2', 'invchain_psd.gds'))

# invchain_joined: a second label on the VSS strap, as on a chip whose core and IO grounds the substrate joins
ly, inv = read_inv()
top = invchain(ly, inv, 'invchain_joined')
top.shapes(ly.layer(8, 25)).insert(kdb.Text('VSS2', kdb.Trans(W + W // 2, 0)))
ly.write(os.path.join(out, 'ihp-sg13g2', 'invchain_joined.gds'))

# invchain_wrap: invchain one level down in a top cell without labels, as a chip in its fill wrapper
ly, inv = read_inv()
chain = invchain(ly, inv, 'invchain')
wrap = ly.create_cell('invchain_wrap')
wrap.insert(kdb.CellInstArray(chain.cell_index(), kdb.Trans(0, 0)))
ly.write(os.path.join(out, 'ihp-sg13g2', 'invchain_wrap.gds'))

# invchain_wrap_nolabel: the same with the label of pin A missing in the chain cell invchain_nolabel
ly, inv = read_inv()
chain = invchain(ly, inv, 'invchain_nolabel')
texts = chain.shapes(ly.layer(8, 25))
label = [s for s in texts.each() if s.is_text() and s.text.string == 'A']
assert len(label) == 1
texts.erase(label[0])
wrap = ly.create_cell('invchain_wrap_nolabel')
wrap.insert(kdb.CellInstArray(chain.cell_index(), kdb.Trans(0, 0)))
ly.write(os.path.join(out, 'ihp-sg13g2', 'invchain_wrap_nolabel.gds'))

# invchain_wrap_joined: the wrapper around a chain cell invchain_ja with a second label A2 on its input, so that a named net carries two labels
ly, inv = read_inv()
chain = invchain(ly, inv, 'invchain_ja')
chain.shapes(ly.layer(8, 25)).insert(kdb.Text('A2', kdb.Trans(350, 1560)))
wrap = ly.create_cell('invchain_wrap_joined')
wrap.insert(kdb.CellInstArray(chain.cell_index(), kdb.Trans(0, 0)))
ly.write(os.path.join(out, 'ihp-sg13g2', 'invchain_wrap_joined.gds'))

# antennanp_r90: sg13g2_antennanp turned by 90 degrees and flattened. Magic writes w and l of a diode in the order of its
# orientation, so it writes them for dpantenna the other way round than the library netlist does.
ly = kdb.Layout(); ly.read(os.path.join(src, 'ihp-sg13g2', 'sg13g2_antennanp.gds'))
cell = ly.top_cell()
assert cell.name == 'sg13g2_antennanp'
top = ly.create_cell('antennanp_r90')
top.insert(kdb.CellInstArray(cell.cell_index(), kdb.Trans(kdb.Trans.R90, 0, 0)))
top.flatten(True)
ly.write(os.path.join(out, 'ihp-sg13g2', 'antennanp_r90.gds'))

# invpair: two sky130_fd_sc_hd__inv_1 side by side, not connected to each other. KLayout can pair the nets of such a symmetric
# circuit in either way, and follows the labels only on nets with one label. With these names it pairs them crosswise.
ly = kdb.Layout(); ly.read(os.path.join(src, 'sky130A', 'sky130_fd_sc_hd__inv_1.gds'))
inv = ly.top_cell()
top = ly.create_cell('invpair')
for number, side in ((1, 'P'), (2, 'N')):
    place = kdb.Trans((number - 1) * 1380, 0)
    top.insert(kdb.CellInstArray(inv.cell_index(), place))
    for layer in ly.layer_indexes():
        for shape in inv.shapes(layer).each(kdb.Shapes.STexts):
            signal = shape.text_string in ('A', 'Y')
            for name in (f'{shape.text_string}{number}', f'PAD_{shape.text_string}{side}') if signal else (shape.text_string,):
                top.shapes(layer).insert(kdb.Text(name, place * shape.text_trans))
ly.write(os.path.join(out, 'sky130A', 'invpair.gds'))

# rdiv: two 1 x 0.23 um rm1 resistors (Metal1 under Metal1_Res 110/11 and RES_MK 110/5) on one Metal1 strip, the ends and
# the tap between them labelled. KLayout's combine folds series resistors unless the tap is a pin.
ly = kdb.Layout(); ly.dbu = 0.001
top = ly.create_cell('rdiv')
m1, m1res, resmk, m1txt = ly.layer(34, 0), ly.layer(110, 11), ly.layer(110, 5), ly.layer(34, 10)
top.shapes(m1).insert(kdb.Box(-280, 0, 2560, 230))
for x in (0, 1280):
    top.shapes(m1res).insert(kdb.Box(x, 0, x + 1000, 230)); top.shapes(resmk).insert(kdb.Box(x, 0, x + 1000, 230))
for name, x in (('R0', -140), ('MID', 1140), ('R1', 2420)):
    top.shapes(m1txt).insert(kdb.Text(name, kdb.Trans(x, 115)))
ly.write(os.path.join(out, 'gf180mcuD', 'rdiv.gds'))
