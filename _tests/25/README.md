# Test 25: sak-pex.sh smoke/regression test

`test_sak_pex.sh` runs `sak-pex.sh` with both of its engines, Magic and kpex 2.5D (`-k`), through its full input matrix:

- PEX on a standard cell inverter in all supported PDKs (sky130A, gf180mcuD, ihp-sg13g2, ihp-sg13cmos5l)
- all PEX modes: `-m 1` (C-decoupled), `-m 2` (C-coupled, default), `-m 3` (full-RC) incl. the `-t`/`-r`/`-y` extresist overrides (verified via the netlist header)
- subcircuit handling: `-s 0` (wrapper stripped, devices preserved), `-n` (subcircuit renamed), and both combined
- capacitance threshold `-c`: an explicit `-c 0.01` gives the default netlist, `-c 1000` drops every capacitor of the inverter, `-c 0.1` keeps some and only those of at least 0.1 fF, `-c 0` runs, and the value is noted in the header in `-m 2` and `-m 3`
- input variants: `.mag`/`.gds`/`.klay.gds` layouts, gzipped layouts (created at runtime), positional auto-derive (resolved against the current dir), multi-level `-w` work dirs, `-d` debug
- netlist and cleanup checks: header present, devices/parasitics present, no `.ext`/`.tmp`/temp-dir/Tcl-script leftovers, magic log written
- guard checks: every invalid combination (out-of-range or non-integer `-m`/`-s`/`-t`/`-y`, a `-c` that is no non-negative decimal number, unknown layout format, GDS top cell name mismatch, missing files, unset PDK variables, unsupported PDK, missing tools) must exit with its documented error code
- the kpex 2.5D engine (`-k`) in all four PDKs: `-m 1`, `-m 2` and `-m 3` (kpex `--mode C`, `CC` and `RC`) with the `-R` reductions, `-n` and `-s 0`, the full-RC check against a schematic (`-S`, which passes with the stdcell CDL and fails on a wrong NMOS width), the substrate tie (`-g`), `.gds.gz` and `.klay.gds` input, the run directory that only a failed run keeps, and the guards of the engine (`.mag` input, a Magic flag with `-k`, a kpex flag without it, an unknown reduction, a missing schematic, a tie net that is no port, after which kpex's netlist stays in `<cell>.pex.spice.tmp`, a tie net that is the substrate port itself, a missing cell, a PDK kpex does not know, kpex missing, `-u` without `-k`)
- a cell whose `device` property names a device type (`cap_cmomf` of ihp-sg13cmos5l in the layouts of test 23): it stays a subcircuit in every mode, and `-s 0` drops only the wrapper of the PEX cell. In `-m 3` Magic 8.3.715 and 8.3.718 crash on it (RTimothyEdwards/magic#612): `sak-pex.sh` then names the cause and the cell, and the test counts the crash as a known issue. It passes only when both netlists call the capacitor, in `invmom.mag` between the inverter output and `MINUS` with its substrate pin on the NMOS bulk, both transistors of the inverter have their bulk on source or drain and one gate net of their own, and no capacitor or resistor is negative, since the kept capacitor split the substrate net once the crash was avoided. A Magic that dies by a signal in `-m 3` while it extracts a cell that was not kept (a stand-in `magic` that kills itself) gets no magic#612 error, even after it extracted a kept cell, and leaves no netlist, also none of an earlier run. The capacitor cell as the top cell is flattened as before
- a library cell with the property `device primitive` (`npn_05p00x05p00` of gf180mcuD), which the flat mode extracts from its layers as before: it stays one call of the four-pin model
- `-s 0` on `subtie.gds`, whose port list Magic wraps onto `+` lines: the `+` lines go with the `.subckt` line. `-s 0 -n 2inv` strips the wrapper `x2inv`, which ext2spice writes for a name that does not start with a letter
- kpex `-u` (`--unmapped-devices keep`) on the sky130A photodiode, which the PDK has no model for: without `-u` the run stops and the error names `-u`, with it the netlist keeps the diode with its LVS class name in `-m 1`, `-m 2` and `-m 3` and the console warns, and on the inverter `-u` only adds itself to the header and warns about nothing
- long options: every one gives the same flags and values as its letter, also as `--name=value` and mixed with letters, and an unknown or abbreviated one, a missing value, one behind the cell name or an unknown `--engine` exits with 3. `--engine`, which has no letter of its own, selects the same engine as the engine letters

Set `SAK_PEX=<path>` to test a not-yet-installed version of the script.

The test reports only its verdict on the console; the per-case `[PASS]`/`[FAIL]` results and the full command output go into the log. Set `SAK_TEST_VERBOSE=1` to get every case on the console while debugging a regression.

## Test data

The data files are the same standard cell inverters as in tests 23/24,
extracted from the standard cell libraries of the installed PDKs
(`libs.ref/<stdcell-lib>/gds`) with KLayout:

- `<cell>.gds`: the inverter cell extracted from the library GDS
- `<cell>.mag` (ihp-sg13g2): magic-native view written by magic from the GDS
- `<cell>_wrongtop.gds` (ihp-sg13g2): top cell renamed so it does not match the file name, triggers the top cell guard
- `sky130_photodiode.gds` (sky130A): a 3 x 3 um photodiode with the pins `A` and `C`, the cell `sky130A/layout/sky130_photodiode.gds` of [open-pdks-regression-tests](https://github.com/iic-jku/open-pdks-regression-tests). kpex extracts it as `sky130_fd_pr__photodiode`, a device class its tech info maps to no model.
- `<cell>.klay.gds` (ihp-sg13g2): the inverter saved by KLayout with library context (the `.klay.klib` file is KLayout's library reference belonging to it). The file carries an extra `$$$CONTEXT_INFO$$$` top cell that the GDS top cell guard must tolerate, and the `.klay` marker in the file name is stripped when deriving the cell name. Magic logs a harmless unknown-layer complaint for the context cell and reads on.
- `mom.mag`, `momh.mag` with `mommid.mag`, `momwire.mag` and `cap_cmomf_UHRM2R.mag` (ihp-sg13cmos5l): copies of the layouts of test 23, written by its `make_mag_layouts.tcl`
- `invmom.mag` with `sg13cmos5l_inv_1.mag` (ihp-sg13cmos5l): the inverter `sg13cmos5l_inv_1` drives the same capacitor through a via stack and a 150 um Metal4 wire, written by the same script from `sg13cmos5l_inv_1.gds` for this test only
- `npnt.mag` (gf180mcuD): the library cell `npn_05p00x05p00` with its pins labelled, written by the same script

The test makes two more inputs at runtime: `subtie.gds`, nine labeled Metal1 wires (eight `a_long_wire_name_<n>` and `VSS`) written with the KLayout Python module, and `wrong_w.cdl`, an inverter schematic with a 1 um wide NMOS.

## Notes on expected behavior

- **`-s 0`**: magic's `ext2spice subcircuits top off` option is overridden while the `ext2spice lvs` hierarchical output is active, and disabling the hierarchy changes the extracted parasitics. `sak-pex.sh` therefore strips the wrapper of the PEX cell from the finished netlist instead: its `.subckt` line with the `+` lines that continue the port list, and its `.ends`. The netlist content stays identical to a `-s 1` run, including the subcircuits of the cells that the flat mode keeps for their `device` property. The test asserts the missing wrapper, the preserved devices and the kept subcircuit.
- **`-m 3` on a small cell** typically yields no R elements: the inverter nets sit below the 10 Ohm default extresist threshold. The full-RC runs therefore only assert a successful extraction and the extresist settings in the header.
- **kpex substrate port**: kpex's PEX-LVS puts the substrate on one global net (`sub!` in the IHP PDKs, `sky130_gnd` in sky130A, `SUB` in gf180mcuD), which is a port of the netlist unless a tap and a label name it otherwise. The ihp-sg13g2 inverter has its taps under `VSS` and no `sub!` port, so the tie is tested on `subtie.gds`, whose wires sort before `sub!` and `VSS`, so that kpex wraps the port list onto `+` lines with both on them. The gf180mcuD inverter has no tap, so `SUB` is tied to `VSS`. The sky130A inverter names its ground `VGND`, so the default `-g VSS` keeps `sky130_gnd` with a warning, and `-g VGND` ties it.
- **kpex `--check`**: kpex fails the full-RC run when its LVS netlist differs from the schematic in a device class or total, or in the top pins, after writing the netlist. `sak-pex.sh` then exits 1, writes no netlist and keeps kpex's run directory. In `-m 1` and `-m 2` kpex only warns, and `sak-pex.sh` repeats the warning on the console.
