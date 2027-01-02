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
#   ihp-sg13{g2,cmos5l}/coil.gds   the inverter next to a coil, a cell without a device, one top cell per case (for -B)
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
# coil: an inverter and a one-turn coil on TopMetal1, whose leads the top cell wires to its pins P and N. One top cell per case:
#   coil_ok, coil_swap (coil mirrored, so that its leads are swapped), coil_none (no coil), coil_open (the wire of N ends before the lead),
#   coil_touch (a wire touches the winding), coil_child (the coil one level down, in coil_sub), coil_wrong (the cell coil_lab, which is the coil
#   with its pin labels swapped), coil_tapped (the cell coil_tap with a third lead, wired to the pin T), coil_two (two coils in series), coil_two_swap
#   (the second one with swapped leads), coil_strap (a wire from P to the far side of the winding), coil_twice (the same, where that place has a second pin
#   LA, in the cell coil_la2). The cell coil_u is a plain U, which Magic holds as three rectangles: coil_u_ok, coil_u_corner (a wire from P around the
#   outside to the far corner of the first side) and coil_u_far (the same wire longer, onto the second side).
#   Two coils coil_u above each other, the pins of the upper one wired to Q and R: coil_pair_apart (with a space between them), coil_pair_edge (they touch),
#   coil_pair_over (a pin of the upper one on the winding of the lower one), coil_pair_deep (the metal behind this pin too), coil_pair_array (as
#   coil_pair_over, as an array) and coil_pair_levels (as coil_pair_over, the upper one two levels down, in coil_up2 and coil_up1)
#   coil_nest (the coil inside of coil_out, which has pins of its own, and a second coil beside it, wired to Q and R), coil_nest_short (a strap joins
#   both leads on the pin shapes of the coil in coil_out), coil_num (the cell coil_12, a coil with the pins 1 and 2) and coil_upper (a second coil beside
#   the first one, the cell COIL with its pin labels swapped)
#   coil_wrap (the cell coil_via, a coil that holds an array, inside of coil_in, which has pins of its own and is mirrored, and a coil beside it, wired to Q
#   and R), coil_wrap_touch (a strip touches a wire of coil_in beside its pin) and coil_array (two by two coils coil_via inside of coil_field)
TM1, TM1PIN, TM1TXT = (126, 0), (126, 2), (126, 25)
LW = 4000                                                                           # width of wires and leads
LX = 10000                                                                          # the leads are at x = -LX and LX


