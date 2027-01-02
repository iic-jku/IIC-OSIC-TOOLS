# ICS55 v2 (ICsprout 55 nm, 55LLULP 1P6M), digital-only

This directory holds the ICsprout 55 nm open PDK as installed by IIC-OSIC-TOOLS, in its v2 data set (1.2 V core, 2.5 V IO, branch `main` of icsprout55-pdk). ICsprout accepts only layouts made with the v2 data from the next shuttle on. The v1 data (7-track cells, 3.3 V IO, branch `ics55-v1`) is not installed. The PDK sources and pinned revisions are listed in `SOURCES`.

## Usage restrictions

ICsprout releases this PDK as a preview. It is not fully silicon- or reliability-qualified. Use is limited to small-batch education and research tapeouts, and commercial mass production is prohibited (see <https://github.com/openecos-projects/icsprout55-pdk>).

## What is included

- Standard cells `ICsprout55_SC9T_BASIC_SVT` (default), `ICsprout55_SC9T_BASIC_HVT` and `ICsprout55_SC9T_BASIC_LVT`, 9 tracks (1.8 um rows, 0.2 um site): CDL, cell list, LEF, GDS, Verilog and NLDM Liberty in the 8 corners at 1.2 V +-10 % (compressed as `.lib.gz`). `iverilog` compiles the Verilog models without `-gspecify` (it does not support their `$setuphold` conditions). Only the typical corners `tt_v1p2_25c` and `tt_v1p2_85c` keep their power tables. In the `ss` and `ff` corners the `internal_power` and `leakage_power` groups are removed (about 75 % of each file), so power analysis works at `tt` only, timing in every corner. The vendor 0.9 V to 1.1 V corners and the CCS views are not installed. The complete files are in release `v2-2026.10.28` of icsprout55-pdk.
- GPIO library `ICsprout_55LLULP1225_IO_0901` (`IC055L_GPIO3P3V_CDG`) with Liberty for 2.5 V and 3.3 V IO supply, and the bond pads `IC055L_PAD_1P6M_5IM_T4M2`. The vendor GDS of the GPIO cells has no diffusion (2/1) and no poly (41/1), so their transistors cannot be checked with DRC or LVS, and a GDS with these cells is not complete. Ask ICsprout how the full cells get into a layout before a tape-out. LibreLane reads a port-only copy of its Verilog (`verilog/IC055L_GPIO3P3V_CDG_bb.v`).
- Tech LEF (`libs.tech/techlef`) and the vendor layer map (`libs.tech/icsprout55.layermap`). The vendor tech LEF has only one minimum spacing per layer. The install script adds the spacing rules of the DRC deck that LEF can express for `MET1` to `MET5` and `VIA1` to `VIA4`: vias with parallel overlap and in arrays, dense line ends and wide metal. In the cell LEF it sets the classes of the antenna diode, the filler cells and the tap cells, which the vendor has as plain `CLASS CORE`. It gives the pins `M1` and `M2` of the Booth encoders `BENCX*` the names of the other views (the vendor LEF has `MET1` and `MET2`). It also adds obstructions of 0.02 um beside dense line ends inside the cells (`ics55_line_ends.py`), so that the router keeps the via of a pin away from them (`MET1_S_5`).
- OpenRCX rules of the five interconnect corners (`libs.tech/openrcx/ics55_{typ,cbest,cworst,rcbest,rcworst}.rules`) from <https://github.com/ckdur/icsprout55-openpdk>, 2D field solutions of the interconnect stack (ITF) that ICsprout publishes. See "RC extraction" below.
- OpenROAD-flow-scripts platform (`libs.tech/orfs/ics55`), written for this image.
- LibreLane configuration (`libs.tech/librelane`), written for this image. It agrees with the 9-track configuration of <https://github.com/ckdur/icsprout55-openpdk>.
- KLayout technology `ics55` (`libs.tech/klayout/tech`).
- KLayout DRC and antenna decks (`libs.tech/klayout/drc/ics55.drc`, `ics55_antenna.drc`) and the layer properties `ics55.lyp` from <https://github.com/ckdur/icsprout55-openpdk>. The decks are translated from the vendor Calibre decks.
- KLayout LVS (`libs.tech/klayout/lvs/ics55.lvs`), digital-only.

## What is missing

- **No sign-off.** The KLayout DRC is a translation of the vendor Calibre deck and the KLayout LVS was written for this image. Neither is a foundry deck.
- **No SPICE models.** The HSPICE and Spectre models that ICsprout has published since December 2026 are not installed, as their MOS models are encrypted and ngspice cannot read them. There is no analog flow and no ngspice or xschem setup.
- **No Magic or Netgen setup.**
- No SRAM or ROM macros and no PLL (upstream generates them with the ECOS compilers).
- No `XNOR4X2` in LibreLane and OpenROAD-flow-scripts: its pin `D` has no access point for the router (`DRT-0073`).
- No decap cells in LibreLane and OpenROAD-flow-scripts: placed next to other cells, the internal node of `FILLCAP*` connects to the neighbour and LVS fails. Each `FILLCAP` matches on its own.

## KLayout LVS

The deck compares the 1.2 V core MOS devices (SVT, HVT, LVT, native) against a CDL or SPICE netlist. Other device types are not extracted, among them the 2.5 V devices, so a design using them fails LVS. The GPIO cells have to be black boxes, as their layout has no transistors. `--klayout-black-box "<expression>"` of `sak-lvs.py -k`, or `-rd blackbox_cells="<expression>"` of the deck itself, does this for the cells whose whole name matches: it compares the names and connections of their pins and leaves out their content. The expression for the GPIO library is

```text
PANA2[CI]?|PCLAMPC?|PCORNER|PCUT|PD[BI]SDU|PFILL(0001|0005|001|01|1|10|2|5)|POSCX(FR)?|PVDD(1|2|POC)|PVDDANA[12][CI]?|PVSS[123]|PVSSANA[12][CI]?|PVSSANA3C?
```

It has to match no cell of the design, whose errors would be hidden (a wide one such as `P[A-Z0-9]+` also matches a block `PLL`). A cell below the top cell that has no devices in the netlist, neither itself nor in the cells below it, has to be a black box too if it has any other pin than `VDD`, `VSS`, `VNW` and `VPW` (in upper or lower case), such as the empty netlist of a macro. Otherwise nothing would check its connections, so the run stops with an error. A cell without devices that only has these supply pins, such as a filler or a tap, or no pin at all gives a warning. The layout has to contain a black box as a cell of the same name, with a label on each connected pin. MOS devices are compared as three-terminal devices, so well and substrate ties are not checked. Split gates (a stack built as two parallel half-width stacks) are reduced before the compare. The ports have to have the same names, and in a block the metal has to connect all parts of `VDD` and of `VSS`, otherwise the run stops with a `must-connect` error. Only a netlist with the name of a library cell and without subcircuits may have them apart.

The netlist has to contain the standard cells. All 719 cells of each of the three libraries match their vendor CDL in `libs.ref/*/cdl`.

```bash
cat design.cdl $PDKPATH/libs.ref/ICsprout55_SC9T_BASIC_SVT/cdl/ICsprout55_9TSVT_basic.cdl > design_full.cdl
klayout -b -r $PDKPATH/libs.tech/klayout/lvs/ics55.lvs -rd input=design.gds -rd schematic=design_full.cdl -rd topcell=design
```

`sak-lvs.py --engine klayout --schematic design_full.cdl --layout design.gds --cell design` runs the same deck. OpenROAD writes the CDL of a LibreLane result with `write_cdl -masters <cell CDL> design.cdl` after `read_db final/odb/design.odb`.

## KLayout DRC

```bash
klayout -b -r $PDKPATH/libs.tech/klayout/drc/ics55.drc -rd input=design.gds -rd topcell=design -rd report=drc.lyrdb
```

`sak-drc.py --engine klayout` runs the same deck. `-rd DENSITY_RULES=NO -rd CHIPEDGE_CHECK=NO -rd chip_level=off` turns off the full-chip rules for a block, as `sak-drc.py --level macro` (the default) and the LibreLane configuration do. `-rd jobs=N` splits the rules over N KLayout processes, which gives the same report and is 4 to 5 times as fast with 8 processes on a small block, where each process needs about 0.4 GB of memory. `sak-drc.py` sets it with `--jobs` (default 4, or the number of CPUs if lower) and `make drc` of OpenROAD-flow-scripts uses `NUM_CORES`, at most 8. LibreLane uses 4, on a small machine set `"KLAYOUT_DRC_DEFINES": {"DENSITY_RULES": "NO", "CHIPEDGE_CHECK": "NO", "chip_level": "off", "jobs": "1"}` in the design. More KLayout threads (`-rd threads=N`) do not speed the deck up. The antenna rules are in the separate deck `ics55_antenna.drc`, which takes the same options (it always runs in one process) and is not run by `sak-drc.py` or LibreLane.

The report has one marker for all instances of a cell with the same violation. `-rd flat=1` lists each place and needs more memory.

Routed blocks of 5000 to 33000 um2 have no violations with the changed LEF files (see "What is included"). A dense block can keep a few: LibreLane runs of an AES core had none with 38 % utilization and one with 45 % (`M2_S_5` or `M3_S_5`), where a wire comes within less than 0.12 um of a jog of its own net, which the router does not check. A lower `FP_CORE_UTIL` helps.

## RC extraction

The OpenRCX rules come from a 2D field solver, not from a foundry extraction. The total wire capacitance is within 2 % (median) of the capacitance tables ICsprout publishes (`techfile/*.captab` of icsprout55-pdk). In the corners other than `typ` this holds without the capacitive etch of the ITF, which the rules apply and the tables do not. With it the rules are 4 % above (`cworst`, `rcbest`) or 8 to 9 % below (`cbest`, `rcworst`) the tables.

Both flows extract with `ics55_typ.rules`. The wire resistances in all five files are the ones at 25 C.

## OpenROAD-flow-scripts

The ORFS core of the image has the platform. Use `PLATFORM = ics55` in the `config.mk` of the design and start the flow in the directory that should hold the results:

```bash
make -f $TOOLS/openroad/orfs/flow/Makefile DESIGN_CONFIG=$PWD/design/config.mk
```

A clone of the ORFS needs `PLATFORM_HOME` and the tools of the image:

```bash
git clone https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git
cd OpenROAD-flow-scripts
git checkout $(cat $TOOLS/openroad/ORFS_COMMIT)
export YOSYS_EXE=$TOOLS/yosys/bin/yosys
export OPENROAD_EXE=$TOOLS/openroad/bin/openroad
export OPENSTA_EXE=$TOOLS/openroad/bin/sta
export PLATFORM_HOME=$PDK_ROOT/ics55/libs.tech/orfs
make -C flow DESIGN_CONFIG=$HOME/design/config.mk
```

- `ICS55_VT` selects the standard cells: `SVT` (default), `HVT` or `LVT`.
- Timing is at `tt`, 1.2 V, 25 C. `SLOW_LIB_FILES` (`ss`, 1.08 V, 125 C) and `FAST_LIB_FILES` (`ff`, 1.32 V, -40 C) are set for a design that defines `CORNERS`.
- `ADDITIONAL_LIBS` of a design is read at `tt`. With `CORNERS`, the libraries of a macro go into `ADDITIONAL_TYP_LIBS`, `ADDITIONAL_SLOW_LIBS` and `ADDITIONAL_FAST_LIBS`.
- `RCX_RULES` selects another extraction corner.
- `make lvs` and `make drc` run the KLayout decks of this PDK. A mismatch or a violation does not fail `make`: read `6_lvs.log` in `logs` and `6_drc.lyrdb` in `reports`. The DRC leaves out the density and full-chip rules.
- A design that uses the `OPENROAD_CLKGATE` module needs `export VERILOG_DEFINES = -D OPENROAD_CLKGATE`.
- The power grid covers the standard-cell area only, a design with macros needs its own `PDN_TCL`. There is no setup for the IO library.

Regression test 083 of IIC-OSIC-TOOLS has an example design.

## LibreLane

Select the PDK with `sak-pdk ics55` (standard cells `ICsprout55_SC9T_BASIC_SVT`, or pass another one as the second argument) and run LibreLane with `--manual-pdk`. The design configuration has to remove the steps that need Magic or Netgen:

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

Designs whose configuration still removes `OpenROAD.RCX`, `OpenROAD.STAPostPNR` and `OpenROAD.IRDropReport`, which older images needed, keep working without extraction.

The hold repair buffers short flop-to-flop paths, so a small block may need a lower `FP_CORE_UTIL` (test 059 uses 35) to leave room for them. KLayout LVS of the result is a separate step, see above. The block flow is tested (regression test 059 of IIC-OSIC-TOOLS), and so is the chip flow (`"flow": "Chip"`) with the IO library up to the GDS (regression test 112). A chip has to observe the following:

- Set `PDN_CFG` to `pdk_dir::libs.tech/librelane/ICsprout_55LLULP1225_IO_0901/pdn_pads.tcl`, together with `PDN_CORE_RING` and `PDN_CORE_RING_CONNECT_TO_PADS`. It adds the connections from the core ring to the supply pads.
- Put the core supply pads `PVDD1` and `PVSS1` on the east or west side. In the north and south the `MET4` stripes of the other supply can block the way from the pad to the ring, and the IR drop report stops with `PSM-0069`.
- Use one `PVDDPOC` per pad ring. The pads need a pitch of at least 50 um, as the bond pads `PAD_P50_DUP_LINE_B` are 50 um pads.
- Write an own SDC file. The generic one gives the pads the limits of the standard cells.
- Add `"flat": "1"` and `"blackbox_cells"` with the expression of "KLayout LVS" above to `KLAYOUT_DRC_DEFINES`. The IO cells are not checked then, the bond pads and all wires are. Without it, `CT_EN_1`, `CT_S_2` and `NW1_R_1` report thousands of violations, as the vendor GDS of the cells has no diffusion. In deep mode the DRC of a pad ring takes far longer.
- Seal ring, metal fill, density and the full-chip DRC rules are not part of the flow.
