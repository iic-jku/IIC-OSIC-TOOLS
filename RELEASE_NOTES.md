# IIC-OSIC-TOOLS Release Notes

This document summarizes the most important changes of the individual releases of the `IIC-OSIC-TOOLS` Docker container.

## 2027.01

* [Adding] [`netlistsvg`](https://github.com/iic-jku/netlistsvg), our fork of `nturley/netlistsvg`, which draws `yosys` JSON netlists as well as SPICE and Spectre netlists as SVG. Digital drawings no longer have missing or wrong connections with undefined, undriven or partly shared buses, flip-flops show their clock edge and the polarity of their reset and enable, and options select the top module, hide or name nets and draw submodules inside of their boxes (see `netlistsvg --help`)
* [Update] `sak-net2svg.py` replaces `sak-v2svg.sh`, which did not work without `netlistsvg` (issue #604), and draws Verilog, SystemVerilog and VHDL code, SPICE, CDL and Spectre netlists and `yosys` JSON netlists, with the module or subcircuit to draw as optional third argument. The netlist of HDL code is simplified for a clearer drawing, `-r` draws it as read, and options after `--` go to `netlistsvg`. The old name still works
* [Adding] `/tool_metadata_python.txt`, which lists the version of every Python package installed in the image, one `name==version` line per package (issue #596)
* [Adding] [`gds2openEMS`](https://github.com/VolkerMuehlhaus/gds2openEMS), without which the openEMS examples in `libs.tech/openems/workflow` of `ihp-sg13g2` stopped with `ModuleNotFoundError` (issue #596)
* [Adding] `sak-verilog2sym.py`, which writes the xschem symbol of a digital macro from its Verilog ports and checks an existing one against them: the symbol of the hardened netlist (pins bound by `sim_pinname` for `sak-pin-reorder.py`) and, with `--rtl`, the symbol that simulates the RTL in `ngspice` through `d_cosim`
* [Adding] `sak-check-pex-ports.py`, which fails an extracted netlist with a port that lost its devices (not every lost net, see `-h`) or without any circuit
* [Adding] `sak-check-analog-nets.py`, which fails a flat gate-level netlist whose analog nets (`RSZ_DONT_TOUCH_LIST` and `RSZ_DONT_TOUCH_RX` of a LibreLane configuration, or named) reach a standard cell or a gate primitive, were renamed by synthesis, are tied to a constant or left open, or enter a module it does not follow
* [Adding] `sak-ihp-info-json.py`, which writes the `doc/info.json` of an IHP Open-Silicon MPW design, with the die size, top cell, PDK commit and process read from the layout and the container instead of the placeholders of `gen_structure.py`, and refuses a layout whose seal ring is not a closed ring 32.2 um inside the die, as well as placeholder values
* [Adding] an OpenROAD-flow-scripts platform and OpenRCX rules for `ics55`: set `PLATFORM = ics55` (see `$PDK_ROOT/ics55/README.md`)
* [Adding] the PDK `nangate45`: FreePDK45 with the Nangate Open Cell Library, predictive and digital-only, with KLayout DRC and LVS, LibreLane, OpenROAD-flow-scripts and OpenRCX. Select it with `sak-pdk nangate45` (see `$PDK_ROOT/nangate45/README.md`)
* [Adding] the core of OpenROAD-flow-scripts with the platforms `nangate45` and `ics55` in `$TOOLS/openroad/orfs`. `make -f $TOOLS/openroad/orfs/flow/Makefile DESIGN_CONFIG=$PWD/config.mk` runs without a clone, a network connection or further settings (see section 3.4 of `README.md`)
* [Adding] `start_enroot.sh`, which starts the shell, X11, VNC and JupyterLab modes with [enroot](https://github.com/NVIDIA/enroot), without Docker or Podman (see README section 5.3)
* [Adding] the container variables `IIC_OSIC_TOOLS_LOCALHOST_ONLY`, which binds VNC, noVNC and JupyterLab to localhost, and `JUPYTER_TOKEN`, which protects JupyterLab
* [Adding] [`romgen`](https://github.com/iic-jku/romgen), which generates mask ROM macros for `ihp-sg13g2` and `ihp-sg13cmos5l` from a binary file, with all views for LibreLane (alpha version, not proven in silicon)
* [Adding] FPGA place-and-route for Cologne Chip GateMate and Gowin with `nextpnr-himbaechel`, and their bitstream tools `gmpack` and `gowin_pack` (issue #563)
* [Adding] solvers for `sby`: `bitwuzla` and `z3` for the engine `smtbmc`, and `rIC3` for the engines `aiger` and `btor`, which had no solver (issue #567)
* [Adding] the `cocotb` libraries `cocotbext-axi` (AXI, AXI-Lite, AXI-Stream and APB models) and `cocotb-coverage` (functional coverage and constrained random, issue #567)
* [Adding] [`davinci`](https://github.com/IHP-GmbH/davinci), a DRC engine that is much faster than KLayout on large layouts, with rule decks for `ihp-sg13g2` and `ihp-sg13cmos5l`: run `sak-drc.sh -i` or `davinci-drc-ihp` (issue #566)
* [Adding] long options for `sak-drc.sh`, `sak-lvs.sh` and `sak-pex.sh`, e.g. `--engine klayout --level precheck`, next to the single letters, which stay valid (see `--help`)
* [Adding] `sak-drc.py`, `sak-lvs.py` and `sak-pex.py`, the Python versions of `sak-drc.sh`, `sak-lvs.sh` and `sak-pex.sh`, whose `.sh` names stay and take the same options. Python programs can import them as `sak_drc`, `sak_lvs` and `sak_pex` (see README)
* [Update] `sak-drc.sh`, `sak-lvs.sh` and `sak-pex.sh` stop at a corrupt gzipped layout and at an empty `-w`, end the started tools on Ctrl-C, and no longer exit with `1` (findings) on an internal error of the DRC or LVS script. The PEX netlist header gives the start of the run in 24 h format
* [Update] KLayout LVS of `ics55` also compares the names of the ports and the multiplier `M`, and rejects a block whose rails are only connected by name (every netlist without the name of a library cell). It no longer joins different transistor stacks with common gates, which could hide a short, or stacks of different width profile
* [Update] LibreLane with `ics55` extracts parasitics with OpenRCX and runs the post-route STA and the IR drop report on them. Remove `OpenROAD.RCX`, `OpenROAD.STAPostPNR` and `OpenROAD.IRDropReport` from `substituting_steps` of an existing design to use them
* [Update] `librelane` `3.1.1` with the OpenROAD of LibreLane's own fork (`26.4.post6`): reworked antenna repair, the maximum clock frequency as a metric and a configurable detailed routing seed (`DRT_SEED`)
* [Update] `pyopus` `0.17.2` with GUI and measurement fixes, command line control of tabs and tasks in the GUI (`pyog`), and parallel runs under a user ID without a passwd entry
* [Update] `TR-1um`: upstream moved the ngspice models from `libs.tech/spice/models` to `libs.tech/ngspice/models`, so adapt `.include` lines with the old path. The PDK now has a `.spiceinit`, which `sak-pdk TR-1um` selects, and its `xschemrc` writes netlists to `simulation/` next to the schematic
* [Update] `sak-drc.sh -R` leaves out the recommended rules (advisory, such as `Pad.fR` and `Pad.d1R`) that the KLayout and DaVinci decks of `ihp-sg13g2` and `ihp-sg13cmos5l` check at `-l macro` and `-l regular`. Magic still checks its own (`Pad.aR` and `Pad.bR`)
* [Update] `ics55`: the Verilog primitives of the SVT, HVT and LVT cells have different names, so one simulation can use cells of several threshold voltages
* [Update] KLayout DRC of `ics55` runs its rules in parallel processes in `sak-drc.sh` (`-j`), LibreLane and OpenROAD-flow-scripts (a small block took 92 s with 8 processes instead of 429 s)
* [Update] `kpex` `0.17.0` (was `0.15.0`) runs field solvers on layouts (`kpex extract --field-solver`), writes netlists again from saved results (`--from-result`), imports Gerber fabrication data and speeds up 2.5D extraction on large layouts (`--jobs`)
* [Update] `kpex` corrects the resistance of bends and contact pads and resolves the resistance between adjacent contacts, so extracted resistances can change
* [Update] `kpex-plugin-palace` `0.5.1` and `kpex-plugin-kqcircuits` `0.5.0` provide field solvers for `kpex extract --field-solver`, and `kpex-plugin-gmsh` `0.4.1` meshes circuit boards inside grounded enclosures
* [Update] `ihp-sg13cmos5l` from the `dev` branch of IHP-Open-PDK: the main, maximal, antenna and density decks of the KLayout DRC run about twice as fast on a filled chip
* [Update] `vacask -n <n>` also loads the devices in parallel, not only evaluates them (default one thread), and `vacask` saves accounting statistics with the results (`save stat(<name>)`)
* [Update] `door`: the Library Manager renames cells and views, edits categories and copies cells with a wizard, and its functions are also available in the Command Line
* [Update] various tool and Python package version bumps
* [Changing] the image no longer ships the static libraries of `surelog`, `kepler-formal`, `ghdl` (`libghdl.a`) and the OpenROAD of LibreLane, nor the gnucap model tests of `ihp-sg13g2`, which makes the download smaller
* [Changing] `kpex` replaces `--gds` with `--layout`. The old option still works with a warning
* [Changing] `kpex` writes a separate 2.5D port for each pin label, including the `sky130A` well pins `VNB` and `VPB`, and orders ports by the matched schematic pins with `--schematic`. Check positional subcircuit calls
* [Changing] Regenerate saved `kpex` 2.5D results and prepared PEX inputs. Inputs prepared with `--schematic` now include the schematic itself
* [Changing] KLayout DRC of both IHP PDKs reports errors it missed before, so a layout that passed can now fail (as far as the PDK has the rule): the space between two wide lines (`M1.e`, `M1.f`, `Mn.e`, `Mn.f`, `TM2.bR`), TopVia1 and TopVia2 cuts outside their metal (`TV1.c`, `TV1.d`, `TV2.c`, `TV2.d`) and enclosures of zero (`Pas.c`, `MIM.c`, `Padb.c`, `Padc.c`, `Sdiod.b`, `Sdiod.c`)
* [Changing] `vacask` rejects `.osdi` files with an OSDI version other than 0.5. Compile the Verilog-A sources again with the `openvaf` of this image
* [Changing] In a container with a CPU quota (`docker run --cpus`), a login shell sets `OMP_NUM_THREADS` and `OPENBLAS_NUM_THREADS` to that quota unless they are given. NumPy started a thread per visible CPU, which made it up to 100 times slower on a machine with many CPUs (issue #604)
* [Changing] `PYTHONPYCACHEPREFIX` is no longer set, so Python uses the bytecode installed in the image, now also for the PDKs and the SAK scripts, and the first import in a new container is 2 to 4 times faster. Python now writes `__pycache__` next to your own modules, set `PYTHONPYCACHEPREFIX=/tmp/pycache` to get the old behaviour (issue #604)
* [Remove] `fault` (`fault-dft`), the design-for-testing (DFT) tool, which has reached end of life
* [Fix] `gds3d.sh` finds the `sky130A` techfile of GDS3D, which was missing in the image
* [Fix] `sak-spice-model-red.py` writes model files that `ngspice` can load. It lost files with upper-case letters in the path or outside the current directory and the `.lib` line of the corner. A reduced corner of `sky130A` starts in about 1 s instead of 6 s: run `sak-spice-model-red.py -o tt.red $PDK_ROOT/sky130A/libs.tech/ngspice/sky130.lib.spice tt` and load it with `.lib tt.red tt`. A missing model file is now an error (issue #614)
* [Fix] `sak-drc.sh -f` and `sak-lvs.sh -F` refuse a pattern with a backward range (`[z-a]`) that matches the top cell, and `sak-drc.sh -f` also one with a backslash in a set. Magic then checked an empty cell, which read as clean
* [Fix] `ngspice` BSIM4 (4.5 to 4.8) applies the STI stress (`sa`, `sb`) and well-proximity mobility of a device, which the `mulu0` multiplier overwrote for every device, with or without `mulu0` (backport of the upstream fix, issue #546). This is not new in `ngspice-47`: images from `2023.03` (`ngspice-39`) to `2026.12` are affected. In `sky130A`, the drain current of devices with `sa` and `sb` above 0 changes, by 2 to 12 % at 0.265 um and full gate drive, which includes the SPICE netlist of the IO cells (`sky130_fd_io`). Devices with `sa=0 sb=0`, the default of the xschem symbols, do not change, and neither do `gf180mcuD` and the IHP PDKs
* [Fix] `ngspice` `d_cosim` no longer loses the first transition of an output bit, which happened without a message depending on the memory contents (issue #549)
* [Fix] `ngspice` `d_cosim` with Verilator passes all bits of input and output ports of 33 to 64 bits. Rebuild existing libraries with `ngspice vlnggen` (issue #550)
* [Fix] Verilator and `cocotb` with Verilator build in a container with a read-only root file system, where `ccache` stopped with `Failed to create directory`. The image now has a `ccache` directory with the compiled Verilator library, which also makes the first build in a new container several times faster (issue #614)
* [Fix] `ics55`: routing no longer stops with `DRT-0073` on the cell `XNOR4X2`, which is now excluded in LibreLane
* [Fix] `ics55`: the tech LEF has the spacing rules for vias, dense line ends and wide metal, which the vendor file lacks, so the router and the power grid respect them. The cell LEF has small obstructions beside line ends that vias on a pin came too close to. KLayout DRC of the block of test 83 is clean, it reported 411 violations before
* [Fix] `ics55`: LibreLane and `sak-drc -k` no longer check the seal-ring rules of a full chip on a block (`SR_CORNER_1`, `FRAME_R_1`), so a clean block has no violations
* [Fix] `ics55`: LibreLane estimates the wires before routing with the calibrated resistances and capacitances of the ORFS platform, no longer with the ones of the tech LEF
* [Fix] `ics55`: OpenROAD no longer counts filler and tap cells as logic, which gave a utilization of 100 % after the filler insertion. Its Verilog netlist does not list them any more
* [Fix] VNC with a `DISPLAY` other than `:1`: noVNC connects to the VNC server of its own session
* [Fix] `sak-run-summary.py` reports a LibreLane run as not finished (exit 1) when it was stopped with `--to` or `--reproducible`, or its last `--last-run` session did not reach its end, instead of as finished or as an unsupported LibreLane version (issue #558)
* [Fix] `sak-lvs.sh` without `-H` and `sak-pex.sh` keep a cell whose `device` property names a device type, such as `cap_cmomf` of `ihp-sg13cmos5l` drawn in Magic, when they flatten the layout. Before, they dissolved it into bare shapes, so LVS found no device and PEX gave only the metal coupling. The PEX netlist now has the device, but no capacitance from its plates to the substrate. Full RC (`sak-pex.sh -m 3`) of such a cell works with the Magic `8.3.720` of this image, earlier versions crash on it. A run of `sak-pex.sh` that fails in the extraction also leaves no netlist of an earlier run in the result folder
* [Fix] `sak-lvs.sh` without `-H` and `sak-pex.sh` also keep a KLayout PCell that Magic extracts as one device through a procedure of the PDK, such as `cap_cmomi` and `cap_cmomf` of `ihp-sg13cmos5l` placed in KLayout. Before, they dissolved it into bare shapes, so LVS found no device and PEX gave only the metal coupling
* [Fix] `sak-pex.sh` drops the ports of a kept device cell that no element of the cell uses, such as the substrate port Magic writes for a MoM capacitor, so such a subcircuit has no floating port
* [Fix] `sak-pex.sh -s 0` also removes the `+` lines that continue the port list of the stripped `.subckt` line
* [Fix] `sak-drc.py`, `sak-lvs.py` and `sak-pex.py` stop with exit code 3 and name the option when a letter option is unknown, lacks its value or follows the cell name, instead of running on without it
* [Fix] `openvaf` computes the derivatives of `atan2`, `hypot` and the real `%` and the Laplace filters given by roots (`laplace_zp`, `laplace_zd`, `laplace_np`) or with more zeros than poles correctly. Compile existing `.osdi` files of models that use them again
* [Fix] KLayout DRC of `ihp-sg13cmos5l` applies the rule values given with `--drc_json`
* [Fix] `ciel ls --pdk-family ihp-sg13g2` prints an empty list instead of stopping with `PermissionError`. The IHP PDKs of the image come from Git, not from `ciel` (issue #614)
* [Fix] Magic DRC of `ihp-sg13g2` no longer reports a false `illegal_type_in_npn` error on `npn13G2L` and `npn13G2V`
* [Fix] `sak-drc.py -m` reports an error on the edge of the top cell, such as a too narrow wire there, and the errors of the subcells when the top cell has no shapes of its own, where it reported the layout clean before. When Magic lists no error at first, it now checks every subcell before it reports, so a clean layout with subcells takes longer (2 to 7 times as long for those among the Magic DRC targets of the chip templates and project repos, 40 s instead of 6 s for the counter macro of the `ihp-sg13g2` chip template with `-p`)
* [Fix] Commands started without a login shell (`docker exec`, a CI step, `docker run --entrypoint`) find the tools, the Python modules and the default PDK `ihp-sg13g2` (issue #596)
* [Fix] `sak-pdk` returns 0 after a successful switch, so it no longer stops a script with `set -e`. For a missing PDK or an unknown standard cell library it returns 1 and keeps the selected PDK. Switching away from `gf180mcuD` unsets `GF_PDK_OPTION` (issue #604)
* [Fix] The icons in `/usr/share/pixmaps`, such as those of `prep-ic` and `snp2le`, are readable for every user
* [Fix] Python starts in about half the time, as the import hook of KQCircuits no longer runs at every start (issue #604)
* [Fix] The container no longer stops without a message when `IIC_OSIC_TOOLS_QUIET` and `IIC_OSIC_TOOLS_DISABLE_NSSWRAPPER` are both set, as `start_enroot.sh` does with `IIC_OSIC_TOOLS_QUIET=1`
* [Fix] The image has an account (`designer`) for its default user (UID 1000), so Python programs that ask for the user name, such as `gdsfactory`, run without a login shell or the entrypoint. They stopped with `KeyError: 'getpwuid(): uid not found: 1000'` (issue #614)
* [Fix] In a container started with a command (`--skip <command>`, JupyterLab), ended background processes no longer pile up as zombies, and commands without a SIGTERM handler, such as `sleep infinity`, stop at once instead of after 10 s: the image now starts `tini` as init process. Images derived from this one should keep the entrypoint, and older images need `docker run --init` (issue #623)
* [Build] new regression tests 80 (`sak-verilog2sym.py`), 81 (`sak-check-pex-ports.py`), 82 (BSIM4 stress mobility in `ngspice`), 83 (OpenROAD-flow-scripts with `ics55`), 84 (all bits of `d_cosim` ports in `ngspice`), 85 (`sak-check-analog-nets.py`), 86 (`sak-ihp-info-json.py`), 87 (startup on a shared network), 88 (`romgen`), 89 (solvers for `sby`), 90 (`cocotbext-axi` and `cocotb-coverage`), 91 (`davinci`), 92 (Python interface of the SAK DRC, LVS and PEX commands), 93 (`opencdc`), 94 (Python package version list), 95 (`spicebind`), 96 (`cocotbext-ams`), 97 (openEMS example of `ihp-sg13g2`), 98 (environment without a login shell), 99 (access rights), 106 (`mom25d`), 107 (KLayout decks of `nangate45` and `ics55`), 108 (OpenROAD-flow-scripts with `nangate45`) and 109 (LibreLane with `nangate45`)
* [Adding] [`mom25d`](https://github.com/erdarnel/mom25d), a 2.5D method-of-moments EM solver in Python for planar circuits on layered substrates, from boards to chip passives with its fast direct solver `mom25d.skeleton`, with its example models in `/foss/tools/mom25d/Models` (copy the checkout to run them, see README section 3) and without `triangle`, which the 3D viewers and `python -m mom25d.rfpcb` need (see `KNOWN_ISSUES.md`)
* [Adding] `numba` `0.68.1`, which `mom25d` needs for its chip solver, the shielding box and the FFT solver. It holds `numpy` at 2.5 until a `numba` that supports `numpy` 2.6 is out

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
