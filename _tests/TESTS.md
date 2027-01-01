# Regression tests

## Container engine

`run_integration_tests.sh` runs on Podman as well as Docker and picks the engine
itself: Podman first when both are installed, since a test run needs no daemon
and is happy rootless. Override the choice with `CONTAINER_ENGINE`:

```bash
CONTAINER_ENGINE=docker ./run_integration_tests.sh hpretl/iic-osic-tools:latest
```

Under *rootless* Podman on Linux the runner adds `--userns=keep-id` by itself,
so the bind-mounted source tree and the run dir stay writable for the container
user (same reasoning as [Section 5.1 of the README](../README.md#51-podman)). On
macOS the podman machine already maps the host user, so nothing is added there.

## Test output

Logs, work dirs and cloned repositories of a full run add up to several GB, so they are *not* written into this source tree (which is bind-mounted into the container) but into `/tmp/iic-osic-tools-tests/<run-id>`. `run_integration_tests.sh` prints the exact location at the start of the run.

Each test logs to `logs/<NNN>_<test>.log` in the run dir and writes its work files below `<NNN>/`. When a test passes, both are deleted right away, so after the run the run dir holds the joblog (`joblog.tsv`, runtime and exit status of every test) and the logs and work dirs of the failed tests only. Set `IIC_TEST_KEEP_PASSED=1` to keep the data of the passing tests as well. The run dir itself stays for post-mortem analysis, so remove old run dirs manually when you no longer need them.

## Progress display

On a terminal the runner shows one live status line instead of the output of every test: a progress bar, finished and failed counts, the elapsed time and the tests still running. A failing test is printed above that line as soon as it finishes, with the path to its log and its last `[ERROR]` lines. The container's own output (the summary at the end, parallel messages) goes to `runner.log` in the run dir and is printed when the run is done. Ctrl-C stops the container.

Redirected output (a file, a pipe, CI) keeps the plain output of every test, and `IIC_TEST_PROGRESS=0` selects that on a terminal too.

Set `IIC_TEST_RUNDIR=<path>` to collect the output somewhere else, for example on a larger volume:

```bash
IIC_TEST_RUNDIR=/mnt/scratch/osic-tests ./run_integration_tests.sh hpretl/iic-osic-tools:latest
```

## Scheduling

All tests run concurrently in a GNU parallel pool (one job per core). Since parallel starts the jobs in input order, the wall clock of a run is set by the longest test that starts last, so `run_integration_tests.sh` starts the longest test first. The runtimes are in `runtimes.tsv`, a test without a row counts 60 s. A stale row only costs wall clock, it never breaks a run. The runner prints the runtime of every test over 60 s at the end, use the amd64 nightly to update the table.

The third column of `runtimes.tsv` splits a long test into several jobs. Each job gets `IIC_TEST_PART=<i>of<n>`, runs its share of the cells and has its own log (`<NNN>_<test>+<i>of<n>.log`) and run dir (`<NNN>_<i>of<n>/`). Without `IIC_TEST_PART`, such a test runs all cells. The tests 026, 031, 047 and 048 support it.

`IIC_TEST_SHARD=<i>/<n>` runs only the i-th of n shards of the suite, so one run can be split over several machines:

```bash
IIC_TEST_SHARD=1/2 ./run_integration_tests.sh hpretl/iic-osic-tools:latest   # on the first machine
IIC_TEST_SHARD=2/2 ./run_integration_tests.sh hpretl/iic-osic-tools:latest   # on the second machine
```

Each test goes, longest first, to the shard with the least work so far, so every test is in exactly one shard, also a new one without a row in `runtimes.tsv`. `IIC_TEST_LIST=1` prints the jobs of a shard without running them. The nightly uses two shards per architecture.

Test 021 additionally runs its own (small) inner pool of simulation jobs; use `ACD_JOBS=<n>` to change its size.

## Checks without an image

`check_repo.sh` runs on the host in a few seconds: the container commands of the start scripts, shellcheck, and the numbers of the tests. The workflow `repository-checks.yaml` runs it on every pull request.

## Test list

A number that is missing here belonged to a removed test and is not used again.

| Test No. | Description                                                                                                                     |
| -------- | ------------------------------------------------------------------------------------------------------------------------------- |
| 001      | LibreLane with sky130A                                                                                                          |
| 003      | Import of Python packages (and the `gdsfill` CLI, which is no longer a Python package), and `ciel ls` for the IHP PDKs |
| 004      | LibreLane with gf180mcuD                                                                                                        |
| 005      | ngspice with `ihp-sg13g2`, `sky130A` and `gf180mcuD`: one or more currents, voltages or capacitances per netlist within 1 % of their reference |
| 007      | LibreLane with sky130A and VHDL                                                                                                 |
| 008      | PULP flow                                                                                                                       |
| 009      | RISC-V toolchain                                                                                                                |
| 010      | OpenROAD flow scripts (clone) with SG13G2                                                                                          |
| 015      | Chisel with a simple example ALU                                                                                                |
| 016      | VACASK with a Gilbert cell and a Miller OTA (operating point, DC, AC, noise, transient and harmonic balance, the operating points checked by value) |
| 017      | Veryl                                                                                                                           |
| 018      | LibreLane with ihp-sg13g2                                                                                                       |
| 019      | LibreLane with ihp-sg13cmos5l                                                                                                   |
| 020      | [AMS chip template](https://github.com/iic-jku/ihp-sg13g2-ams-chip-template) with ihp-sg13g2                                    |
| 021      | [analog circuit design](https://github.com/iic-jku/analog-circuit-design) xschem/ngspice simulation testbenches with ihp-sg13cmos5l |
| 022      | [SPARX](https://github.com/iic-jku/SG13CMOS_SPARX) six-port receiver with ihp-sg13g2                                            |
| 023      | Smoke/regression test of sak-lvs.sh (all PDKs, Magic+Netgen and KLayout)                                                        |
| 024      | Smoke/regression test of sak-drc.sh (all PDKs, Magic, KLayout and gdscheck)                                                     |
| 025      | Smoke/regression test of sak-pex.sh (all PDKs and PEX modes, Magic and kpex 2.5D)                                               |
| 026      | [open-pdks regression tests](https://github.com/iic-jku/open-pdks-regression-tests) (DRC, LVS, PEX) with ihp-sg13g2             |
| 027      | KLayout PCells smoke/regression test (instantiate all PCells of all PDKs, flag empty cells and errors)                          |
| 028      | [TinyWhisper](https://github.com/iic-jku/TinyWhisper) multi-mode short-wave transmitter with ihp-sg13g2                         |
| 029      | cap_cmomi MoM capacitor with ihp-sg13cmos5l (ngspice OSDI and VACASK model conversion)                                          |
| 030      | xdg-mime defaults (every design file type resolves to its intended application, and covers all of sak-open.py)                  |
| 031      | [open-pdks regression tests](https://github.com/iic-jku/open-pdks-regression-tests) (DRC, LVS, PEX) with ihp-sg13cmos5l         |
| 032      | [AMS chip template](https://github.com/iic-jku/ihp-sg13cmos5l-ams-chip-template) with ihp-sg13cmos5l                            |
| 033      | FPGA place-and-route flows (an iCE40, ECP5, GateMate and Gowin blinky through synthesis, place-and-route and bitstream packing) |
| 034      | KLayout GUI DRC/LVS run directory patch of both IHP PDKs (resolved against the layout file, `%top_cell%` placeholder)           |
| 035      | [open-pdks regression tests](https://github.com/iic-jku/open-pdks-regression-tests) PEX bench (Magic, kpex 2.5D) with all PDKs  |
| 036      | VACASK model conversion of both IHP PDKs (corner sections and xschem symbol load, MOSCAP/MoM/svaricap/Schottky/HBT against ngspice) |
| 037      | VACASK `absdelay` (OSDI 0.5 compiler and shipped models, compiler found without `$TOOLS/bin` on `PATH`, ideal line delay)       |
| 038      | KLayout cell libraries of both IHP PDKs (standard cells, IO cells, SRAM and EZ130 8T registered for the Instance dialog)        |
| 039      | PyOPUS with ngspice (performance evaluator, cost report, threaded PySide6 plotter, GUI import)                                  |
| 040      | ngspice mixed-signal co-simulation (`d_cosim` counter with Icarus Verilog through `ivlng` and Verilator through `vlnggen`)      |
| 041      | Verilator FST tracing (`--binary --trace-fst` model build, run and dump read-back with `fst2vcd`), and a build with the `ccache` directory of the image without write access                               |
| 042      | Verilator with UVM (`--binary` hello-world `uvm_test` against `$UVM_HOME`, package with and without DPI)                        |
| 043      | `run_palace` with two MPI processes (ihp-sg13g2 inductor example meshed by gds2palace, one frequency at order 1)                |
| 044      | `USER` in a login shell started like a `docker exec`, without nss_wrapper (one line, matches `getpass.getuser()`)               |
| 045      | `buildxyceplugin` compiles a Verilog-A model into a Xyce plugin (ihp-sg13g2 `r3_cmc`, same results as the PDK's prebuilt one)   |
| 046      | KQCircuits standalone export (non-root, output paths, layout and simulation inputs, scikit-rf postprocessing)                 |
| 047      | [open-pdks regression tests](https://github.com/iic-jku/open-pdks-regression-tests) (DRC, LVS, PEX) with gf180mcuD              |
| 048      | [open-pdks regression tests](https://github.com/iic-jku/open-pdks-regression-tests) (DRC, LVS, PEX) with sky130A                |
| 049      | [VLSI design](https://github.com/iic-jku/vlsi-design) course examples (lint, simulation, synthesis, STA, DFT, LibreLane) with ihp-sg13cmos5l |
| 050      | LibreLane started without its wrapper (`python3 -m librelane`, Python API) runs an OpenROAD with `-python` support            |
| 051      | Netgen derives the MIM capacitor area of the SG13G2 setup in every run directory (wrong sizes fail, matching sizes pass)        |
| 052      | Icarus Verilog elaborates and simulates a flip-flop of the SG13G2, SG13CMOS5L and sky130 HD standard cells with `-gspecify` (timing checks with timestamp/timecheck conditions), and the digital example of the image |
| 053      | LibreLane with gf180mcuD and the 3.3V standard cells `gf180mcu_as_sc_mcu7t3v3`                                                  |
| 054      | `sak-report.py` summarizes KLayout and Magic DRC reports and rejects missing, truncated, crashed and stale ones                 |
| 055      | `sak-report.py` summarizes KLayout and Netgen LVS reports of a matching and a mismatching sky130A inverter, `sak-drc.sh` and `sak-lvs.sh` with a `.sch` schematic and a `.mag` layout, and their `--json` output for clean, violating, mismatching and missing layouts |
| 056      | `sak-gds-info.py` reports layers, bounding box, cell tree and labels of a layout and rejects missing files and ambiguous top cells |
| 057      | `sak-job.py` runs commands detached, waits for them, reads their log, cancels them with their children and flags lost jobs      |
| 058      | `sak-render.py` keeps its default output, renders a `--bbox` region and reports files, region and scale with `--json`          |
| 059      | LibreLane with ics55 (counter) with OpenRCX extraction, post-PnR STA and IR drop report, KLayout DRC with `sak-drc -k`, KLayout LVS with `sak-lvs -k` that matches the design and rejects a changed connection |
| 060      | ASAP7 BSIM-CMG models in ngspice, Xyce and VACASK against the per-fin targets of the ASAP7 paper, xschem testbenches and the VACASK example |
| 061      | KLayout LVS of the ASAP7 RVT standard cells against their CDL (known mismatches listed), a wrong fin count, and the DRC deck on INVx1 |
| 062      | LibreLane example of ASAP7 (8-bit counter at 1 GHz) with KLayout LVS of the final GDS and a negative LVS check                  |
| 063      | pygmid lookup tables of the ASAP7 RVT devices from `techsweep_asap7.py`                                                        |
| 064      | SAK commands with asap7: `sak-drc.sh` and `sak-lvs.sh` refuse Magic and run KLayout with `-k` (JSON results, a wrong fin count fails), layer names in `sak-gds-info.py` and `sak-render.py` |
| 065      | ASAP7 analog devices (FinFETs with their gate lengths, IO FinFETs, junction diodes and vertical PNP, MOS capacitors, metal and thin-film resistors, MOM capacitor): values in ngspice, Xyce and VACASK, mismatch, xschem testbench, KLayout LVS (also with body nets) and DRC of generated layouts, of every PCell and of the routed example, wire capacitance extraction, negative checks |
| 067      | gf180mcuD 3.3 V IO and SRAM: OpenROAD links and times `gf180mcu_ocd_ip_sram` and `gf180mcu_ocd_io` at the 3.3 V corners LibreLane uses |
| 068      | xezim: SystemVerilog counter with FST dump, DPI-C import from a C source, UVM test against `$UVM_HOME` (package with and without DPI), cocotb test through `xezim_runner` |
| 069      | `sak-open.py` with xschem: a second click on an open schematic, also through a symlink, switches to its tab without a dialog, the shared instance keeps answering, a click while xschem starts starts no second instance, and paths of any characters reach xschem intact |
| 070      | `sak-open.py` starts one viewer per file: a second click, also through a symlink, starts no second copy and raises the viewer's window of this host (with a stand-in `wmctrl`), `gvim` stays in the started process, "Open new copy" starts a second viewer, and a click after the viewer exited opens the file again |
| 071      | `sak-via-redundancy.py` on small SG13G2 layouts with a known number of net-opening cuts (with and without room for a second cut, a cut pair, a stub, a loop, a contact column, a dangling via, a black box joined inside, a pin shape that covers only part of its metal (one shape or two merged ones), a via on a black box without pin shapes, a ring without pins around a dangling via and a pinless cell inside a macro, parent metal on a macro or a black box outside its pins with and without touching a pin (with its place), abutting black boxes whose rails overlap outside their pins, and a cell placed more often than the landing check looks at), a sky130A `mcon`, and a sky130A and a gf180mcuD pin marked only by its label (a supply ring, a library cell's pin), a report and markers capped at 5000 cuts with the ones with room first, and its exit codes |
| 072      | `sak-current-density.py` on small SG13G2 layouts with hand-computed results: wire and via ratios and the IR drop of the resistive solve, the floor and the screen, the current split between two pads and the pad limit from the opening through the IO cell (with a neck in the pad's own metal, and with a worse neck outside the span in the same report tile), a named source beside two openings, the analog pad's `pad` and `padres` ratings (two pads each held against its own current, `padres` joined to its own pad, and IHP's own `sg13g2_IOPadAnalog`, whose single Via2 under `padres` fails first), a resistor between two pins of a black box, a budget net named by the top label of one copy of a cell placed twice, black boxes joined only by their rails (refused without `net_pins`), a black box that drops parent metal on a checked and an unchecked net (with its place), a macro's budget fed at both of its pin shapes (also with a pin shape wider than its stripe, and on gf180mcuD) and not as pads, a macro's budget that takes its current from the macro's own view (refused when stale or written for another GDS), the marker cap keeping a later net's fail, IR drop limits on the sum of the supply drop and the ground rise at each instance (failing where each net alone passes, passing where only the worst of each net would add up to a fail, with a limit for one cell, on one net, and on nets that pass at the floor or the screen and are solved for it, with a macro's current view on both rails and IR markers in the warn band and above the limit, label loads judged one net at a time with a warning, refused with an unknown key, a glob without loads, a net outside the budget, two labels of one net or a boolean limit), the IR drop over a pad's span, a black-box macro with a current view, a view kept after a rewrite with the same content and refused after a change, a macro checked on its own with one and with two states and with a black box (its unresolved nets named as not checked), a metal resistor that carries the current of its line (and a sky130A ring-shaped one around the source), the sky130A and gf180mcuD limits of a wire, a contact and the floor and a gf180mcuD diffusion as a DC path, and the exit codes |
| 073      | Yosys `checkrtl` plugin: loads by name, lists its black-box models from the yosys share directory, reports an undriven signal (also as JSON) and none in a clean design, and reports a clock domain crossing without a synchroniser and none with one |
| 074      | PyOPUS with VACASK and ihp-sg13g2: the Miller OTA demo in two corners on MPI workers (`mpi4py`), with `$DESIGNS` and the run dir in `PARALLEL_MIRRORED_STORAGE` |
| 075      | `vacask` loads the OpenMP build of OpenBLAS and runs a transient with one thread, called from `PATH`, by its own path and with an empty environment, and a harmonic balance with one thread by default and two with `-b 2`, counted from `/proc` during the run |
| 076      | EZ130 8T standard cells in `ihp-sg13g2` and `ihp-sg13cmos5l`: views present and links intact, each PDK with only the technology LEF of its own metal stack, OpenROAD reads technology LEF, cell LEF and Liberty |
| 077      | TR-1um: `sak-pdk TR-1um`, an xschem inverter testbench of the PDK symbols netlisted and simulated with ngspice, KLayout DRC and LVS of standard cells, with a failing LVS against a netlist with a wrong device width and a DRC that has to report `M1.W1` for a narrow M1 strip, and `sak-drc.sh` and `sak-lvs.sh` (Magic refused, KLayout with `-k` on a netlist and a schematic, JSON results) |
| 078      | KLayout initial technology of all PDKs: a new layout in the GUI gets the technology of the active PDK |
| 079      | `nwell.6` of the installed `sky130A_mr.drc`: the repair of `install_ciel.sh` is in place, and a real violation is reported in a plain cell and not in the excluded IO cell |
| 080      | `sak-verilog2sym.py` writes the xschem symbols of a netlist and of RTL, rejects changed symbols and unsupported ports, and the RTL symbol connects every bit to its port in `ngspice` with Icarus Verilog and Verilator |
| 081      | `sak-check-pex-ports.py` reports the ports that an extraction left unconnected and passes unused pins and ports that are open on purpose |
| 082      | ngspice BSIM4 4.5 to 4.8: the STI stress mobility (SA, SB, `ku0`) survives the `mulu0` multiplier, guards `_build/images/ngspice/patches/bsim4-mulu0-stress.patch` |
| 083      | OpenROAD flow scripts of the image with the ics55 platform of the PDK (multiply-accumulate with clock gate, latch, tie and adder cells): RTL to GDS, OpenRCX rules of all five corners, cell classes, the adder mapping of the three Vt flavours (equivalence), KLayout LVS, and KLayout DRC without a violation |
| 084      | ngspice `d_cosim` with Verilator passes every bit of input and output ports of 32, 33 and 64 bits, also with used heap memory, guards `cm-event-alloc-zero.patch` and `verilator-shim-64bit.patch` in `_build/images/ngspice/patches/` |
| 085      | `sak-check-analog-nets.py` reports an analog net that reaches a standard cell or a gate primitive (also through an `assign`, a declaration with a value or a positional pin), was renamed, is tied to a constant, is left open or enters a module of the file, skips entries that name an instance, and passes nets between pads, macros and ports |
| 086      | `sak-ihp-info-json.py` writes the die size, top cell, PDK commit and process of a chip into `info.json`, and refuses a layout without prBoundary, with shapes outside it or without a closed seal ring 32.2 um inside it, and placeholders, credentials and malformed options |
| 087      | Container entrypoint on a shared network (enroot): two VNC sessions with their own display and ports, localhost-only listeners, the JupyterLab token, commands without `--skip`, a quiet start and the error for an unwritable home |
| 088      | `romgen` builds a 64 x 8 ROM for `ihp-sg13g2` and `ihp-sg13cmos5l` with DRC, LVS, timing characterization and content check, and the content check of the finished layout rejects a changed binary file |
| 089      | `sby` proves a correct property and finds the counterexample of a wrong one, with a VCD trace, with yices, bitwuzla and z3 (engine `smtbmc`) and rIC3 (engines `aiger` and `btor`) |
| 090      | `cocotbext-axi` (AXI-Lite master and RAM) and `cocotb-coverage` (constrained random data and a cover point) in a `cocotb` test with Icarus Verilog |
| 091      | DaVinci DRC (`sak-drc.sh -i`) finds the same violated rules as KLayout for `ihp-sg13g2` and `ihp-sg13cmos5l`, passes exactly the rule groups of each `-l` level and of `-R`, the rule values and `-j` to the deck (checked with a stub deck), and refuses a wrong top cell, a broken layout, a run whose verdict line is missing or disagrees with its exit code or markers, and other PDKs |
| 092      | `sak-drc`, `sak-lvs` and `sak-pex` give the same result as `.sh` command, as `.py` command and imported into a Python program (several runs in one process, errors as `SakError`), and a run that fails to start its tool never reads as clean. Also the `--json` object, another Python first in `PATH`, closed output streams, an interrupted run and `-f` patterns that match the top cell |
| 093      | `opencdc` signs off a clock domain crossing through a two-flop synchroniser and fails the signoff of a crossing without one (rule `CDC001`, read from the JSON report) |
| 094      | `/tool_metadata_python.txt` exists, has one `name==version` line per package and equals the Python packages installed in the image |
| 095      | `spicebind`: Icarus Verilog drives an RC low-pass in ngspice, its voltage after one time constant is right and its output switches the digital block back |
| 096      | `cocotbext-ams`: the same loop of a digital block and an RC low-pass in a `cocotb` test with Icarus Verilog and ngspice |
| 097      | openEMS line example of ihp-sg13g2 with `gds2openEMS`: the FDTD run writes an S-parameter file with low loss and reflection at 10 GHz |
| 098      | Environment of a command started without a login shell (`docker exec`, a CI step): the default user has an account, tools and Python modules are found, the values preset in the image agree with the profile script, `PDK=sky130A` leaves no setting of the default PDK, the tools stay first in `PATH` if other directories were put in front (Distrobox), the thread defaults follow the CPU quota and keep given values, `PYTHONPYCACHEPREFIX` is unset by default and kept if the caller sets it, and the Python files of the PDKs and the SAK have bytecode |
| 099      | Access rights: tools, PDKs and shared data are readable for every user, and nothing outside the intended places is writable for everyone |
| 100      | `sak-pdk`: every installed PDK is selected with status 0 and its own settings, also with `set -e`, and a missing PDK or an unknown standard cell library gives status 1 and keeps the selection |
| 101      | `verible-verilog-syntax` and `surelog` accept a correct SystemVerilog module and reject one with a syntax error |
| 102      | `sak-net2svg.py` and `netlistsvg` draw schematics: of a Verilog, a SystemVerilog and a VHDL design (top module, simplified and raw netlist, large designs, options, the former name `sak-v2svg.sh`), and of `yosys`, SPICE, CDL and Spectre netlists. Transistor fingers extracted with drain and source swapped are drawn as one device. The connections are read back from the coordinates of the wires and compared with the netlist, also for undefined, undriven, shared and `inout` signals, constants at `inout` pins and wide buses. Flip-flops show their clock edge and reset polarity, long names are not cut off, and a wrong input is reported without writing a file |
| 103      | `sak-spice-model-red.py`: a reduced tt and ss corner of sky130A gives the same operating point in ngspice as the full models, a small library is reduced as expected (nested sections, repeated and conditional definitions), and an error gives status 1 without changing the output file |
| 104      | Init process of the container: `tini` runs the startup script, adopts and reaps orphaned processes, forwards SIGTERM and returns the exit status of the command |
| 105      | The GDS3D techfile that `sak/gds3d.sh` uses is in `sky130A` |
| 106      | `mom25d`: the installed package equals the pinned checkout of `/tool_metadata.yml` and `numba` is used, a microstrip with an open stub drawn in DXF, its line impedance and effective permittivity against Hammerstad-Jensen, the stub notch against a quarter wave, reciprocity and passivity, the H-matrix and FFT solvers against the dense one, the Touchstone file read by `scikit-rf` and checked by `mom25d.sparcheck`, an import of `mom25d.rfpcb`, the chip solver `mom25d.skeleton` against the dense one on a line over silicon, and, without the package `triangle`, a triangle mesh against the grid mesh, the 3D viewer, and a coplanar line with de-embedded slot ports and plane copper loss |
| 107      | The cells, signal pins, areas and outlines in the LEF, Verilog, CDL, Liberty and GDS files of the standard cells of nangate45 and ics55, and the KLayout decks of nangate45: a failing and a passing structure for every DRC rule, DRC and LVS of all cells, LVS cases with swapped ports, wrong multiplier, split rails, shorted transistor stacks and stacks of different width profile (also for the deck of ics55), no match of an empty macro with `sak-lvs.sh -W` and `-J`, and the Verilog models |
| 108      | OpenROAD flow scripts of the image with the nangate45 platform of the PDK, with the design of test 083, without a clone or download: RTL to GDS, OpenRCX extraction, adder mapping checked against the liberty, antenna repair, KLayout LVS that matches, KLayout DRC without a violation |
| 109      | LibreLane with nangate45 (counter of test 059) with OpenRCX extraction, KLayout DRC with `sak-drc -k` without a violation, KLayout LVS with `sak-lvs -k` that matches the design and rejects a changed connection |
| 110      | KLayout DRC deck of `ics55`: failing and passing structures for 128 rules of wells, implants, devices, contacts, metals and vias, in deep and in flat mode |
| 111      | Four blocks with OpenROAD-flow-scripts, for `nangate45` and the three threshold voltages of `ics55`, each with one instance of every logic cell that the platform uses (127 and 639 cells): placement and routing, no cell replaced or missing, KLayout LVS that matches, KLayout DRC without a violation |
| 112      | LibreLane chip flow of `ics55` with the IO library: pad ring, bond pads, power grid connected to the supply pads, KLayout DRC without a violation, KLayout LVS with the IO cells as black boxes that matches the design and rejects swapped pins and a wrong pin name of a pad |
| 113      | Values of the device models of `ihp-sg13g2` and `ihp-sg13cmos5l` in ngspice, Xyce and VACASK (MOS, resistors, capacitors, antenna diodes, `pnpMPA`, and MIM and HBT of `ihp-sg13g2`): one current or capacitance per device within 0.5 % of its reference, and `m=4` against four devices. The references are model results, so the test only detects a change. Known defects are listed with their value and a link |
| 114      | Palace with the EM stackup of `ihp-sg13cmos5l` and `gds2palace`: inductance (5 %) and capacitance (10 %) per length of a TopMetal1 line over Metal1 at 20 GHz against a 2D field solver. The stackup comes from the folder of `ihp-sg13g2` |
| 117      | `sak-lvs -m` and `-k` with a netlist from which xschem left out an instance without a symbol or the contents of a cell without a schematic: no result, while ignored instances, cells with pins only, black boxes and netlists from another place keep their verdict |
| 118      | `sak-lvs -k` with a netlist that calls an undefined subcircuit or a device that the KLayout deck does not know: no match, while deck devices and cells defined in included files pass |
| 119      | Digital command line tools with a small input that has a known result: sv2v, slang, svck, nvc, covered, kepler-formal and mcy |
| 120      | Layout and netlist tools, compared with values calculated by hand: irsim, cvc_rv, padring, vlog2Verilog, vlog2Spice, fasthenry and fastercap |
| 121      | SAK helpers `sak-layconv.sh`, `sak-gds-xor.py`, `sak-sch2svg.sh` and `sak-vlint.sh`, each with a good and a bad input |
| 122      | GUI programs open a window on a virtual display: door, kactus2, qucs-s, surfer and xcircuit |
| 123      | One small job for packages that test 003 only imports or does not know: pyrtl, pyverilog, edalize, schemdraw, hdl21, pyuvm, fusesoc and rggen |
