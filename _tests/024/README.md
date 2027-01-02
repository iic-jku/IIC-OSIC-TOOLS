# Test 024: sak-drc.sh smoke/regression test

`test_sak_drc.sh` runs `sak-drc.sh` through its full input matrix:

- Magic (`-m`), KLayout (`-k`) and gdscheck (`-g`) DRC on a standard cell inverter in all supported PDKs (sky130A, gf180mcuD, ihp-sg13g2, ihp-sg13cmos5l)
- input variants: `.gds`/`.mag`/`.klay.gds` layouts, gzipped layouts, positional auto-derive (resolved against the current dir), multi-level `-w` work dirs, `-c` clean, `-f` flatglob on subcells (ignored for a `.mag` layout, repeated for more patterns), `-p` flatglob with the PDK's `read_*_gds.tcl` lists (a pattern of them that matches the top cell is left out, sky130A has none), `-d` debug
- engine selection: `-b`, last-flag-wins, `-b` fallback to Magic for a `.mag` layout
- gdscheck suites: the `-l` mapping (including `precheck` running `core` on gf180mcuD, which has no precheck suite), `-s` overrides, `-D` rule decks instead of a suite, and a violation the PDK waives, which must not fail the run
- all three `-l` DRC levels (`precheck`/`macro`/`regular`) incl. asserting which per-level reports are (not) produced
- `--extra-rules` on both ihp PDKs: a Metal1 box of 0.06 um2, written at runtime, passes `macro` with a message that names the option, and fails `M1.d` of the extra rules with it. The inverter stays clean
- `-R`: the ihp KLayout reports name the recommended rules (names ending in `R`, e.g. `Pad.fR_M1` of the main deck and `Pad.d1R` of the extra rules) at `macro` and in the main and extra-rules parts of `regular` without `-R`, and none with it, while every other rule name stays. A pad cell that fails only recommended rules fails KLayout without `-R` and passes with it, passes gdscheck, and fails Magic also with `-R`, whose full style checks `Pad.aR` and `Pad.bR`. gdscheck keeps its `main` suite and sky130A takes the switch, since neither runs recommended rules.
- the KLayout process limit `-j`: `-j 1` runs the four ihp `regular` parts one after another and each part writes its own report, `-j 8` splits the ihp rule deck into one process per rule table, and the gf180mcuD and sky130A verdicts stay the same under `-j 1`. For gdscheck, `-j` sets the thread count, without `-j` it gets one thread per CPU.
- a layout with known errors that Magic (also with `-f` on its subcell), KLayout and gdscheck must fail, so a check that silently does not run is caught. Magic must also report a too narrow wire on the cell edge and the errors of the only instance of a top cell without shapes. On `ihp-sg13cmos5l` a 40 um TopMetal1 plate in such an instance must fail `Slt.c`, and the same plate under `Passiv` and `dfpad`, a bond pad, must pass (IHP-GmbH/IHP-Open-PDK#1465), both written at run time. The `-f` runs also check that Magic flattened the subcell, that a `[...]` set in the pattern reaches Magic as a glob, and that an escaped `*` stays literal. A repeated `-f` must apply each pattern, whichever comes first, and the IO pad `IOPadVss` of both IHP PDKs, cut from the PDK's IO GDS at run time, must fail Magic DRC read hierarchically and pass with `-p`.
- guard checks: every invalid combination (unknown layout format, unknown DRC level, gdscheck suite or deck, `-s` together with `-D`, invalid `-j` value, `.mag` for KLayout or gdscheck, GDS top cell name mismatch, an `-f` pattern that matches the top cell (also of a gzipped GDS, also as the first or second of two `-f`), holds a negated set `[!...]` or is `none`, which Magic reads as clearing the patterns before it, missing files, unset PDK variables, unsupported PDK, missing tools, gdscheck 0.1, an incomplete gdscheck run, a PDK gdscheck has no rules for) must exit with its documented error code. The last three use a stand-in `gdscheck` script, since a real run on a small cell cannot provoke them and gdscheck has rules for every PDK of this test.
- long options: every one gives the same flags and values as its letter, also as `--name=value` and mixed with letters, and an unknown or abbreviated one, a missing value, one behind the cell name or an unknown `--engine` exits with 3. So does an unknown letter, a letter without its value or one behind the cell name, and the message (and the `--json` error object) names it. `--engine`, which has no letter of its own, selects the same engine as the engine letters

Set `SAK_DRC=<path>` to test a not-yet-installed version of the script.

The test reports only its verdict on the console; the per-case `[PASS]`/`[FAIL]` results and the full command output go into the log. Set `SAK_TEST_VERBOSE=1` to get every case on the console while debugging a regression.

## Test data

The data files are the same standard cell inverters as in test 023, extracted from the standard cell libraries of the installed PDKs (`libs.ref/<stdcell-lib>/gds`) with KLayout:

- `<cell>.gds`: the inverter cell extracted from the library GDS
- `<cell>.mag` (ihp-sg13g2): magic-native view written by magic from the GDS
- `<cell>_wrongtop.gds` (ihp-sg13g2): top cell renamed so it does not match the file name, triggers the top cell guard
- `<cell>.klay.gds` (ihp-sg13g2): the inverter saved by KLayout with library context (the `.klay.klib` file is KLayout's library reference belonging to it). The file carries an extra `$$$CONTEXT_INFO$$$` top cell that the GDS top cell guard must tolerate, and the `.klay` marker in the file name is stripped when deriving the cell name. Magic logs a harmless unknown-layer complaint for the context cell and reads on.

More cells are not inverters but generated with KLayout:

- `drc_errors.gds` (ihp-sg13g2): top cell `drc_errors` with two Metal2 boxes 0.10 um apart twice (two `M2.b` violations, the rule asks for 0.21 um), plus an instance of the subcell `drc_errors_sub` that holds the same two pairs. Magic, KLayout and gdscheck must all report them. Before the guard, `-f '*'` made Magic flatten the top cell away and report this layout clean.
- `drc_edge.gds` (ihp-sg13g2): a Metal1 wire 0.1 um wide and 5 um long and nothing else (`M1.a` asks for 0.16 um). Magic puts the marker beside the wire, so outside the cell, and lists it only because `sak-drc.sh` grows the box of its check beyond the cell. KLayout must report it too.
- `drc_errors_inst.gds` (ihp-sg13g2): top cell `drc_errors_inst` with one instance of `drc_errors_sub` of `drc_errors.gds` and no shapes of its own. Magic lists the two `M2.b` errors only after `drc catchup` has checked the subcell, which `sak-drc.sh` runs when the first list is empty and the top cell has subcells. KLayout must report them too.
- `sky130_pin_without_drawing.gds` (sky130A): a met1 box and next to it a met1.pin box (68/16) without met1 drawing below. The sky130 pin check flags the pin and exits with status 2, which `sak-drc.sh` must report as a finding (exit 1), not as a failed run (exit 7).
- `sg13g2_waived_via.gds` (ihp-sg13g2): a Via1 whose Metal1 endcap is 0.01 um, which violates `V1.c1` and nothing else, inside a cell named `RM_IHPSG13_waived_via`. gdscheck's ihp-sg13g2 PDK waives `V1.c1` in cells named `RM_IHPSG13_*` (the IHP SRAM macros), so the violation is reported as waived and the run passes.
- `pdk_flatglob.gds` (ihp-sg13g2): top cell `pdk_flatglob` with a clean Metal2 box and an instance of `RSC_pdk_flatglob_sub`, which holds the two `M2.b` pairs of `drc_errors.gds`. Its name matches `RSC_*` of the PDK's `read_sram_gds.tcl`, so `-p` flattens it, and the errors must be reported with and without `-p`.
- `RSC_pdk_top.gds` (ihp-sg13g2): the two pairs in the top cell `RSC_pdk_top`, whose name matches `RSC_*`. `-p` must leave that pattern out with a warning and report the errors.
- `pad_recommended.gds` (ihp-sg13g2, ihp-sg13cmos5l): two 20 um pad openings (`Passiv` 9/0 and `dfpad` 41/0) 5 um apart on one TopMetal2 box (126/0 TopMetal1 on ihp-sg13cmos5l, which has no TopMetal2), written with KLayout. It fails only recommended rules: 8 `Pad.fR_TM2` (`Pad.fR_TM1`) of the main deck, and `Pad.aR` and `Pad.bR` of the extra rules and of Magic.
- `no_comp.gds` (gf180mcuD): two Metal1 boxes at opposite corners of a 100 um square and no COMP. The dummy COMP rule `DCF.1a` is chip fill, so `precheck` and `macro` must pass this block and `regular` must report the rule.

## Expected-dirty baselines

- **ihp-sg13g2 / ihp-sg13cmos5l `IOPadVss` `-m` without `-p`**: Magic reports false "can't abut" and "can't overlap" errors in the IO pad read hierarchically, which the PDK's `read_io_gds.tcl` clears with `-p`
Some runs are pinned to exit 1 on purpose. A standard cell in isolation violates rules that are only satisfied at row or chip level, and these cases prove that the violation detection and reporting work:

- **sky130A `-m`, `-g` (`core` and `main` suites)**: magic and gdscheck flag the missing-tap rules (`nwell.4`, `LU.2`, `LU.3`) because taps sit in separate tap cells. gdscheck's `precheck` suite (FEOL and BEOL, as the KLayout `precheck` level) leaves them out
- **gf180mcuD `-k` (all levels)**: the isolated 5V cell violates the dualgate rules `DF.13_MV`/`DF.14_MV`, which are satisfied only by row composition
- **gf180mcuD `-g` (`core` and `main` suites, `-D comp`)**: the same dualgate rules as for KLayout
- **gf180mcuD `no_comp` `-k -l regular`**: the chip-level density and dummy COMP rules fail on a block without COMP, while `precheck` and `macro` skip them and are clean
- **sky130A `sky130_pin_without_drawing` `-k`**: the pin check flags the pin shape without drawing below it. The deck exits non-zero when it finds something, so this case also proves that such a status is not mistaken for a crashed deck
- **ihp-sg13g2 / ihp-sg13cmos5l `-k -l regular`**: the chip-level density/fill rules (`M*.j`, `TM*.c`, `GFil.g`, `AFil.g`) fail on a single cell, while `precheck` and `macro` skip density and are clean
- **ihp-sg13g2 / ihp-sg13cmos5l `-g -l precheck`, `-g -l regular`, `-g -s density`**: the same density/fill rules. Unlike the KLayout `precheck` level, gdscheck's `precheck` suite includes them, so only `macro` (`core`) is clean
- **ihp-sg13g2 / ihp-sg13cmos5l `pad_recommended` `-k` without `-R`, ihp-sg13g2 `pad_recommended` `-m -R`**: the recommended pad rules, which `-R` leaves out of KLayout and DaVinci but not of Magic
- **ihp-sg13g2 `-g -D activ,gatpoly`**: `AFil.g` and `GFil.g`, because the `activ` and `gatpoly` decks carry their own fill and density rules

If a PDK or tool update changes one of these verdicts, the test flags it so the baseline can be reviewed (and relaxed or tightened deliberately).
