# Test 023: sak-lvs.sh smoke/regression test

`test_sak_lvs.sh` runs `sak-lvs.sh` through its full input matrix:

- Magic+Netgen (`-m`) and KLayout (`-k`) LVS on a known-good standard cell inverter in all supported PDKs (sky130A, gf180mcuD, ihp-sg13g2, ihp-sg13cmos5l)
- input variants: SPICE and CDL netlists, `.gds`/`.mag`/`.klay.gds` layouts, gzipped layouts, positional auto-derive (resolved against the current dir), multi-level `-w` work dirs, `-d` debug
- xschem schematic (`inv.sch`) in every PDK with `-b`: the schematic is netlisted once per engine and both engines run. With the NMOS width doubled in the schematic, each engine has to fail. In the IHP PDKs this is the path on which the symbols write the Monte Carlo switch `mm_ok=1` into the SPICE netlist, in sky130A the path with subcircuit calls and W and L in micrometers
- an NMOS with 4 fingers in gf180mcuD (`nf4.sch` with `nf=4`), whose layout holds four parallel devices. KLayout matches it only with the `combine` switch of the deck, which `sak-lvs.sh` sets. With the width doubled both engines have to fail
- a resistor string with a labelled tap in gf180mcuD (`rdiv`): `combine` also folds series resistors across a net that is no pin, so KLayout matches it only while the labelled tap stays a pin
- Verilog netlist with a hierarchical layout of two standard cells (ihp-sg13g2), and the same layout against netlists on transistor level
- `-H` on that layout, with a correct netlist and with drain and gate swapped, and that the extracted netlist keeps the inverter cell with `-H` and not without it. `-F` on a copy whose inverters take their pSD implant from the top cell: Magic extracts them wrong with `-H` and also in the flat mode, and right with `-F`. KLayout needs nothing
- `-J` on a copy with a second label `VSS2` on the VSS strap (fails without `-J`, passes with `-J VSS,VSS2` and with `-J A,B -J VSS,VSS2`, fails with `-J VSS2,VSS`), and `-W` on the chain inside a top cell without labels (fails without `-W`, passes with it, fails with two pad names swapped in the netlist). `-W` with `-J` on the wrapper whose chain carries a second label `A2` on its input (fails with `-W` alone, passes with `-W -J A,A2`). `-H` on that wrapper, which has no ports. Magic writes this wrapper as a subcircuit also without `ext2spice subcircuit top on`, so the case does not show why the setting is there: on the TinyWhisper delivery GDS Magic wrote the wrapper as bare statements and Netgen took it for the chip cell
- the blind spot of `-W`: with the label of pin `A` missing, the wrapper passes with `-W` and a warning, and the chain cell on its own fails
- the blind spot of `-H` on a wrapper: with `A` and `Y` swapped inside the chain cell of the netlist, the wrapper passes, because Netgen matches the pins of the chain cell by their connections, and the chain cell on its own fails
- the verdict of `-W` on a report that a stand-in for `klayout` replays in the gf180mcuD part: the whole report of the wrapper run passes, the same report cut off before or after the pair of the top cell, or without that pair, fails
- `-B` on that layout with a netlist that calls `sg13g2_inv_1` twice: with `-B sg13g2_inv_1` a wrong `W` inside the inverter passes and swapped pins of an instance fail, without `-B` the wrong `W` fails. The inverter is emptied in the layout netlist and in the copy of the netlist, the given netlist stays as it is, and `--json` reads the run as clean. A stub of the inverter (an empty subcircuit in the netlist only) fails without `-B` and passes with it, and `--json` gives the stub as findings with a note. A pin of the black box renamed in one netlist fails, an upper case `SG13G2_INV_1` matches `-B sg13g2_inv_1`, a `-B` cell in one netlist only gets a warning, and a `-B` cell of an included file, which `-B` does not edit, gets a warning and fails
- `-B` on a cell without a device (both IHP PDKs, `coil.gds`): a coil next to the inverter, one level down in a child cell, with a centre tap and twice in series passes. Swapped leads (also of the second coil, and of the tap), a missing coil, an open lead, a wire that touches the coil beside its pin shapes (on the winding, from a lead to the winding, along the first side to its corner and to the next side), a pin name that is twice in the coil, two coils that touch or overlap each other (also in an array and over two levels), another cell in its place, swapped pin labels in the coil cell and a device in the coil of the netlist only fail. The run warns that the inside of a black box is not checked. A coil inside of another black box (`-B coil_out,coil`, in both orders) next to one outside of it passes, and a strap that joins the leads on the pin shapes of the inner coil, swapped leads and a device in the inner coil of the netlist only fail. A coil with the pin names `1` and `2` passes and fails with swapped leads. From `.mag` files a coil two levels below the top cell passes and two touching ones fail. A coil that holds an array of cells, which Magic writes as an empty subcircuit, passes inside of a mirrored black box (also if `-B` does not list the coil) and as an array of two by two coils. A wire on the black box around it and a device in the netlist only fail. In the netlist of a black box that has no device in the layout, a call of the coil passes (with `m = 1`, `params:`, a continuation line, in an included file and by way of a subcircuit that is defined inside of the black box), also with a comment behind it whose last word is the name of another cell. A device fails, also one from an included file or a called subcircuit, or from the cell that the last word of such a comment names if it has as many pins as Netgen then reads nodes, and so do a missing include, a `.lib`, a call of an undefined subcircuit and of a black box that the layout does not have. A cell with a device whose name differs from a coil inside of a black box in upper and lower case only is no part of the black box. Two coil cells whose names differ in upper and lower case only fail, since Netgen takes them for one cell. A black box that only the netlist has causes no further Magic runs
- `-B` on cells whose devices Magic does not extract (sky130A, written by the test): a cell with the capacitor `cap_vpp`, which has the property `device primitive`, and a LEF view pass with their devices in the netlist, and swapped pins of each fail
- the copy of the netlist that `-B` and `-D` write keeps a relative `.include` working (written absolute) and an absolute one, and keeps a card whole whose continuation follows a comment line. A continuation after a blank line or an indented comment, and an indented `+`, which Netgen does not join, fail with and without `-D`
- `-D` on `sg13g2_antennanp` turned by 90 degrees, where Magic writes w and l of `dpantenna` the other way round than the library netlist: it fails without `-D`, passes with `-D dantenna,dpantenna`, fails with `-D dantenna` alone, and the cell as drawn passes with `-D` as well. The same with the diodes written as `D` cards, the form of a CDL netlist, and a model in neither netlist gets a warning
- `-N` with a setup file that deletes the `W` comparison of `sg13_lv_nmos`: an NMOS of twice the `W` fails without it and passes with it, and a file with a Tcl error fails the run, which `--json` gives as findings with a note
- a cell whose `device` property names a device type, which Magic extracts from that property and the flat mode keeps while it flattens every other cell: `cap_cmomf` of the ihp-sg13cmos5l generator in the top cell (`mom.mag`, also as read-only files) and two levels down (`momh.mag`), a `cap_cmomf` of twice the `w` in the netlist, which has to fail as a property error, the same layout with `-H`, and the capacitor cell as the top cell, which is flattened as before. A `cap_cmomi` placed as a KLayout PCell (`momkl.gds`) has no `device` property: Magic 8.3.720 extracts it through the procedure `SG13_dev::cap_cmomi_extract` of the PDK (IHP-GmbH/IHP-Open-PDK#1450), and the flat mode keeps it as well, with a netlist of twice the `w` as a property error. The gf180mcuD library cell `npn_05p00x05p00` (`npnt.mag`), whose property is `device primitive`, stays extracted from its layers as one four-pin device
- the guards of the new options: `-H` without Magic, `-J` without KLayout, with one net or with an empty name, an empty `-F`, a `-F` name with a blank or a backslash, a `-F` pattern that matches the top cell, `-F` with a `.mag` layout, `-B` without Magic, without `-H`, with an empty name, with a Verilog netlist, with a cell in neither netlist or repeated with one such cell, `-D` with a blank, `-N` with a missing file, a path with a brace (also one from the current directory) or given twice, and `-b` that drops Magic and ignores `-H`, or `-B`, `-D` and `-N`, with a warning
- engine selection: `-b` fallback behavior, last-flag-wins
- error classes: a netlist with one deliberate error must fail with exit 1 (see below)
- verdict: every result Netgen can write after `Final result:` is judged correctly, only `Circuits match uniquely.` without property errors is a pass. Netgen writes `Top level cell failed pin matching.` and `Subcell(s) failed matching.` only in its final result, never with `Circuits match uniquely.`
- guard checks: every invalid combination (wrong netlist format for an engine, `.mag` for KLayout, Verilog for KLayout, unknown file formats, missing files, missing `-s/-l/-c`, unset PDK variables, unsupported PDK, missing tools, GDS top cell name mismatch) must exit with its documented error code
- a run without a result (unreadable GDS, netlist without the top cell) must exit with 5
- long options: every one gives the same flags and values as its letter, also as `--name=value` and mixed with letters, and an unknown or abbreviated one, a missing value, one behind the cell name or an unknown `--engine` exits with 3. So does an unknown letter, a letter without its value or one behind the cell name, and the message (and the `--json` error object) names it. `--engine`, which has no letter of its own, selects the same engine as the engine letters

Set `SAK_LVS=<path>` to test a not-yet-installed version of the script.

Apart from the known issue below, every check is about the behaviour of `sak-lvs.sh` and does not depend on an open issue of a PDK or tool.

The test reports only its verdict on the console; the per-case `[PASS]`/`[FAIL]` results and the full command output go into the log. Set `SAK_TEST_VERBOSE=1` to get every case on the console while debugging a regression.

## Error classes

The erroneous netlists are written at runtime from the correct one (function `mutate`), so each case differs from the passing case in exactly one thing. A mutation that does not change the netlist counts as a failed case.

| kind | change | Netgen result |
|---|---|---|
| `w`, `l`, `m` | NMOS width doubled, length doubled, multiplier 2 | `Circuits match uniquely.` with `Property errors were found.` |
| `model` | NMOS of another model | `Netlists do not match.` or `Top level cell failed pin matching.` |
| `swap` | drain and gate of the NMOS swapped | `Top level cell failed pin matching.` |
| `short` | gate of the NMOS tied to its source | `Top level cell failed pin matching.` |
| `del` | PMOS removed | `Netlists do not match.` |
| `port` | a port renamed, the layout keeps the old label | `Top level cell failed pin matching.` |

For `w`, `l` and `m` the test also checks that the Netgen report shows a topology match with property errors. These are the cases a script passes if it only looks for `Circuits match uniquely`.

Magic+Netgen runs all kinds in all PDKs. A KLayout run takes 4 to 11 s (Magic+Netgen: less than 1 s), so KLayout runs all kinds in ihp-sg13g2, `w` and `port` in ihp-sg13cmos5l, and `w` in gf180mcuD and sky130A. Their KLayout decks do not compare port names (in gf180mcuD `sak-lvs.sh` runs the deck with `check_ports=false`, because the deck names the substrate `SUB` and a bulk pin such as `VPW` of an untapped standard cell can never match).

The verdict cases use a stand-in for `netgen` that writes a given report, because results like `Circuits match uniquely with port errors.` or property errors in a subcell only cannot be provoked with an inverter. Magic runs for real in these cases.

## Test data

The data files are derived from the standard cell libraries of the installed
PDKs (`libs.ref/<stdcell-lib>/{gds,cdl,spice}`):

- `<cell>.gds`: the inverter cell extracted from the library GDS with KLayout
- `sg13g2_antennanp.gds`, `sg13g2_antennanp.spice` (ihp-sg13g2): the antenna diode cell, extracted and cut out the same way
- `<cell>.cdl` / `<cell>.spice`: the inverter subcircuit cut out of the library netlists
- `<cell>_broken.*` (ihp-sg13g2): first device card with two terminals swapped, guaranteed LVS mismatch
- `<cell>_xschem.cdl` (sky130A): the inverter written by hand in the form xschem uses for the `sky130_fd_pr` symbols (`XM0 Y A VGND VNB sky130_fd_pr__nfet_01v8 L=0.15 W=0.65 nf=1 m=1`). The library CDL `<cell>.cdl` of sky130A is the known issue below
- `<cell>_wrongtop.gds` (ihp-sg13g2): top cell renamed so it does not match the file name, triggers the top cell guard
- `<cell>.mag` (ihp-sg13g2): magic-native view written by magic from the GDS
- `<cell>.klay.gds` (ihp-sg13g2): the inverter saved by KLayout with library context (the `.klay.klib` file is KLayout's library reference belonging to it). The file carries an extra `$$$CONTEXT_INFO$$$` top cell that the GDS top cell guard must tolerate. Magic logs a harmless unknown-layer complaint for the context cell and reads on.
- `dummy.v` (ihp-sg13g2): only used to exercise the KLayout-vs-Verilog guard
- `inv.sch` (every PDK): the inverter drawn with the device symbols of the PDK, with the device sizes of the standard cell. Written by hand in the xschem file format
- `inv.gds` (every PDK): `<cell>.gds` with the top cell renamed to `inv`. A schematic named like a standard cell would get the standard cell library appended to its netlist
- `invchain.gds` (ihp-sg13g2): two `sg13g2_inv_1` instances in series, connected with a Metal1 strap, with the pins labelled in the top cell
- `invchain.v`, `invchain.spice`, `invchain.cdl` (ihp-sg13g2): the netlists for `invchain.gds`, on standard cell level (Verilog) and on transistor level
- `invchain_psd.gds`, `invchain_joined.gds`, `invchain_wrap.gds`, `invchain_wrap_nolabel.gds`, `invchain_wrap_joined.gds` (ihp-sg13g2): `invchain` with the pSD implant of the inverters in the top cell, with a second label `VSS2` on the VSS strap, one level down in a top cell without labels, the same with the label of pin `A` missing, and the same with a second label `A2` on pin `A`. Their netlists are written at runtime from `invchain.spice` and `invchain.cdl`
- `coil.gds` (ihp-sg13g2, ihp-sg13cmos5l): the inverter next to a one-turn coil on TopMetal1, one top cell per case, written by `make_layouts.py`. Their netlists are written at runtime
- `antennanp_r90.gds` (ihp-sg13g2): `sg13g2_antennanp` turned by 90 degrees and flattened. Its netlist is written at runtime from `sg13g2_antennanp.spice`
- `rdiv.gds` (gf180mcuD): two `rm1` metal resistors of 1 x 0.23 um in series on one Metal1 strip, with the labels `R0`, `MID` and `R1`, written by `make_layouts.py`, and its netlist `rdiv.cdl`
- `nf4.gds`, `nf4.sch` (gf180mcuD): an `nfet_03v3` with 4 fingers (`W=1.68u`, `L=0.70u`), drawn with the `nfet` PCell of the `gf180mcu` KLayout library, its sources, drains and gates strapped in Metal1 and Metal2 and its bulk tie strapped to the source. The layout is the cell `gf180_nfet_03v3_nf4` of [open-pdks-regression-tests](https://github.com/iic-jku/open-pdks-regression-tests) with the top cell renamed to `nf4`
- `mom.mag`, `momh.mag` with `mommid.mag`, `momwire.mag` and `cap_cmomf_UHRM2R.mag` (ihp-sg13cmos5l), `npnt.mag` (gf180mcuD): written by `make_mag_layouts.tcl`, which its header explains, with the netlists `mom.spice`, `momh.spice` and `npnt.spice` written by hand. The script also writes `invmom.mag` and `sg13cmos5l_inv_1.mag`, which only test 025 uses
- `momkl.gds` (ihp-sg13cmos5l): a `cap_cmomi` PCell of the KLayout library `SG13_dev` (5 x 5 um, Metal1 to Metal4, feed double) with its pins strapped to the top cell pins `PLUS` and `MINUS`, written by `make_klayout_pcells.py`, with the netlist `momkl.spice` written by hand. The GDS keeps the PCell context, from which Magic imports the cell

`make_layouts.py` writes `inv.gds`, `coil.gds` and the `invchain*.gds` files from the `<cell>.gds` files, and `rdiv.gds` from scratch: `python3 make_layouts.py . <output dir>`.
`make_klayout_pcells.py` writes `momkl.gds` in the PDK ihp-sg13cmos5l: `klayout -zz -rd out=<output dir> -r make_klayout_pcells.py`.

## Known issues

- sky130A KLayout LVS is reported as `[KNOWN]` instead of failing: the `sky130.lvs` deck reads all schematic device classes upper-case while the layout device classes are lower-case, so the compare never matches (verified with a hand-checked identical netlist). To be fixed upstream in the PDK. See issue: https://github.com/fossi-foundation/open-pdks/issues/531
