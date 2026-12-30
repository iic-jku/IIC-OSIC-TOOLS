# nangate45 (FreePDK45 with the Nangate Open Cell Library), digital-only

This directory holds the predictive 45 nm process FreePDK45 with the Nangate Open Cell Library (release PDKv1.3 v2010.12, Apache-2.0) as installed by IIC-OSIC-TOOLS. No foundry makes this process. Use it for teaching, benchmarks and flow development, not for a tapeout. The sources and pinned revisions are listed in `SOURCES`.

## What is included

- Standard cells `NangateOpenCellLibrary`, 135 cells with 1.4 um rows and a 0.19 um site: CDL, LEF, GDS, Verilog and NLDM Liberty (`.lib.gz`) in the three corners `typical` (1.1 V, 25 C), `slow` (0.95 V, 125 C) and `fast` (1.25 V, 0 C), all with timing and power.
- Tech LEF with ten metal layers (`libs.tech/techlef`) and the OpenRCX rules of OpenROAD-flow-scripts for typical wires (`libs.tech/openrcx/nangate45_typ.rules`).
- KLayout technology `nangate45` (`libs.tech/klayout/tech`), DRC (`libs.tech/klayout/drc/nangate45.drc`) and digital LVS (`libs.tech/klayout/lvs/nangate45.lvs`). Both decks were written for this image.
- LibreLane configuration (`libs.tech/librelane`), written for this image.
- OpenROAD-flow-scripts platform (`libs.tech/orfs/nangate45`), with the LEF and Liberty views of the `fakeram45` memories.

## What was changed

The install script starts from the `nangate45` platform of OpenROAD-flow-scripts and makes these changes, which the changed text files name in their first line:

- **Contacts in the GDS.** Seven contacts in five cells (`CLKGATETST_X8`, `CLKGATE_X1`, `CLKGATE_X2`, `SDFFRS_X1`, `SDFFRS_X2`) did not have the 5 nm enclosure of the rules `CONTACT.4` and `CONTACT.5`. They get it by 5 nm more poly or active, or by a contact that moves by 5 nm. The metal1 of an output pin and of a supply pin grows by 5 nm, in the LEF too. No gate changes.
- **`FILLCELL_X2`.** Its layout was the one of `FILLCELL_X1` and filled only half of its width in the LEF. The layout, the rail pins in the LEF and the area in the Liberty files now have the full width of 0.38 um.
- **Antenna rules in the LEF.** The source has none. The tech LEF gets the ratio 300 of the DRC deck on each metal layer, the cell LEF gets the gate and diffusion areas, measured in the layouts. The routers then repair antennas with `ANTENNA_X1`.
- **Verilog models.** They come from the release of the library, <https://foss-eda-tools.googlesource.com/third_party/freepdk45>. Define `USE_POWER_PINS` for the power pins (the last two ports), `FUNCTIONAL` to leave out the paths and timing checks. Without SDF every path has a delay of 0.1 ns. The flip-flops of the release drive their own inputs `RN`, `SN` and `SE`, which gives `X` in `iverilog`. These 36 lines are removed.
- **Licence note.** The library was relicensed under Apache-2.0 in 2021, but the Verilog, Liberty, CDL and tech LEF files still have their former header, which speaks of a License Agreement. Each of them now starts with the Apache-2.0 notice and the source of the release. The old header stays below it, as Apache-2.0 requires to keep the notices of copyright and trademarks.
- **Corners.** The `slow` and `fast` Liberty files come from the same release. They get the tap cell, which they lack, and `_slow` or `_fast` in the library name.

## What is missing

- **No sign-off.** There is no foundry and no foundry deck.
- **No SPICE models, no xschem and ngspice setup, no analog flow.**
- **No Magic or Netgen setup, no parasitic extraction on transistor level** (`sak-pex.py`).
- No IO cells and no layout of the `fakeram45` memories, so a design with them has empty cells in its GDS and LVS rejects it.
- No extraction rules for other than typical wires.

## KLayout DRC

```bash
klayout -b -r $PDKPATH/libs.tech/klayout/drc/nangate45.drc -rd input=design.gds -rd topcell=design -rd report=drc.lyrdb
```

