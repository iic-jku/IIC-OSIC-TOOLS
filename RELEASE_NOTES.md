# IIC-OSIC-TOOLS Release Notes

This document summarizes the most important changes of the individual releases of the `IIC-OSIC-TOOLS` Docker container.

## 2027.01

* [Adding] the PDK `nangate45` (FreePDK45 with the Nangate Open Cell Library), predictive and digital-only, with KLayout DRC and LVS, LibreLane, OpenROAD-flow-scripts and OpenRCX (`sak-pdk nangate45`)
* [Adding] the core of OpenROAD-flow-scripts with the platforms `nangate45` and `ics55` in `$TOOLS/openroad/orfs`, which runs without a clone or network connection (see README section 3.4)
* [Adding] an OpenROAD-flow-scripts platform and OpenRCX rules for `ics55` (see `$PDK_ROOT/ics55/README.md`)
* [Adding] [`davinci`](https://github.com/IHP-GmbH/davinci), a DRC engine for `ihp-sg13g2` and `ihp-sg13cmos5l` that is much faster than KLayout on large layouts (`sak-drc.py --engine davinci`, issue #566)
* [Adding] [`romgen`](https://github.com/iic-jku/romgen), a mask ROM generator for `ihp-sg13g2` and `ihp-sg13cmos5l` with all views for LibreLane (alpha version, not proven in silicon)
* [Adding] [`mom25d`](https://github.com/erdarnel/mom25d), a 2.5D method-of-moments EM solver for planar circuits, from boards to chip passives (limits in `KNOWN_ISSUES.md`)
* [Adding] `numba` `0.68.1`, which holds `numpy` below 2.6
* [Adding] [`gds2openEMS`](https://github.com/VolkerMuehlhaus/gds2openEMS), which the openEMS examples of `ihp-sg13g2` need (issue #596)
* [Adding] [`netlistsvg`](https://github.com/iic-jku/netlistsvg) (our fork), which draws `yosys` JSON, SPICE and Spectre netlists as SVG
* [Adding] FPGA place-and-route for Cologne Chip GateMate and Gowin (`nextpnr-himbaechel`) with the bitstream tools `gmpack` and `gowin_pack` (issue #563)
* [Adding] the solvers `bitwuzla`, `z3` and `rIC3` for `sby`, which enable its engines `aiger` and `btor` (issue #567)
* [Adding] the `cocotb` libraries `cocotbext-axi` and `cocotb-coverage` (issue #567)
* [Adding] `sak-verilog2sym.py`, which writes and checks the xschem symbol of a digital macro from its Verilog ports, with `--rtl` for RTL simulation in `ngspice` through `d_cosim`
* [Adding] `sak-check-pex-ports.py`, which fails an extracted netlist with a port that lost its devices
* [Adding] `sak-check-analog-nets.py`, which fails a gate-level netlist whose analog nets reach a standard cell or were renamed, tied or left open
* [Adding] `sak-ihp-info-json.py`, which writes the `doc/info.json` of an IHP Open-Silicon MPW design from the layout and checks its seal ring
* [Adding] `start_enroot.sh`, which starts the container with [enroot](https://github.com/NVIDIA/enroot), without Docker or Podman (see README section 5.3)
* [Adding] the container variables `IIC_OSIC_TOOLS_LOCALHOST_ONLY` (binds VNC, noVNC and JupyterLab to localhost) and `JUPYTER_TOKEN` (protects JupyterLab)
* [Adding] `/tool_metadata_python.txt` with the version of every Python package in the image (issue #596)
* [Update] `sak-drc.sh`, `sak-lvs.sh` and `sak-pex.sh` are now the Python programs `sak-drc.py`, `sak-lvs.py` and `sak-pex.py`, which can also be imported (`sak_drc`, `sak_lvs`, `sak_pex`) and have long options (see `--help`). The `.sh` names and the single letters stay valid
* [Update] `sak-drc.py -R` leaves out the recommended (advisory) rules in the KLayout and DaVinci DRC of both IHP PDKs
* [Update] `sak-lvs.py --black-box` also takes a cell without a device, such as a coil, and compares it by its pins (Magic+Netgen with `--hierarchical`). The comparison with a black box warns that its inside is not checked
* [Update] `sak-net2svg.py` replaces `sak-v2svg.sh` and draws Verilog, SystemVerilog, VHDL, SPICE, CDL, Spectre and `yosys` JSON files as SVG. The old name still works (issue #604)
* [Update] `librelane` `3.1.1` with the OpenROAD of LibreLane's own fork (`26.4.post6`): reworked antenna repair, the maximum clock frequency as a metric and a configurable detailed routing seed (`DRT_SEED`)
* [Update] `kpex` `0.17.0` (was `0.15.0`) with field solvers (`kpex extract --field-solver`), netlists from saved results (`--from-result`), Gerber import and faster 2.5D extraction (`--jobs`)
* [Update] `kpex-plugin-palace` `0.5.1` and `kpex-plugin-kqcircuits` `0.5.0` provide field solvers for `kpex`, and `kpex-plugin-gmsh` `0.4.1` meshes circuit boards inside grounded enclosures
* [Update] `pyopus` `0.17.2` with GUI and measurement fixes and command line control of the GUI (`pyog`)
* [Update] `vacask -n <n>` also loads the devices in parallel, and `vacask` saves accounting statistics with the results (`save stat(<name>)`)
* [Update] `door`: the Library Manager renames cells and views, edits categories and copies cells with a wizard, also from the Command Line
* [Update] Magic and Netgen support the MoM capacitors `cap_cmomi` and `cap_cmomf` in both IHP PDKs, drawn in Magic or placed as KLayout PCells
* [Update] KLayout DRC of `ihp-sg13cmos5l` runs about twice as fast on a filled chip
* [Update] the `ngspice` corner files of both IHP PDKs have sections `*_stat_mismatch` for MOS, MOS capacitors, HBTs and capacitors, which vary process and mismatch in one run
* [Update] Xyce has models for the varactor `sg13_hv_svaricap` and the MoM capacitors `cap_cmomi` and `cap_cmomf` of both IHP PDKs. It loads only two plugins at once, so a netlist with MOS transistors and poly resistors cannot have the varactor too. `cap_cmomi` needs `feed` as a number there (`feed=2` for `double`, `1` for `same`, `0` for `none`), also in its xschem symbol, while Magic+Netgen LVS needs the name
* [Update] KLayout DRC of `ics55` runs in parallel processes (`sak-drc.py -j`, LibreLane and OpenROAD-flow-scripts)
* [Update] LibreLane with `ics55` runs OpenRCX, the post-route STA and the IR drop report. To use them in an existing design, remove `OpenROAD.RCX`, `OpenROAD.STAPostPNR` and `OpenROAD.IRDropReport` from `substituting_steps`
* [Update] `ics55`: cells of several threshold voltages can be used in one Verilog simulation
* [Update] KLayout LVS of `ics55` compares the connections of the IO cells of a chip, without their content (`-rd blackbox_cells`, see `$PDK_ROOT/ics55/README.md`)
* [Update] A command given to the container runs without `--skip`
* [Update] various tool and Python package version bumps
* [Changing] KLayout DRC of both IHP PDKs reports errors it missed before, so a layout that passed can now fail: spaces between two wide lines, also with jogs (`M1.e`, `M1.f`, `Mn.e`, `Mn.f`, `TM2.bR`), contacts and vias outside their layer (`Cnt.c`, `Cnt.d`, `CntB.h1`, `V1.c` to `V4.c`, `TV1.c`, `TV1.d`, `TV2.c`, `TV2.d`), wells of two instances of a cell (`NW.b1`, `NBL.c`, `NBL.d`, `NBL.e`), enclosures of zero (`Pas.c`, `MIM.c`, `Padb.c`, `Padc.c`, `Sdiod.b`, `Sdiod.c`), vias across the edge of a MIM (`MIM.d`), filler too close to or on other shapes (`AFil.c`, `AFil.d`, `AFil.e`, `AFil.j`, `GFil.e`), a metal line of less than 7 um at a pad (recommended rule `Pad.eR`), and in the extra rules overlaps and the pads of solder bumps and copper pillars. The local density is checked in a layout of one window of 800 um and has no minimum inside `IND`
* [Changing] KLayout LVS of both IHP PDKs compares `m` of the MOS capacitors, the varactor and the inductors, and stops when this `m` is not a positive whole number. It also stops at an inductor with an open or shorted turn, or with a closed loop on purpose, such as two parallel strips at a crossing. In `ihp-sg13g2` it also extracts poly resistors inside an `isolbox`, so a schematic without them no longer matches
* [Changing] KLayout LVS of `ics55` stops on a cell below the top cell that has other pins than `VDD`, `VSS`, `VNW` and `VPW` but no devices in the netlist, such as an empty macro, which could match before. `sak-lvs.py --klayout-black-box <expressions>` (new) or `-rd blackbox_cells` of the deck compares it by its pins. The decks of `ics55` and `nangate45` also stop if such a cell only holds other cells without devices
* [Changing] `m` has an effect in `ngspice` on the HBTs, `sg13_hv_svaricap` and `isolbox` of the IHP PDKs, and the mismatch of their MOS transistors falls with 1/sqrt(`m`), as for devices in parallel
* [Changing] Magic connects the emitter of `npn13G2` in `ihp-sg13g2`, adds no body capacitance to its poly resistors, whose models contain it, and extracts antenna diodes under `ThickGateOx` in both IHP PDKs, so netlists with these devices change
* [Changing] Xyce gives the poly resistors of both IHP PDKs the width, contact resistance, corners and `m` of `ngspice`, and MOS transistors with several gates their full junction capacitance, so results change
* [Changing] The xschem symbols `ptap1_ring` and `ntap1_ring` of both IHP PDKs count the perimeter once, so their resistance nearly doubles, and `pnpMPA` passes the size of its collector, so the collector capacitance changes
* [Changing] The default core ring of `ihp-sg13cmos5l` in LibreLane is the one of `ihp-sg13g2` (width 5 um, spacing 2 um, offset 4.5 um), since the old one failed. A design that sets only width and spacing gets an offset of 4.5 um instead of 2 um
* [Changing] KLayout LVS of `ics55` also compares port names and the multiplier `M`, and rejects a block whose rails are only connected by name
* [Changing] `TR-1um`: the ngspice models moved from `libs.tech/spice/models` to `libs.tech/ngspice/models`, so adapt `.include` lines. xschem now writes netlists to `simulation/` next to the schematic
* [Changing] `sak-lvs.py -k` on `sky130A` and `gf180mcuD` fails when the ports of the top cell are connected in another order than in the schematic, e.g. swapped pins, and names the ports without a label in the layout (issue #677). The deck of `sky130A` joins an isolated P-well in a DNWELL to the substrate, so a correct cell with both as ports fails too, unless `-J <P-well port>,<substrate port>` is given
* [Changing] `kpex` corrects the resistance of bends, contact pads and adjacent contacts, so extracted values can change
* [Changing] `kpex` writes a separate 2.5D port for each pin label (including `VNB` and `VPB` of `sky130A`) and orders ports by the schematic with `--schematic`, so check positional subcircuit calls
* [Changing] saved `kpex` 2.5D results and prepared PEX inputs have to be generated again
* [Changing] `kpex` replaces `--gds` with `--layout`. The old option still works with a warning
* [Changing] `vacask` accepts only `.osdi` files with OSDI 0.5, so compile Verilog-A sources again with the `openvaf` of this image
* [Changing] With a CPU quota (`docker run --cpus`), a login shell sets `OMP_NUM_THREADS` and `OPENBLAS_NUM_THREADS` to the quota unless they are given, which makes NumPy much faster on large hosts (issue #604)
* [Changing] `PYTHONPYCACHEPREFIX` is no longer set, which speeds up the first import in a new container. Python now writes `__pycache__` next to your own modules, set `PYTHONPYCACHEPREFIX=/tmp/pycache` for the old behaviour (issue #604)
* [Changing] The container uses `tini` as init process, so it leaves no zombie processes and commands such as `sleep infinity` stop at once. Derived images should keep the entrypoint (issue #623)
* [Remove] `fault` (`fault-dft`), which has reached end of life
* [Remove] the static libraries of `surelog`, `kepler-formal`, `ghdl` (`libghdl.a`) and the OpenROAD of LibreLane, and the gnucap model tests of `ihp-sg13g2`, to reduce the image size
* [Fix] `ngspice` BSIM4 (4.5 to 4.8) applies the STI stress (`sa`, `sb`) and well-proximity mobility again. Images from `2023.03` to `2026.12` are affected: in `sky130A`, the drain current of devices with `sa` and `sb` above 0 changes (2 to 12 % at 0.265 um), including the IO cells. The default of the xschem symbols (`sa=0 sb=0`), `gf180mcuD` and the IHP PDKs do not change (issue #546)
* [Fix] `ngspice` `d_cosim` no longer loses the first transition of an output bit (issue #549), and with Verilator passes all bits of ports of 33 to 64 bits (issue #550). Rebuild existing libraries with `ngspice vlnggen`
* [Fix] `openvaf` computes the derivatives of `atan2`, `hypot`, the real `%` and some sums multiplied by a factor, and Laplace filters given by roots or with more zeros than poles, correctly. Compile affected models again
* [Fix] VACASK simulates the HBTs `npn13G2l` and `npn13G2v` of `ihp-sg13g2` from xschem, where it stopped with "Parameter 'el' not found."
* [Fix] VACASK gives the same currents as ngspice for the antenna diodes (breakdown), MOS symbols with `body=GND` and `lvsres` of both IHP PDKs. The breakdown current did not scale with the area and `GND` was a floating node, both without a message, and `lvsres` stopped the simulation
* [Fix] VACASK finds the standard and IO cell libraries of `ihp-sg13cmos5l` (`sg13cmos5l_stdcell.inc`, `sg13cmos5l_io.inc`), where it found only those of `ihp-sg13g2`
* [Fix] `sak-drc.py -m` reports errors on the edge of the top cell, and errors in subcells when the top cell has no shapes of its own, where it reported the layout clean before. Clean layouts with subcells take longer
* [Fix] `sak-drc.py -f` and `sak-lvs.py -F` refuse more patterns that match the top cell (backward ranges such as `[z-a]`), with which Magic checked an empty cell
* [Fix] `sak-drc.py`, `sak-lvs.py` and `sak-pex.py` stop with an error on unknown or misplaced options, an empty `-w` and corrupt gzipped layouts, end the started tools on Ctrl-C, and no longer report an internal error as findings (exit code 1)
* [Fix] `sak-lvs.py` without `-H` and `sak-pex.py` keep cells that Magic extracts as one device, such as `cap_cmomi` and `cap_cmomf` of `ihp-sg13cmos5l`, where LVS found no device and PEX gave only the metal coupling. The PEX netlist has no capacitance from their plates to the substrate
* [Fix] `sak-pex.py` leaves no netlist of an earlier run after a failed extraction, and `-s 0` also removes the continuation lines of the port list
* [Fix] `sak-spice-model-red.py` writes model files that `ngspice` can load. A reduced corner of `sky130A` starts in about 1 s instead of 6 s (issue #614)
* [Fix] `sak-run-summary.py` reports a LibreLane run stopped with `--to` or `--reproducible`, or with an unfinished `--last-run` session, as not finished (issue #558)
* [Fix] `sak-pdk` returns 0 after a successful switch, and returns 1 and keeps the selected PDK for a missing PDK or unknown standard cell library (issue #604)
* [Fix] `gds3d.sh` finds the `sky130A` techfile, which was missing in the image
* [Fix] KLayout DRC of `ihp-sg13cmos5l` applies the rule values given with `--drc_json`
* [Fix] KLayout: the keys `F9` to `F12` start DRC, DRC options, LVS and LVS options also for `ihp-sg13cmos5l`
* [Fix] KLayout LVS of both IHP PDKs passes a schematic with the `sub!` symbol in the strict port check, a flat varactor in any orientation, and a MoM capacitor with a pin of the parent cell on its port, and extracts touching MoM capacitors as separate devices
* [Fix] Taps, `pnpMPA`, `lvsres` and, for LVS, the HBTs `npn13G2l` and `npn13G2v` of the IHP PDKs stay in the xschem netlist when they are on a bus net such as `D[3]` or an array. They were missing without an error
* [Fix] Monte Carlo runs of both IHP PDKs in Xyce no longer stop or give each device its own process variation, and `isolbox` of `ihp-sg13g2` no longer gives a wrong operating point in `ngspice`
* [Fix] Magic DRC no longer reports false errors on `npn13G2L` and `npn13G2V` of `ihp-sg13g2` (`illegal_type_in_npn`) and on the bond pads (`Slt.c`) and IO cells (`CntB.h1`) of `ihp-sg13cmos5l`
* [Fix] Yosys reads the SRAM macros of both IHP PDKs, their low-voltage flip-flops and latches work in Verilator, and an analog pad adds no delay of 1000 ns in the timing analysis
* [Fix] `ics55`: the LEF files have the via, line-end and wide-metal spacing rules the vendor files lack, so routed blocks pass the KLayout DRC, and seal-ring rules are no longer checked on a block
* [Fix] `ics55`: routing no longer stops with `DRT-0073`, LibreLane estimates wires with calibrated resistances and capacitances, and filler and tap cells no longer count as logic (utilization of 100 %)
* [Fix] `ics55`: the LibreLane chip flow works with the IO library (see `$PDK_ROOT/ics55/README.md`)
* [Fix] Commands started without a login shell (`docker exec`, a CI step, `docker run --entrypoint`) find the tools, the Python modules and the default PDK `ihp-sg13g2` (issue #596)
* [Fix] Verilator, also with `cocotb`, builds in a container with a read-only root file system, and the first build in a new container is several times faster (issue #614)
* [Fix] Python starts in about half the time (issue #604)
* [Fix] Python programs that ask for the user name, such as `gdsfactory`, run without a login shell or the entrypoint (issue #614)
* [Fix] `ciel ls --pdk-family ihp-sg13g2` prints an empty list instead of stopping with `PermissionError` (issue #614)
* [Fix] VNC with a `DISPLAY` other than `:1`: noVNC connects to its own session
* [Fix] The container no longer stops without a message when `IIC_OSIC_TOOLS_QUIET` and `IIC_OSIC_TOOLS_DISABLE_NSSWRAPPER` are both set
* [Fix] The icons in `/usr/share/pixmaps` are readable for every user
* [Fix] `DRY_RUN=1` prints all commands: `start_vnc.sh` and `start_jupyter.sh` left out the `run` command of the container
* [Build] new regression tests 080 (`sak-verilog2sym.py`), 081 (`sak-check-pex-ports.py`), 082 (BSIM4 stress mobility in `ngspice`), 083 (OpenROAD-flow-scripts with `ics55`), 084 (`d_cosim` ports in `ngspice`), 085 (`sak-check-analog-nets.py`), 086 (`sak-ihp-info-json.py`), 087 (startup on a shared network), 088 (`romgen`), 089 (solvers for `sby`), 090 (`cocotbext-axi` and `cocotb-coverage`), 091 (`davinci`), 092 (Python interface of the SAK DRC, LVS and PEX commands), 093 (`opencdc`), 094 (Python package version list), 095 (`spicebind`), 096 (`cocotbext-ams`), 097 (openEMS example of `ihp-sg13g2`), 098 (environment without a login shell), 099 (access rights), 100 (`sak-pdk`), 101 (`verible-verilog-syntax` and `surelog`), 102 (`sak-net2svg.py` and `netlistsvg`), 103 (`sak-spice-model-red.py`), 104 (init process), 105 (GDS3D techfile), 106 (`mom25d`), 107 (KLayout decks of `nangate45` and `ics55`), 108 (OpenROAD-flow-scripts with `nangate45`), 109 (LibreLane with `nangate45`), 110 (KLayout DRC rules of `ics55`), 111 (all cells of `nangate45` and `ics55` in a block) and 112 (chip with the IO cells of `ics55`)
* [Build] more new regression tests: 119 (`sv2v`, `slang`, `svck`, `nvc`, `covered`, `kepler-formal` and `mcy`), 120 (`irsim`, `cvc_rv`, `padring`, `vlog2Verilog`, `vlog2Spice`, `fasthenry` and `fastercap`), 121 (SAK helpers for layouts, schematics and Verilog), 122 (GUI programs) and 123 (Python packages and `rggen`)
* [Build] regression tests: three-digit numbers, tests 002, 006, 011 to 014 and 066 merged into others, and `_tests/check_repo.sh` checks the start scripts and the test list on every pull request
* [Docs] `README.md` describes exit status, threads and limits in batch jobs (section 3.2) and read-only containers (section 3.3)

## 2026.12

* [Adding] [`xezim`](https://github.com/aionhw/xezim) `0.11.7`, a SystemVerilog simulator with UVM, DPI, VPI and a `cocotb` runner (`import xezim_runner`)
* [Adding] [`checkrtl`](https://github.com/chipsalliance/uhdm2rtlil/tree/main/src/plugins/checkrtl) `yosys` plugin for structural RTL, clock domain crossing and DFT checks before synthesis (`yosys -m checkrtl`)
* [Adding] the PDK `TR-1um`, the NDA-free [1 um CMOS PDK](https://github.com/OpenSUSI/TR-1um) of Tokai Rika published by OpenSUSI: xschem symbols, ngspice models, KLayout technology with PCells, DRC and LVS, and the standard cells `tr1um_os_sc_11t` (select with `sak-pdk TR-1um`, KLayout DRC and LVS with `sak-drc.sh -k` and `sak-lvs.sh -k`)
* [Adding] `sak-via-redundancy.py`, which reports the single vias and contacts whose failure opens a net, each with a room test for a second cut (`ihp-sg13g2`, `ihp-sg13cmos5l`, `sky130A` and `gf180mcuD`)
* [Adding] `sak-current-density.py`, which checks the DC current of every wire and via against the limits of the process specification, from the current budget of a chip or the current view of a macro, reports the current and the IR drop of each pad, holds the rated pins of the IO cells against their ratings and the static IR drop at each load against the budget's limit, and writes current views (`ihp-sg13g2`, `ihp-sg13cmos5l`, `sky130A` and `gf180mcuD`)
* [Adding] the EZ130 8T standard-cell library to `ihp-sg13cmos5l` as `libs.ref/ez130_8t`, with the technology LEF `ez130_sg13cmos5l_tech.lef` for its metal stack (`ihp-sg13g2` keeps only `ez130_sg13g2_tech.lef`)
* [Adding] KLayout lists the EZ130 8T cells (`ez130_8t`), the IO cells (`sg13g2_io`, `sg13cmos5l_io`) and the SRAM macros (`sg13g2_sram`, `sg13cmos5l_sram`) of both IHP PDKs as cell libraries in the Instance dialog
* [Adding] power-cut cells `Powercut*`, `PowercutVdd*` and `PowercutIOVdd*` (5 to 50 um) in all views of the IO libraries of both IHP PDKs, and the pin `padbare` of `IOPadAnalog`, its core-side connection, in LEF, Liberty, Verilog, SPICE and xschem
* [Update] `kpex` `0.15.0` (was `klayout-pex` `0.11.1`), with DSPF export and network reduction, schematic back-annotation, pluggable calibration solvers and corrected resistance extraction through ring-shaped and diagonal vias
* [Update] `kpex-plugin-palace` `0.4.1` with calibration support and `kpex-plugin-gmsh` `0.3.1` with corrected conformal dielectric geometry
* [Update] `kpex-plugin-kqcircuits` `0.4.0` exports KPEX scenes as KQCircuits simulation scripts, GDS geometry and excitation maps for Gmsh/Elmer
* [Update] `sak-pex.sh -k -u` keeps a device `kpex` has no model for, such as the sky130A photodiode, with its LVS class name as model (`--unmapped-devices keep`), where the run stopped before
* [Update] `sak-lvs.sh -H` compares a chip hierarchically with Magic+Netgen, `-F <cells>` reads cells flat that take an implant from outside
* [Update] `sak-lvs.sh -B <cells>`, `-D <models>` and `-N <file>` give Magic+Netgen black boxes compared by their pins, diodes with the longer side as `w` in both netlists, and extra Netgen setup lines. A cell empty in one netlist only, which Netgen compares by its pins, fails the run
* [Update] `sak-lvs.sh -J <nets>` and `-W` accept the port mismatches of joined nets and of a fill wrapper without labels in the KLayout verdict
* [Update] `sak-drc.sh -f` can be repeated, and `-p` adds the flatglob patterns of the PDK's `libs.tech/magic/read_*_gds.tcl` lists (the IHP IO cells and SRAM), leaving out one that matches the top cell
* [Update] `gdscheck` `v0.2.3`, which adds experimental `sky130A` support (`sak-drc.sh -g`)
* [Update] `pyopus` `0.17` with the VACASK simulator and design demos for `ihp-sg13g2`, now installed from PyPI
* [Update] `sky130A` and `gf180mcuD` from `open_pdks` `18519922`: in `gf180mcuD`, xschem's ERC no longer reports nets driven by IO cells as undriven, the KLayout LVS connects Metal4 to the Via4 under the top metal, Magic DRC adds the deep N-well spacing and metal slot rules, and `gf180mcu_ocd_io` gains four analog pad cells
* [Update] `ihp-sg13g2` and `ihp-sg13cmos5l` from the `dev` branch of IHP-Open-PDK: an `lvsres` PCell and xschem symbol in both PDKs, 3-terminal MOS symbols in xschem, Magic `read_io_gds.tcl` for the IO cells, and KLayout LVS fixes for Schottky diodes inside a sealring, isolbox diodes and NPN transistors
* [Update] various tool and Python package version bumps
* [Changing] The Gmsh, Elmer, Palace and KQCircuits exporter packages now ship as `kpex-plugin-*`
* [Changing] `sak-open.py` opens each file once: a click on a file that is already open starts no second copy and, in the VNC desktop, brings its window to the front (not for magic), and "Open new copy" in the right-click menu starts one anyway
* [Changing] `ics55` uses the KLayout DRC deck of `icsprout55-openpdk`, translated from the complete vendor Calibre deck, with an antenna deck (the community deck was removed from GitHub), so DRC results can differ
* [Changing] KLayout DRC of both IHP PDKs looks for the antenna protection diode per metal layer and flags filler inside drawn shapes (`AFil.c1`, `GFil.d`, `MFil.c`, `TM1Fil.c`, `TM2Fil.c`), so a layout that passed can now report antenna and filler errors
* [Changing] Magic extracts the `ihp-sg13g2` Schottky diode `schottky_nbl1` per unit cell, where the drawn outline gave each diode 10.6 times its junction area, so every post-layout netlist with one changes
* [Changing] KLayout LVS of both IHP PDKs compares `w` and `l` of the metal resistors (`lvsres`, `res_metal1` to `res_topmetal2`) and merges them in parallel only, so each one in the layout needs its own in the schematic
* [Changing] xschem of both IHP PDKs places the IO pad symbols by their bare names (`sg13g2_IOPad<cell>.sym`, `sg13cmos5l_IOPad<cell>.sym`), so a schematic that places `sg13g2_io/sg13g2_IOPad<cell>.sym` or `sg13cmos5l_io/sg13cmos5l_IOPad<cell>.sym` needs the bare name, core logic on `IOPadAnalog` connects to `padbare` (`pad` has no core-side port), and a schematic that places an IO subcell symbol directly has to be wired again (migration in iic-jku/IHP-Open-PDK#86)
* [Fix] `sak-lvs.sh -k` folds the fingers of a multi-finger MOS on gf180mcuD (deck switch `combine`), which failed KLayout LVS with one device per finger
* [Fix] `sak-open.py` switches to the open tab when a schematic is clicked again, where xschem showed an "already open" warning and then stopped working until restarted
* [Fix] KLayout opens and creates layouts in the technology of the active PDK, so its PCell libraries appear in the Instance dialog (every PDK but `ihp-sg13g2` got `sg13g2`)
* [Fix] Magic DRC of `ihp-sg13g2` no longer checks `MIM.i`, which the layout rules dropped in Rev. 0.2
* [Fix] Magic `generate_fill.py` of both IHP PDKs runs with a `.magicrc` present, and in `ihp-sg13g2` keeps fill inside the seal ring and off poly resistor bodies
* [Fix] Magic+Netgen LVS no longer reports a property error on every correct device for the Monte Carlo switch `mm_ok` in `ihp-sg13cmos5l` and for `wfeed` of `cap_rfcmim` in `ihp-sg13g2`
* [Fix] KLayout `run_drc.py --mp` of both IHP PDKs fails when a rule table crashed, where it reported the remaining tables as a pass
* [Fix] the `ihp-sg13cmos5l` IO cell `LevelDown` uses the CMOS5L `SecondaryProtection` with its `plus` and `minus` pins, as the CDL does
* [Fix] xschem of `ihp-sg13cmos5l` lists `libs.tech/xschem` once and finds the IO cell views and the PDK modules, as `ihp-sg13g2` does
* [Fix] ASAP7 FinFETs in ngspice and VACASK use BSIM-CMG 107, the version their model cards are written for, where Idsat read up to 8 % and Ioff up to 45 % low
* [Fix] PyOPUS runs in parallel over MPI: `mpi4py` was missing, and `PARALLEL_MIRRORED_STORAGE` now covers `$DESIGNS`, `$HOME` and `/tmp`
* [Fix] Open MPI starts as root, the default user of `start_shell.sh`, where `mpirun` refused to run
* [Fix] `vacask` loads the OpenMP build of OpenBLAS, as VACASK recommends, and runs with one thread unless `vacask -b <n>` asks for more, also when called by its full path, where every run started one thread per logical CPU (up to 64) and overloaded hosts running simulations in parallel (`OPENBLAS_NUM_THREADS` no longer applies to it, `OMP_NUM_THREADS=1` keeps it at one thread)
* [Fix] `sky130A_mr.drc`, the KLayout DRC of `sky130A`, checks `nwell.6` against flat nwell holes, where it reported the excluded IO cell `sky130_fd_io__gpiov2_amux` on some chip builds and not on others (fossi-foundation/mpw_precheck#4)
* [Build] new regression tests 68 (`xezim`), 69 and 70 (`sak-open.py`), 71 (`sak-via-redundancy.py`), 72 (`sak-current-density.py`), 73 (`checkrtl`), 74 (PyOPUS with VACASK and `ihp-sg13g2` on MPI workers), 75 (OpenBLAS threads of `vacask`), 76 (EZ130 8T in both IHP PDKs, read by OpenROAD), 77 (TR-1um), 78 (technology of a new KLayout layout in every PDK) and 79 (`nwell.6` repair of `sky130A_mr.drc`), and test 38 also checks the KLayout libraries of the IO cells, the SRAM macros and EZ130 8T

## 2026.11

* [Adding] [`prep-ic`](https://github.com/iic-jku/prep-ic), a GUI and Python API to plan the pad ring, pinout and early floorplan of an IC
* [Adding] `KQCircuits` for standalone layout generation and simulation input export
* [Adding] `klayout-pex-plugin-kqcircuits` `0.1.1`, a development scaffold that does not translate scenes yet
* [Adding] KLayout plugin [`klayout_em_export`](https://github.com/VolkerMuehlhaus/klayout_em_export) (menu `EM`), which sets up a Palace or openEMS simulation of a layout region
* [Adding] the UVM 2020-3.2 library for Verilator in `$UVM_HOME`
* [Adding] `universal-ctags` for go-to-definition in editors
* [Adding] the [ASAP7](https://github.com/The-OpenROAD-Project/asap7) 7 nm FinFET predictive PDK (`sak-pdk asap7`, not manufacturable) with the 7.5-track standard cells for LibreLane, BSIM-CMG models for ngspice, Xyce and VACASK, xschem symbols, KLayout DRC and LVS decks (also through `sak-drc.sh` and `sak-lvs.sh`), and gm/ID tables for pygmid
* [Adding] passive devices for analog design with ASAP7, which defines FinFETs only: metal resistors `rm1` to `rm9`, a TiN thin-film resistor `rtfr` (assumed parameters), MOM capacitors `cmom_m<bot>m<top>` and MOS capacitor symbols, with models, xschem symbols and KLayout LVS and DRC rules
* [Adding] the KLayout PCell library `ASAP7` with a PCell for every ASAP7 device that has a model (FinFETs, MOS capacitors, resistors, MOM capacitor) and body contacts, and a mismatch switch `mm=1` for the FinFETs and `rtfr`
* [Adding] for analog design with ASAP7 (assumed parameters): gate lengths of 24 nm to 80 nm, the 1.8 V IO FinFETs `nmos18_rvt` and `pmos18_rvt`, junction diodes and a vertical PNP, KLayout LVS with body nets (`-rd body=true`) and wire capacitance and resistance extraction to a simulation netlist (`-rd pex=<file>`, `-rd pex_res=true`), a pad plate, and a routed example circuit
* [Adding] the 3.3V standard-cell library [`gf180mcu_as_sc_mcu7t3v3`](https://github.com/AvalonSemiconductors/gf180mcu_as_sc_mcu7t3v3) of Avalon Semiconductors to `gf180mcuD`, with a LibreLane configuration (`STD_CELL_LIBRARY=gf180mcu_as_sc_mcu7t3v3`)
* [Adding] the split-voltage IO library `gf180mcu_ocd_io` and the 3.3V SRAM `gf180mcu_ocd_ip_sram` to `gf180mcuD`, which complete the 3.3V set of the wafer.space template
* [Adding] the digital-only PDK `ics55`, the [ICsprout 55 nm open PDK](https://github.com/openecos-projects/icsprout55-pdk) in its v2 data set (1.2 V core, 2.5 V IO), which ICsprout requires from the next shuttle on: the 9-track standard cells in SVT, HVT and LVT, the GPIO library, a LibreLane configuration, the community KLayout DRC and a digital-only KLayout LVS (no SPICE models, no sign-off, see `$PDK_ROOT/ics55/README.md`)
* [Adding] `sak-report.py`, `sak-gds-info.py`, `sak-run-summary.py` and `sak-job.py`: DRC, LVS, layout and LibreLane run summaries and a job runner, each with `--json` for scripts and Makefiles
* [Update] `sak-drc.sh`, `sak-lvs.sh` and `sak-render.py` take `--json`, and `sak-render.py --bbox` renders a region
* [Update] `sak-drc.sh -g` runs `gdscheck` as a third DRC engine (`-s` selects a rule suite, `-D` single rule decks)
* [Update] `sak-drc.sh -j <n>` limits the number of KLayout DRC processes (default `min(4, nproc)`), and a crashed rule deck exits with 7
* [Update] `sak-pex.sh -k` extracts with the `kpex` 2.5D engine instead of Magic, with the new options `-S` (schematic for the device check), `-R` (full-RC reduction) and `-g` (substrate tie net)
* [Update] `sak-pex.sh -c <fF>` sets the capacitance threshold of the Magic engine, below which a parasitic capacitor is left out of the netlist (default `0.01`, the 10 aF it used before)
* [Update] `klayout-pex` `0.11.1` (was `0.6.8`), with non-rectangular capacitance extraction, updated PDK coefficients and `kpex calibrate`
* [Update] `kpex` retains unmapped LVS devices in netlists with `--unmapped-devices keep`, with simulation models supplied separately
* [Update] FasterCap `6.4.0` (was `6.0.7`) from the [IIC-JKU fork](https://github.com/iic-jku/FasterCap), with BLAS acceleration and full-precision JSON reports (`--report`)
* [Update] `yosys` `0.71` with `eqy`, `sby`, `mcy` and the GHDL and Slang plugins, which no longer drops a unary operator in front of a size cast
* [Update] `snp2le` `0.2.2`, which writes `xyce` netlists and runs `xyce` testbenches
* [Update] `librelane` `3.1.0.dev6` with OpenROAD `26Q4`, `cace` `2.13.0` and `ciel` `3.2.0`
* [Update] `gdscheck` `v0.2.1`, which adds ASAP7 support
* [Update] various tool and Python package version bumps
* [Changing] FasterCap's corrected dielectric and conductor calculations can change results, refinement and convergence decisions, including compared with `6.3.0`
* [Changing] FasterCap exits with 75 when GMRES does not converge and with 65 on NaN or infinite entries (was 0), and `kpex` stops on both
* [Changing] the uncompressed Liberty `.lib` files in `libs.ref` of all PDKs are removed to save space, only the gzipped `.lib.gz` files ship (announced in 2026.08), so flows and scripts that name a `.lib` path need `.lib.gz`
* [Changing] IHP's LibMan is now DOOR and starts as `door`, `libman` still works
* [Changing] `start_x.sh` adds `--net=host` with SSH X11 forwarding (`ssh -X`), and keeps the Xauthority file out of `/tmp` with Docker installed as a snap
* [Changing] the `.sh` start scripts announce the image copy of the first rootless Podman start, which takes minutes
* [Remove] FasterCap's undocumented options `-s`, `-kc`, `-km` and `-ph`
* [Remove] the `vtk` and `pyvista` Python packages (about 600 MB), which the 3D field viewer of `setupEM` needs installed by hand (see [KNOWN_ISSUES.md](KNOWN_ISSUES.md))
* [Fix] `sak-lvs.sh` fails on Netgen property errors (e.g. a differing W or L), which passed before
* [Fix] Netgen LVS compares the size of MIM capacitors in every directory, where the result depended on the netlist path and a wrongly sized capacitor could pass (Netgen `1.5.332`)
* [Fix] `sak-lvs.sh -k` matches the devices of xschem netlists with `sky130A`
* [Fix] `run_palace -np N` runs Palace on N MPI processes, where every N above 1 aborted
* [Fix] `USER` is `designer` in a `docker exec` login shell when the container UID has no passwd entry
* [Fix] `sak-drc.sh -k` leaves the gf180mcu dummy COMP deck out of `-l precheck` and `-l macro`, where it failed every block without COMP
* [Fix] `sak-drc.sh -f` refuses a pattern that matches the top cell, with which Magic reported any layout clean
* [Fix] `buildxyceplugin` compiles Verilog-A models into Xyce plugins again (broken since `2025.11`)
* [Fix] Verilator models with `--trace-fst` compile again (broken since Verilator `5.052`)
* [Fix] `sudo` works without a password in the devcontainer image
* [Fix] `kpex` recognizes fixed-width `sky130A` precision-poly resistors with short or rotated bodies
* [Fix] `kpex` preserves polygon holes and corrects `sky130A` varactor recognition, NPN extraction and BJT contact ownership
* [Fix] LibreLane `Odb` steps work when LibreLane is started as `python3 -m librelane` or through its Python API, which ran an OpenROAD without `-python` (broken since `2026.10`)
* [Build] new regression tests 41 (Verilator FST tracing), 42 (Verilator with UVM), 43 (`run_palace` with MPI), 44 (`USER` in a login shell), 45 (`buildxyceplugin`), 46 (KQCircuits export), 47 and 48 (open-pdks regression tests with gf180mcuD and sky130A), 49 (VLSI design course examples with ihp-sg13cmos5l), 50 (LibreLane OpenROAD with Python), 51 (Netgen MIM capacitor area), 52 and 66 (`iverilog -gspecify` with the IHP and sky130 standard cells), 53 (LibreLane with the gf180mcuD 3.3V standard cells), 54 to 58 (`sak-report.py`, `sak-gds-info.py`, `sak-job.py` and `sak-render.py`), 59 (LibreLane, DRC and LVS with ics55), 60 to 65 (ASAP7 models, KLayout LVS and DRC, LibreLane, pygmid, SAK commands and analog devices) and 67 (OpenROAD with the gf180mcuD 3.3V IO and SRAM)
* [Build] a nightly build of `next_release` with the newest upstream tool versions, published as `ghcr.io/iic-jku/iic-osic-tools:nightly`
* [Docs] `README.md` describes how to run the nightly image (section 4.4.3) and lists the contributors (section 7)

## 2026.10

* [Adding] [`opencdc`](https://github.com/Ayoubbelguellaoui/CDC), a static clock domain crossing (CDC) checker for Verilog/SystemVerilog RTL
* [Adding] ETH Zurich's EZ130 8T standard-cell library `v1.1` as `ihp-sg13g2/libs.ref/ez130_8t` (library views only, no LibreLane configuration yet)
* [Update] `gdscheck` `v0.2.0`, which adds `gf180mcu` support and runs about 4x faster
* [Update] various tool and Python package version bumps
* [Changing] VACASK's Python helpers are now the package `vacask`: postprocess scripts should import `from vacask.rawfile import rawread` (the old `from rawfile import rawread` keeps working through an alias module), and the converters run as `python3 -m vacask.<converter>`
* [Changing] the `eda_server_*.sh` scripts prefer rootless Podman when it works, check the host setup it needs, and run on macOS
* [Fix] `eqy` finds its plugins again when called from `PATH`
* [Fix] VACASK applies the delay of `absdelay()` in Verilog-A models (e.g. `tline_ideal`), which it treated as zero before, as OpenVAF is now built from branch `mb-experimental`
* [Fix] VACASK loads every corner section of the IHP PDK models (HV MOS mismatch, MOSCAP, Schottky diode statistics), and the "Add VACASK models symbol" menu entry includes the diode, PNP and MOSCAP corners
* [Fix] VACASK simulates the MoM capacitors `cap_cmomi` and `cap_cmomf` of `ihp-sg13g2`, whose models were not compiled for it
* [Fix] `combine_snp` (Palace) de-embeds the ports again with scikit-rf 2.x, and applies each port's inductance to its own port
* [Fix] the LV standard cells of both IHP PDKs are registered as KLayout libraries again
* [Fix] PyOPUS evaluations run again under Podman, and `pyopus` follows upstream `main` for the fixes made after `0.12`
* [Fix] ngspice uses 8 threads (the ngspice default) with `sky130A` too, as it already did with the other PDKs, instead of 4
* [Fix] `sak-open.py` sizes its extension columns to the widest label, so long labels such as `.gds.gz (5)` are no longer cut off
* [Build] OpenROAD is built with Bazel instead of the deprecated CMake build
* [Build] new regression tests 36 (VACASK with the IHP PDKs), 37 (VACASK `absdelay`), 38 (KLayout standard-cell libraries of the IHP PDKs) and 39 (PyOPUS with ngspice)
* [Docs] `AGENTS.md` with the repository conventions for coding agents
* [Docs] `KNOWN_ISSUES.md` lists SystemVerilog constructs that Yosys silently mis-synthesizes or rejects, with workarounds
* [Docs] Simon Dorrer joins Harald Pretl and Georg Zachl as author in `CITATION.cff` and the image metadata

## 2026.09

* [Adding] the 3.3 V high-voltage standard-cell libraries of both IHP PDKs, `sg13g2_stdcell_hv` and `sg13cmos5l_stdcell_hv`
* [Update] `gdsfill` `v0.1.11`, which adds dummy fill for `gf180mcu`
* [Update] `cocotb` `2.1.0`, `pyuvm` `5.0.0` (major release, check your testbenches) and `klayout-pex` `0.4.4`
* [Update] various tool and Python package version bumps
* [Changing] both IHP PDKs are installed from the single `iic-jku/IHP-Open-PDK` repository, and `$PDK_ROOT/<pdk>/COMMIT` records the same commit for both
* [Remove] the Python implementation of `gdsfill`; the Rust `gdsfill` CLI remains
* [Fix] the KLayout DRC and LVS menus of both IHP PDKs write their reports into the project's `verification` folder next to the layout
* [Fix] the start scripts warn on Apple Silicon when a reused container lacks the `OPENSSL_armcap` workaround
* [Build] new regression tests 34 (KLayout GUI run directory) and 35 (PEX bench of the open-pdks regression tests)
* [Build] `xschem` builds in a single parallel `make` again
* [Build] the `pulp-tools` image pre-fetches the sources `bender` needs, with retries

## 2026.08

* [Adding] [`gdscheck`](https://github.com/aesc-silicon/gdscheck) `v0.1.2`, a standalone Rust DRC engine for GDSII
* [Adding] FPGA place-and-route for Lattice ECP5 next to iCE40
* [Adding] `sak-gds-xor.py`, which XORs two layouts (GDS2/OASIS) with KLayout
* [Adding] `sak-open.py`, a launcher that scans a design tree and opens each design file in the matching tool
* [Adding] `sak-render.py`, which renders a layout to PNG off-screen with the PDK's own KLayout colors
* [Adding] the `unifont` package
* [Adding] a complete logo asset pack in `_logo/`
* [Update] various tool and Python package version bumps
* [Changing] the browser session serves the full noVNC client from upstream `v1.7.0` instead of the `vnc_lite.html` demo page from Ubuntu's `1.3.0`
* [Changing] the branding is refreshed with the new logo
* [Changing] the desktop terminal is `xfce4-terminal` instead of `gnome-terminal`
* [Changing] double-clicking a file in Thunar (or `xdg-open`) opens the matching tool
* [Changing] `xschem` requires the Ctrl key to zoom and pan inside graph (waveform) widgets (`graph_use_ctrl_key`), set system-wide
* [Changing] the Liberty files in `libs.ref` of all packaged PDKs also ship gzipped as `.lib.gz`, which the PDK flow configurations reference and every Liberty-reading tool handles. **Deprecation notice:** the uncompressed `.lib` files are kept for the next few releases and will then be removed, so please migrate your own flows!
* [Fix] `xschem` no longer asks whether embedded Tcl scripts may be executed, which the PDK launcher symbols and `tcleval()` attributes need: `xschem_execute_scripts yes` moved to the system-wide `xschemrc`
* [Fix] `start_vnc.sh` detects rootless Podman on macOS and Windows too
* [Fix] the start scripts no longer prefix `DOCKER_REGISTRY` when `DOCKER_USER` already names a registry
* [Fix] forcing VNC mode with `-V`/`--vnc` killed the container, because that flag skips the UI auto-detection that set `DISPLAY`
* [Fix] the browser no longer serves a stale noVNC client after an image upgrade
* [Fix] the `[INFO] noVNC HTML client started` line and the `README` instructions omitted the web server port
* [Fix] `XDG_RUNTIME_DIR` is created per user as `/tmp/runtime-<uid>` with mode `0700` instead of a root-owned, world-writable shared directory
* [Fix] `PySide6` was left broken by the removal of `PySide6-Addons`
* [Fix] selecting the PDK at container start (`-e PDK=<pdk>`) now also derives `STD_CELL_LIBRARY` and `GF_PDK_OPTION`
* [Fix] `sak-pin-reorder.py` matches the `.subckt` card case-insensitively
* [Fix] the container works on SELinux hosts (Fedora, RHEL and clones), where the bind-mounted GUI sockets and designs directory were denied. The start scripts now add `--security-opt label=disable` when SELinux is enabled
* [Fix] a container that dies during startup no longer fails silently
* [Fix] `install.sh` records the chosen container engine in `$HOME/.config/iic-osic-tools/env`, which the start scripts source

## 2026.07

* [Adding] full [Podman](https://podman.io/) support across all start and install scripts: the container engine is auto-detected (`CONTAINER_ENGINE`), rootless mode adds `--userns=keep-id` and defaults the VNC webserver to port `8080`, and a `DOCKER_REGISTRY` variable qualifies the image name. No `podman-docker` alias or script edits are needed anymore.
* [Adding] `chipify` GUI/CLI wrapper for mismatch simulation, parameter sweeps, and yield analysis with `xschem`/`ngspice`.
* [Adding] `snp2le` to convert Touchstone S-parameter files into lumped-element netlists for `ngspice` and `vacask`.
* [Adding] VACASK setup for the IHP `SG13CMOS5L` PDK.
* [Adding] regression/smoke tests for analog circuit design, SPARX, KLayout PCells, TinyWhisper (`ihp-sg13g2`), and the `sak-drc.sh`/`sak-lvs.sh`/`sak-pex.sh` scripts.
* [Adding] `sak-pin-reorder.py` to reorder (X)SPICE `.subckt` pins to match an Xschem symbol.
* [Update] major rework of `sak-drc.sh`, `sak-lvs.sh`, and `sak-pex.sh`: KLayout DRC/LVS for all PDKs (`sky130A`, `gf180mcuD`, `ihp-sg13g2`, `ihp-sg13cmos5l`), new `gf180mcuD` DRC, gzipped and `.klay.gds` layout support, and robust workdir handling.
* [Update] `gdsfill` switched to the Rust implementation; `gf180mcu` PDK now installed via `ciel`.
* [Update] `yosys` and `slang-yosys-plugin` switched to the CMake build; `gmsh` now available on `arm64`.
* [Update] various tool and Python package version bumps (Magic, open_pdks, VACASK, iverilog, OpenROAD, and others).
* [Fix] `surfer` crash (`GLXBadFBConfig` panic) and blank window on macOS in X11 mode (XQuartz): a wrapper now forces the EGL rendering path and disables MIT-SHM presentation on TCP X connections; obsolete `surfer` alias removed.
* [Fix] broken `ngspice` mixed-signal (VHDL co-simulation) support (issue #287).
* [Fix] stale Xauth file in the VM; `libman` library loading (`capnp` libs and RPATH); moved IHP stdcell `xschem` symbols.
* [Fix] IHP `sg13g2_io` SPICE netlist name for `sg13g2tovc` (provide a `sg13g2_io.spi` compatibility symlink).
* [Fix] `xschem` parallel build race in the Makefile and headless `tcleval` focus call.
* [Fix] KLayout pcell activation for `sky130A`/`gf180mcuD` when the container `PDK` variable would otherwise fail (fall back to the generic `gdsfactory` PDK); set `GF_PDK_OPTION` for `gf180mcuC`/`gf180mcuD` to suppress the ambiguous-PDK warning.
* [Remove] the dedicated `gdsfactory` virtual environments for sky130/gf180mcu: both pcell libraries are now patched at PDK-install time to run on the current system `gdsfactory` (issue #162).
* [Build] significant image size reductions: slim the runtime LLVM, strip static libraries from `xyce`/`palace`/`openroad`, remove the unused `PySide6-Addons` (QtWebEngine/Qt3D, ~410 MB), deduplicate Python packages and the PDK copy, drop bundled test suites, remove the auto-downloaded Rust toolchain, and install only Java 17.
* [Build] use GitHub mirrors for RISC-V submodule fetches; rename `tool_pip.sh` to `tool_eda.sh` and add `check_eda_tool_version.py` (also handles Cargo/Gem tools, and now prerelease versions).
* [Build] switch `buildx bake` to a DAG-based `all` target and remove the obsolete disabled `xyce-xdm` image.
* [Build] harden and speed up the regression test harness: smarter test scheduling, improved Docker test output and failure handling, and colored pass/fail output.
* [Docs] rewrite the Podman sections in `README.md`/`KNOWN_ISSUES.md` and add a macOS X11-vs-VNC performance note.

## 2026.06

* [Adding] interactive install scripts (`install.sh`, `install.bat`, `install.ps1`) that set up the prerequisites; installer logic moved to `install.ps1` and license header/disclaimer added.
* [Adding] `eda_server_bkdatadir.sh` backup script and `eda_server_rmdatadir.sh` script for managing the EDA server data directory.
* [Adding] KLayout netlist import plugin.
* [Adding] `run_palace` and `combine_snp` wrapper scripts for the `gds2palace` EM workflow.
* [Adding] `DOCKER_EXTRA_PARAMS` can now be passed in from outside the start scripts.
* [Adding] `test_ams_chip_sg13g2.sh` regression test (with option to suppress ngspice/xschem plots).
* [Update] X11 forwarding behavior; start scripts no longer abort on missing X and set the keyboard for VNC.
* [Update] various tool versions and Python package versions.
* [Fix] `gf180mcuD` access rights for KLayout macros.
* [Fix] harden startup scripts: robust container stop/remove, error checks for `docker pull`/`run`, safer permission handling, hardened `nss_wrapper` user generation, and improved X11 socket/xauth/xhost cleanup.
* [Fix] read interactive user input from `/dev/tty` (and use fd 3) instead of `stdin`.
* [Remove] `klive` from the KLayout install packages.
* [Docs] updated `KNOWN_ISSUES.md` ("Xschem Library Path"), `README.md` ("Installed PDKs"), and `TESTS.md`.

## 2026.05

* [Adding] `XKB_KEYBOARD_LAYOUT` and `XKB_KEYBOARD_VARIANT` environmental variables for `start_vnc.sh`/`start_vnc.bat` to set the keyboard layout inside the VNC session (`setxkbmap` is called in `ui_startup.sh`).
* [Update] Refactor `install_klayout.sh` to use the KLayout package manager; harmonized KLayout package list in the README.
* [Update] `sak-pex.sh` updated based on input from Tim Edwards.
* [Update] `sak-pdk` sets `KLAYOUT_PATH` only once and quotes the PDK name when sourcing `sak-pdk-script.sh`.
* [Update] VACASK commit and `sg13g2tovc` flag to fix issue #279.
* [Update] Various tool versions.
* [Fix] sky130A KLayout pcells patched to use `gf.boolean operation="-"` instead of the deprecated `"A-B"`.
* [Fix] KLayout permissions for macros (quick fix for issue #273).
* [Remove] Compact `ngspice` model generation.
* [Remove] Revert "KLayout: turn on 3x oversampling" (caused issues on some setups).
* [Build] Remove inline auto-taper patch from tool install script.

## 2026.04

* [Adding] `kepler-formal` tool for OpenROAD logic equivalence checking (LEC) support.
* [Adding] support for the IHP `SG13CMOS5L` PDK (PDK is WIP, some parts might not work correctly yet).
* [Adding] `cocotbext-ams` for mixed-signal co-simulation with `cocotb`.
* [Adding] KLayout Vector File Export plugin and CLI.
* [Adding] VACASK configuration (`.vacaskrc`) and setup for IHP SG13G2.
* [Adding] `svck` customizable SystemVerilog linter (with `verible`).
* [Adding] VNC browser access info line with auto-login URL to `start_vnc.sh` and `start_vnc.bat`.
* [Adding] `uv` Python package manager to the container image.
* [Adding] `gdsfill` Python package for dummy metal fill insertion.
* [Adding] `git-lfs` to the base container image.
* [Update] `slang-yosys-plugin` and `ghdl-yosys` plugins are moved into `/foss/tools`.
* [Update] LibreLane to 3.0.0.
* [Update] KLayout default settings: crosshair cursor, hidden empty layers, visible layer numbers, thicker DRC/LVS markers (yellow), manhattan connection mode, 3x oversampling, 10nm default grid, 4-space macro indent.
* [Update] SAK scripts (`sak-drc.sh`, `sak-pex.sh`, `sak-lvs.sh`) updated.
* [Update] gdsfactory strategy: gdsfactory 9 for `gf180mcuD`, gdsfactory 8 venv for `sky130A`.
* [Update] various tool versions.
* [Fix] KLayout netlist import for `ihp-sg13g2`: make `m=` optional and support `nf=` for MOSFET finger count.
* [Fix] AppCSXCAD GLX context failure via wrapper script (issue #254).
* [Fix] KLayout pcells for `sky130A` and `gf180mcuD` (gdsfactory version compatibility).
* [Fix] KLayout `ERROR: no PDK info found for tech` for `sky130A` and `gf180mcuD`: the pcell activation shim now falls back to the generic gdsfactory PDK on any failure (the container's ever-present `PDK` env var poisons `CONF.pdk`, so `get_active_pdk()` raises `ModuleNotFoundError`, not the `ValueError` the shim previously caught).
* [Fix] VACASK OSDI models using AVX-512 instructions (restrict to x86-64-v2).
* [Fix] non-root/rootless setup: add Podman detection and `XDG_RUNTIME_DIR` fallback in `start_x.sh`.
* [Fix] `gf180mcuD` transistor OP annotation in `xschem` symbol files.
* [Fix] prevent JSON injection in startup scripts using `jq --arg`.
* [Fix] path quoting and `PYTHONPATH`/library directory setup in profile scripts.
* [Docs] add X11 authorization failure (xauthority directory) to `KNOWN_ISSUES.md`.
* [Build] Added `build-target.sh` script to easily build individual tool targets.
* [Build] Improved version-check tools; removed `tools_lib`.
* [Build] Comprehensive hardening of install scripts: strict error handling (`set -e`), proper variable quoting, and failure checks across all tool build scripts.
* [Build] Added `SOURCES` file to every tool install, recording the tool name and commit hash for traceability.
* [Build] Added devcontainer build script and updated devcontainer image.
* [Build] Added parameter to control caching behaviour in build scripts.
* [Build] Added SPDX license headers and bumped copyright years to 2026.
* [Build] Moved compile-time-only tools from `base` to `base-dev` image.
* [Build] Tcl_Size compatibility shim for Tcl 8.6 and OpenROAD build fixes.
* [Build] OR-Tools and Boost build dependency fixes.

## 2026.02

* [Adding] `spicebind` tool for SPICE simulator bindings in digital simulators.
* [Adding] `gds2palace` and `setupEM` for EM simulation workflow (`x86_64` only for now).
* [Adding] `libjson-glib` as new dependency for `gtkwave`.
* [Update] `openvaf` with `llvm18` feature enabled.
* [Update] various tool versions (OpenEMS, OpenROAD, Palace, GHDL, xschem, and others).
* [Re-Adding] `pyopus` circuit optimization framework.
* [Remove] `ElmerFEM`.

## 2025.12

* [Adding] custom bindkeys for Magic for IHP SG13G2 PDK.
* [Adding] the `EDA_IMAGE_TAG` variable to `eda_server_conf.sh` and adds a new `-t` option to `eda_server_start.sh` and `eda_server_restart.sh` for specifying the Docker image tag.
* [Update] various tool versions.
* [Update] LLVM/Clang to version 18.
* [Fix] RC-extraction issue in `sak-pex.sh`.
* [Remove] custom build of `bottleneck`.

## 2025.11

* [Build] Split `base` image into `base` and `base-dev` so that all `*-dev` packages do not bloat the final image. This reduces the image size considerably.
* [Build] Switch IHP PDK from IHP repo and `dev` branch to IIC-owned repo so that we can merge required fixes directly.
* [Build] Files and directories copied from the `skel` into the image get repaired permissions and owner at build time.
* `openroad` and `sta` are now relatively new versions, while the older versions required by LibreLane are available as `openroad-librelane` and `sta-librelane`. A `librelane` wrapper takes care to point to the correct versions when `librelane` is used.
* Improved `sak-pdk.sh` script to dump all set vars.
* [Adding] several KLayout add-on packages for layer selection keybindings, auto-save of layouts, quick align function, quick move function, library manager, and more.
* [Adding] Python formatter `black`.
* [Adding] AWS `palace` 3D EM simulator.
* [Adding] `gmsh` 3D masher.
* [Re-adding] `pyuvm`.
* [Fix] `ngspice` co-simulation fail with VHDL.
* [Update] various tool versions.
* [Remove] various packages related to Qt5, and switch to Qt6 where possible.

## 2025.09

* Improve various aspects of the image build process (many small things), reduce Docker layers.
* Support Distrobox and Podman (check the `README.md`).
* Store IHP PDK GitHub commit hash in the image (see `KNOWN_ISSUES.md`).
* Make startup scripts more robust.
* Add an FPGA toolchain (`nextpnr` for the Lattice iCE40 series) for prototyping.
* Add several productivity improvements to `klayout`.
* Update various tool versions.
* Update DRC/LVS/PEX scripts to latest IHP versions.
* Remove `vscode`, mainly for size reasons.
* Remove (temporarily) `pyuvm`, as not compatible with `cocotb` 2.0.

## 2025.07

* Complete overhaul of image build scripts: We now use a multistage build using a local registry and individual tool images to speed up the build process.
* (Re-)adding `openems`.
* (Re-)adding `fault`.
* (Re-)adding `hdl21` and `vlsirtools`.
* Adding `librelane` (and removing `openlane`).
* Adding `kactus2`.
* Adding `najaeda`.
* Adding `verylup` (so users can install `veryl`).
* Adding `vacask`, a modern analog circuit simulator.
* Adding support for Docker Desktop on Linux in `start_x.sh`.
* Adding support of `gf180mcuD` in the `sak-drc.sh`, `sak-lvs.sh`, and `sak-pex.sh` scripts.
* Adding `charlib` for characterization of standard cells.
* Adding analog inverter example for `gf180mcuD`.
* Adding SBT for Chisel.
* Switching from `volare` to `ciel` for PDK management.
* Switching from `openvaf` to `openvaf-reloaded`.
* `librelane` is now supported for `ihp-sg3g2`.
* Update various tool versions.
* Reduce image size by removing the measurement folder from the IHP PDK, optimizing RISC-V libraries, and a few compile optimizations.
* Remove (temporarily) `klayout-pex` due to incompatibility with some dependencies.
* Remove `gf180mcuC` technology flavor to decrease image size.
* Remove (temporarily) `openram` (re-add later when PyPi package is updated).
* Remove `svase` and `morty` from the PULP tools.

## 2025.05

* **ATTENTION**: The default PDK has been switched to `ihp-sg13g2` (from `sky130A`).
* Startup scripts now feature a quiet mode when `IIC_OSIC_TOOLS_QUIET` is set.
* Bump various tool versions.
* Using local `openlane` build for bugfix and resolution of version clash.
* Enable build of `libvvp` in `iverilog`.
* Enable build of Qtbindings in `klayout`.
* Rename scripts beginning with `iic-` to `sak-` (and install alias to still allow use of `iic-`).
* [Maintenance] The important scripts from `osic-multitool` are now part of `iic-osic-tools` to make maintenance easier.
* [Maintenance] The handling of `rust` and `cargo` have been streamlined.
* Removed the contents of the `sak` folder from the image.

## 2025.03

* **ATTENTION**: The symbol configuration of the LV- and HV-NMOS has changed in the IHP PDK in this release (drain and source have been swapped). Please adapt your existing IHP schematics accordingly!
* Changed Windows `start_x.bat` to use WSL integrated WSLg audio and visual subsystem instead of a third-party X-server.
* Changed Linux `start_x.sh` to support Wayland and provide more robust parameter handling.
* Adding `mold` and `ccache` to speed up `verilator` simulations.
* Add `pygame` for IIC-RALF.
* Add `nevergrad` for optimization (e.g., in Jupyter notebooks).
* Bump various tool versions.
* Store `ORFS` git hash in image (see `KNOWN_ISSUES.md`).

## 2025.02

* Adding `spicelib` SPICE-simulator interaction from Python.
* Adding `klayout-pex` parasitic extraction tool.
* Adding a couple of useful Python packages (`numpy`, `pandas`, `plotly`, `pygmid`, `schemdraw`, `scipy`, `sympy`).
* Adapting to changed directory structure of IHP's PDK.
* Remove temporarily `hdl21` and `vlsirtools` due to incompatibility with `gdsfactory` on `pydantic`.
* Build `adms` from source, compile `xyce` models with it.
* Bump various tool versions.

## 2025.01

* Upgrade base OS to Ubuntu 24.04 LTS (from 22.04 LTS).
* Significantly reduced the Docker image size with various measures:
  * Remove the debug symbols from the RISC-V toolchain and strip the executables
  * Remove the KLayout testing folders (most users will never need them)
  * Remove dedicated build of `spike` as it is a part of the RISC-V toolchain
  * Remove the device measurements (MDM files) for the SG13G2 PDK
  * Use gzip`ed Liberty files for all PDKs
* Rename SG13G2 PDK location from `sg13g2` to `ihp-sg13g2` to be compatible to upstream.
* Fix the PSP models for `xyce`, add `adms` model compiler along the way. Enable external model support for `xyce`.
* Fix wrong symbol paths (caused upstream) of `xschem` test schematics for `gf180mcuC` and `gf180mcuD`.
* Re-add `hdl21` and `vlsirtools`.
* Adding `surfer` waveform viewer.
* Adding `lctime` CMOS cell characterization kit.
* Adding `qalculate` to have an onboard calculator.
* Adding a simple viewer for `.md` files (called `mdview`)
* Adding analog circuit design course files.
* Bump various tool versions.

## 2024.12

* Install OpenROAD twice: The required version for OpenLane2, and the latest version to be used for the OpenROAD Flow Scripts (ORFS). The `PATH` points to the OL2 version.
* Locally build `spdlog` (for OpenROAD) and `bottleneck` to fix warning in `gdsfactory` and `scikit-rf`.
* Added additional high display resolutions for VNC mode.
* Bump various tool versions.

## 2024.11

* Add useful keybindings to KLayout, set `KLAYOUT_PATH` properly.
* Bump various tool versions.

## 2024.10

* Adding support for devcontainers (for use of the image inside VSCode).
* Enable `pyosys` when building `yosys` (for use with OpenLane2).
* Adding `pytest` (for, e.g., `cocotb`).
* Add writing the users' data directory to `eda_server_start.sh`, and write the full VM name in the json file.
* Bump various tool versions.
* Get `xyce` sourcecode from Sandia homepage instead of GitHub.

## 2024.09

* Add `slang` plugin for `yosys` for direct SystemVerilog read-in.
* Add `spike` RISC-V ISA simulator.
* Add `riscv-pk` proxy kernel and boot loader.
* Add `jq` for CLI JSON processing.
* Bump various tool versions.
* Fixed `ngspice` simulation issue with `sky130A`.
* Remove a few outdated WA.
* Remove `synlig` `yosys` plugin (depreciated).

## 2024.08

* Add testsuite for image release testing (very basic at this stage).
* Add required tools for PULP-platform (`morty`, `bender`, `svase`, `sv2v`, `verible`).
* Add RISC-V GNU tool chain back in, as the PULP-platform is using it.
* Add `surelog`.
* Add `pygmid`.
* Add `xcircuit`.
* Bump various tool and PDK versions.
* Fix VHDL flow in OpenLane2.
* Simplify tool directory structure by removing the tool GitHub hashes from the directory tree (the original intention was to be able to install different tool versions in parallel, but this was never really used).
* Adapt the Docker build script to use our new ARM build server. Now we build the image in parallel on two 100+ cores `aarch64` and `amd64` machines.
* Adapt all tool build scripts to work in `/tmp`.
* Move install for as many Python packages as possible from APT to PIP (to enable newer versions).
* Remove alias for `xschem` and `magic`, instead properly install RC files in `/headless`.
* Remove `netlistsvg`, as it is requiring the large node.js package.
* Remove `hdl21` and `vlsirtools` to allow `numpy` 2.

## 2024.07

* Bump various tool versions.
* Include an example for `cace`.
* Add `pyuvm`.
* Adding BSIMCMG model for `ngspice`.
* Remove `gdstk` due to build issues.

## 2024.05

* Changing from OpenLane(1) to OpenLane2! OpenLane(1) is removed from the image. The tool versions used by OpenLane2 are now set to latest release (or if necessary the version required by OL2), instead of pinned (older) versions. This impacts the following tools:

  * Magic
  * Netgen
  * OpenROAD
  * OpenSTA
  * Yosys
  * PDK version
  * Padring
* Remove ALIGN (has only been included in `amd64` version, not in `arm64`).
* Update various tool versions.

## 2024.04

* This will be the last release using OpenLane(1). We will switch to OpenLane2 going forward.
* Remove `fault` (and `atalanta` and Swift).
* Update various tool versions.

## 2024.03

* Add `synlig` (SystemVerilog plugin for Yosys).
* Add Python packages for [IIC-RALF](https://github.com/iic-jku/IIC-RALF).
* Add simple analog (inverter) and digital (counter) design examples in `/foss/examples`.
* Add `libman` as a proposal for a design manager.
* Add `cace` and `schemdraw` packages.
* Create `KNOWN_ISSUES.md` to document issues and work to do.
* Update various tool versions.
* Remove RISC-V toolchain to reduce image size.
* Cleanup of build process to reduce image size.

## 2024.01

* Fix `PyOPUS` and `matplotlib` (and therewith `openems`. Please see the known issues for a persisting problem).
* Adding `virtualenv`.
* Adding `gf180mcuD` PDK flavor.
* Bump various tool versions.

## 2023.12

* `OpenVAF` is built from source during the image build.
* Adding `scikit-rf` and `schemdraw`.
* Update `ngspice` to support KLU (fast solver) and Verilog co-simulation.
* Update `OpenVAF` to enable MOS-FET noise simulation.
* Update `gtkwave` to the new build system.
* Update various tool versions.
* Remove `gcc-9` to reduce image size.

## 2023.10

* Setup `xschem` and `ngspice` simulation for `sg13g2`.
* Moved Docker build-related stuff into `_build` directory.
* Add GitHub `CITATION.ff` for automatic citation support.
* Adding `eqy` (equivalence checker), `sby` (formal verification), and `mcy` (mutation coverage) for `yosys`.
* Upgrade to `LLVM-15`/`Clang-15` to slim down image. Remove `GCC-10` as well.
* Update various tool versions.
* Removes various examples from `/foss/examples` folder to reduce image size.

## 2023.09

* Update various tool versions.
* Added `hdl21` and `vlsirtools`.

## 2023.08

* Update various tool versions.
* Remove PDK `sky130B` to reduce image size.
* Added `align` package (only for `amd64` and using `sky130` PDK, `arm64` postponed due to build fails).
* Added `slang` (can be used for SystemVerilog to Verilog translation).
* Fixed a few issues along the way.

## 2023.06

* Added `Qucs-S` and `PyOPUS`.
* Fix XFCE configuration (background and other settings).
* Cleanup of the startup script (container stops when subprocesses stop, redirect logs to Docker).
* Update various tool versions.
* Upgrade SWIFT to 5.8, upgrade LIBBOOST to 1.82, and remove legacy support of Ubuntu 20.04 LTS.

## 2023.05

* Improved Docker container build infrastructure (using existing variables throughout the scripts) and reduced the number of layers by copying a skeleton.
* Added environment variable `IIC_OSIC_TOOLS_VERSION` so that user scripts can check container version.
* Added `gnuplot`, `FasterCap`, `FastHenry2`, and `openEMS`.
* Allow custom container names in `eda_server` scripts.
* Add a dedicated startup script for Jupyter notebooks called `start_jupyter.bat`.
* Update various tool versions.

## 2023.04

* Fix crashes of `OpenLane` and `OpenLane2`.
* Update various tool versions.
* Specify custom DNS in server scripts (see `eda_server_conf.sh`).
* Add a dedicated startup script for Jupyter notebooks called `start_jupyter.sh`.

## 2023.03

* Add newly released `OpenLane2` flow.
* Add IHP `SG13G2` 130nm SiGe:C BiCMOS open-source PDK.
* Add `firefox` (again).
* Add `openram`.
* Add more examples into `/foss/examples`.
* Improve EDA server scripts (`eda_server_start.sh`, `eda_server_restart.sh`, `eda_server_stop.sh`).
* Update various tool versions.

## 2023.02

* Fix noiseless SKY130 resistors (`ngspice-39` plus setting a proper flag in `.spiceinit`).
* Harmonize shell script text (using [INFO] and [ERROR] like in other scripts).
* Improve the IIC-PEX script.
* Fix the `klayout` error message ".lyp not found".
* Update various tool versions.

## 2023.01

* Added packages: `fusesoc`, `jupyterlab`, `edalize`, `surf` (browser).
* Added support to run images for multiple users and implemented scripts for starting and stopping multiple instances.
* Removed packages: `firefox`
* Update base OS (Ubuntu) to 22.04 LTS.
* Update various tool versions.
* Fix screen lockup (timeout due to `light-greeter`) in VNC mode.