def coil_cases(pdk):
    ly = kdb.Layout(); ly.read(os.path.join(src, pdk, cells[pdk] + '.gds'))
    inv = ly.top_cell()
    tm1, pin, txt = (ly.layer(*i) for i in (TM1, TM1PIN, TM1TXT))

    def strip(cell, x1, y1, x2, y2):
        cell.shapes(tm1).insert(kdb.Box(x1, y1, x2, y2))

    def label(cell, name, x, y):
        cell.shapes(pin).insert(kdb.Box(x - LW // 2, y, x + LW // 2, y + 1000))
        cell.shapes(txt).insert(kdb.Text(name, kdb.Trans(x, y + 500)))

    def coil(name, left, right, tap=None, turn=((-LX, 20000), (-40000, 20000), (-40000, 90000), (40000, 90000), (40000, 20000), (LX, 20000))):
        cell = ly.create_cell(name)
        for points in ([(-LX, 0), *turn, (LX, 0)],
                       [(0, 90000), (0, 0)] if tap else None):
            if points:
                cell.shapes(tm1).insert(kdb.Path([kdb.Point(*p) for p in points], LW).polygon())
        for pin_name, x in ((left, -LX), (right, LX), (tap, 0)):
            if pin_name:
                label(cell, pin_name, x, 0)
        return cell

    plain, lab, tapped = coil('coil', 'LA', 'LB'), coil('coil_lab', 'LB', 'LA'), coil('coil_tap', 'LA', 'LB', 'LC')
    plain_u, twice = coil('coil_u', 'LA', 'LB', turn=((-LX, 90000), (LX, 90000))), coil('coil_la2', 'LA', 'LB')
    label(twice, 'LA', -40000, 50000)
    sub = ly.create_cell('coil_sub')
    sub.insert(kdb.CellInstArray(plain.cell_index(), kdb.Trans()))
    outer, numbers, upper_case = ly.create_cell('coil_out'), coil('coil_12', '1', '2'), coil('COIL', 'LB', 'LA')
    outer.insert(kdb.CellInstArray(plain.cell_index(), kdb.Trans()))
    for pin_name, x in (('OA', -LX), ('OB', LX)):
        strip(outer, x - LW // 2, -10000, x + LW // 2, 500); label(outer, pin_name, x, -10000)
    dot, via, wrap, field = ly.create_cell('coil_dot'), coil('coil_via', 'LA', 'LB'), ly.create_cell('coil_in'), ly.create_cell('coil_field')
    strip(dot, 0, 0, 1000, 1000)
    via.insert(kdb.CellInstArray(dot.cell_index(), kdb.Trans(-LX, 5000), kdb.Vector(2 * LX, 0), kdb.Vector(0, 2000), 1, 2))
    wrap.insert(kdb.CellInstArray(via.cell_index(), kdb.Trans()))
    field.insert(kdb.CellInstArray(via.cell_index(), kdb.Trans(), kdb.Vector(120000, 0), kdb.Vector(0, 130000), 2, 2))
    for cell, names in ((wrap, 'AB'), (field, 'CD')):
        for pin_name, x in zip(names, (-LX, LX)):
            strip(cell, x - LW // 2, -10000, x + LW // 2, 500); label(cell, pin_name, x, -10000)

    def case(name, cell, trans=kdb.Trans(), end=500, start=500):
        top = ly.create_cell(name)
        top.insert(kdb.CellInstArray(inv.cell_index(), kdb.Trans(0, -60000)))
        for layer in ((8, 2), (8, 25)):                                             # the pins of the inverter, in the top cell
            top.shapes(ly.layer(*layer)).insert(inv.shapes(ly.layer(*layer)), kdb.Trans(0, -60000))
        if cell:
            top.insert(kdb.CellInstArray(cell.cell_index(), trans))
        strip(top, -LX - LW // 2, -20000, -LX + LW // 2, start); label(top, 'P', -LX, -20000)
        strip(top, LX - LW // 2, -20000, LX + LW // 2, end)
        return top

    mirror = kdb.Trans(kdb.Trans.M90, 0, 0)
    for name, cell, trans, end in (('coil_ok', plain, kdb.Trans(), 500), ('coil_swap', plain, mirror, 500), ('coil_none', None, None, 500),
                                   ('coil_open', plain, kdb.Trans(), -5000), ('coil_touch', plain, kdb.Trans(), 500),
                                   ('coil_child', sub, kdb.Trans(), 500), ('coil_wrong', lab, kdb.Trans(), 500), ('coil_tapped', tapped, kdb.Trans(), 500),
                                   ('coil_strap', plain, kdb.Trans(), 500), ('coil_twice', twice, kdb.Trans(), 500), ('coil_u_ok', plain_u, kdb.Trans(), 500),
                                   ('coil_u_corner', plain_u, kdb.Trans(), 500), ('coil_u_far', plain_u, kdb.Trans(), 500)):
        top = case(name, cell, trans, end)
        label(top, 'N', LX, -20000)
        if name == 'coil_touch':
            strip(top, 35000, 50000, 60000, 54000)
        if name in ('coil_strap', 'coil_twice'):
            strip(top, -42000, -12000, -LX, -8000); strip(top, -42000, -12000, -38000, 51000)
        if name in ('coil_u_corner', 'coil_u_far'):
            strip(top, -40000, -12000, -LX, -8000); strip(top, -40000, -12000, -36000, 92000); strip(top, -40000, 88000, 0 if name == 'coil_u_far' else -9000, 92000)
        if name == 'coil_tapped':
            strip(top, -LW // 2, -20000, LW // 2, 500); label(top, 'T', 0, -20000)
    # the second coil is turned upside down, P wires LA to LA and N is the other lead of the second coil
    for name, trans in (('coil_two', kdb.Trans(kdb.Trans.M0, 0, -200000)), ('coil_two_swap', kdb.Trans(kdb.Trans.R180, 0, -200000))):
        top = case(name, plain)
        top.insert(kdb.CellInstArray(plain.cell_index(), trans))
        strip(top, -LX - LW // 2, -200500, -LX + LW // 2, -19000)
        strip(top, LX - LW // 2, -200500, LX + LW // 2, -180000); label(top, 'M', LX, -181000); label(top, 'N', LX, -20000)
    up1, up2 = ly.create_cell('coil_up1'), ly.create_cell('coil_up2')
    up1.insert(kdb.CellInstArray(plain_u.cell_index(), kdb.Trans(kdb.Trans.R90, 0, 0)))
    up2.insert(kdb.CellInstArray(up1.cell_index(), kdb.Trans(kdb.Trans.R270, 5000, 0)))
    for name, x, y, upper in (('apart', 20000, 96000, plain_u), ('edge', 20000, 92000, plain_u), ('over', 20000, 91500, plain_u), ('deep', 20000, 90000, plain_u),
                              ('array', 0, 91500, None), ('levels', 15000, 91500, up2)):
        top = case(f'coil_pair_{name}', plain_u if upper else None); label(top, 'N', LX, -20000)
        if upper:
            top.insert(kdb.CellInstArray(upper.cell_index(), kdb.Trans(x, y)))
        else:
            top.insert(kdb.CellInstArray(plain_u.cell_index(), kdb.Trans(), kdb.Vector(100000, 0), kdb.Vector(0, y), 1, 2))
        x += 5000 if upper == up2 else 0
        # the wires of the upper coil end on its pins and keep off the lower coil
        for pin_name, x1, x2, xp in (('Q', x - LX - 14000, x - LX, x - LX - 12000), ('R', x + LX, x + LX + 14000, x + LX + 12000)):
            strip(top, x1, y + 650, x2, y + 950)
            top.shapes(pin).insert(kdb.Box(xp - 1000, y + 650, xp + 1000, y + 950)); top.shapes(txt).insert(kdb.Text(pin_name, kdb.Trans(xp, y + 800)))
    for name, cell, second, y in (('coil_nest', outer, plain, -9500), ('coil_nest_short', outer, plain, -9500), ('coil_upper', plain, upper_case, 500),
                                  ('coil_num', numbers, None, 500), ('coil_wrap', wrap, plain, -9500), ('coil_wrap_touch', wrap, plain, -9500),
                                  ('coil_array', field, None, -9500)):
        top = case(name, cell, mirror if cell == wrap else kdb.Trans(), y, y); label(top, 'N', LX, -20000)
        if second:
            top.insert(kdb.CellInstArray(second.cell_index(), kdb.Trans(120000, 0)))
            for pin_name, x in (('Q', 120000 - LX), ('R', 120000 + LX)):
                strip(top, x - LW // 2, -20000, x + LW // 2, 500); label(top, pin_name, x, -20000)
        if name == 'coil_nest_short':
            strip(top, -LX, 600, LX, 900)
        if name == 'coil_wrap_touch':
            strip(top, -30000, -5000, -LX, -4700)
    ly.write(os.path.join(out, pdk, 'coil.gds'))


for pdk in ('ihp-sg13g2', 'ihp-sg13cmos5l'):
    coil_cases(pdk)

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