`sak-drc.py --engine klayout` runs the same deck. It has the rule names and values of the FreePDK45 rule table at <https://eda.ncsu.edu/freepdk/freepdk45/>, and the antenna rules, which it checks layer by layer. The rules `WELL.2` and `POLY.3` are not covered. The header of the deck has the details. All 135 cells pass.

## KLayout LVS

The deck compares the MOS devices against a CDL or SPICE netlist as three-terminal devices, so well and substrate ties are not checked. Split gates (a stack built as two parallel half-width stacks) are reduced before the compare. The ports have to have the same names, and in a block the metal has to connect all parts of `VDD` and of `VSS`, otherwise the run stops with a `must-connect` error. Only a netlist with the name of a library cell and without subcircuits may have them apart. The netlist has to contain the standard cells. All 135 cells match their CDL.

```bash
cat design.cdl $PDKPATH/libs.ref/NangateOpenCellLibrary/cdl/NangateOpenCellLibrary.cdl > design_full.cdl
klayout -b -r $PDKPATH/libs.tech/klayout/lvs/nangate45.lvs -rd input=design.gds -rd schematic=design_full.cdl -rd topcell=design
```

`sak-lvs.py --engine klayout --schematic design_full.cdl --layout design.gds --cell design` runs the same deck. OpenROAD writes the CDL of a LibreLane result with `write_cdl -masters <cell CDL> design.cdl` after `read_db final/odb/design.odb`.

## OpenROAD-flow-scripts

The ORFS core of the image has the platform. Use `PLATFORM = nangate45` in the `config.mk` of the design and start the flow in the directory that should hold the results:

```bash
make -f $TOOLS/openroad/orfs/flow/Makefile DESIGN_CONFIG=$PWD/design/config.mk
```

- `make lvs` and `make drc` run the KLayout decks of this PDK. A mismatch or a violation does not fail `make`: read `6_lvs.log` in `logs` and `6_drc.lyrdb` in `reports`.
- Timing is at `typical`. A design gets all corners with `export CORNERS = slow typ fast`.
- `ADDITIONAL_LIBS` of a design is read at `typical`. With `CORNERS`, the libraries of a macro go into `ADDITIONAL_TYP_LIBS`, `ADDITIONAL_SLOW_LIBS` and `ADDITIONAL_FAST_LIBS`.
- A design can set `MIN_ROUTING_LAYER`, `MIN_CLK_ROUTING_LAYER` and `MAX_ROUTING_LAYER`, which the original platform overwrites.
- A design that uses the `OPENROAD_CLKGATE` module needs `export VERILOG_DEFINES = -D OPENROAD_CLKGATE`.
- A clone of the ORFS brings its own `nangate45` platform without these changes. With `export PLATFORM_HOME=$PDK_ROOT/nangate45/libs.tech/orfs` it uses this one.

Regression test 108 of IIC-OSIC-TOOLS has an example design.

## LibreLane

Select the PDK with `sak-pdk nangate45` and run LibreLane with `--manual-pdk`. The design configuration has to remove the steps that need Magic or Netgen:

```json
{
    "meta": {
        "version": 2,
        "flow": "Classic",
        "substituting_steps": {
            "Magic.StreamOut": null,
            "Magic.WriteLEF": null,
            "Magic.DRC": null,
            "Checker.MagicDRC": null,
            "KLayout.XOR": null,
            "Checker.XOR": null,
            "Magic.SpiceExtraction": null,
            "Checker.IllegalOverlap": null,
            "Netgen.LVS": null,
            "Checker.LVS": null,
            "Odb.CheckDesignAntennaProperties": null
        }
    }
}
```

Antenna repair in LibreLane does not count the metal of the cell pins, so a net right at the limit can be left to the KLayout DRC, which the flow runs.

The cells are fast, so the hold repair buffers nearly every short flop-to-flop path. A small block may need a lower `FP_CORE_UTIL` and `"PL_RESIZER_HOLD_SLACK_MARGIN": 0.05` (regression test 106 uses both), otherwise the repair stops with `RSZ-0060`. KLayout LVS of the result is a separate step, see above.
