---
name: run-regression-tests
description: Use when asked to run the regression tests on an image tag (latest, next, nightly, a registry build), to debug failing tests of such a run on amd64 or arm64, to check that a newly built image contains a change, or to look into slow or noisy tests.
---

# Run and Debug the Regression Tests

## Overview

`_tests/run_integration_tests.sh` runs on the host. It starts one container of the given image, mounts the current directory at `/foss/designs` and runs every `test*.sh` below it in parallel. Engine choice, output location and scheduling are in `_tests/TESTS.md`. A full run takes over an hour.

## 1. Pick the image and the host

```bash
cd _tests
./run_integration_tests.sh hpretl/iic-osic-tools:latest
IIC_TEST_NO_PULL=1 ./run_integration_tests.sh <registry>/iic-osic-tools:<tag>   # a locally built image
```

- Without `IIC_TEST_NO_PULL=1` the runner pulls the tag first, which replaces a local build of the same name.
- Before judging a result, confirm the image is the one meant: `/foss/pdks/<pdk>/COMMIT`, `/foss/tools/<tool>/SOURCES`, `$IIC_OSIC_TOOLS_VERSION`. A tag such as `nightly` or `next` may have moved since the run started.
- Run on both architectures when a failure could be platform-specific. The maintainers keep an amd64 and an arm64 test host for this. Ask which ones to use, and do not start runs on a shared host without being asked. A failure on one architecture only, with the same image, points to the platform or to a transient error.
- The run dir is `/tmp/iic-osic-tools-tests/<run-id>` on the host that ran it (`IIC_TEST_RUNDIR` overrides it). On a remote host, read the logs there over `ssh`.

## 2. Run one test

A single test is a standalone bash script. In a container of the image with the repo mounted at `/foss/designs`:

```bash
bash _tests/005/test_ngspice_pdks.sh
DEBUG=1 bash _tests/024/test_sak_drc.sh
```

- Use a fresh `docker run ... -s <script>` or `podman run` of the image. A long-running interactive container may hold an older image or hand edits, and some tests fail with a plain `docker exec` into it.
- To test a changed SAK script without a build, put the worktree's copy first in `PATH` (or use the test's own override, e.g. `SAK_DRC=<path>`).
- A test from a `next_release` worktree run on an older image fails the checks of every fix merged since that image. Compare `/foss/tools/sak/*` with the worktree before blaming the change under test.

## 3. Read the result

- The runner prints only failures on a terminal, each with its log under `logs/` and its last `[ERROR]` lines. `joblog.tsv` has the runtime and exit status of every test.
- Logs and work dirs of passing tests are deleted (`IIC_TEST_KEEP_PASSED=1` keeps them).
- Many tests clone another repo at run time and run its regression, so the failure may be in that repo:

  | Tests | Repo |
  |---|---|
  | 023, 025, 026, 031, 035, 047, 048 | `iic-jku/open-pdks-regression-tests` (`KNOWN_FAILS`, an `UNEXPECTED PASS` means an upstream fix) |
  | 020 / 032 | `iic-jku/ihp-sg13g2-ams-chip-template` / `iic-jku/ihp-sg13cmos5l-ams-chip-template` |
  | 021 | `iic-jku/analog-circuit-design` |
  | 022 | `iic-jku/SG13CMOS_SPARX` |
  | 028 | `iic-jku/TinyWhisper` |
  | 049 | `iic-jku/vlsi-design` |
  | 009 | `pulp-platform/croc` |

  Check the test script for the branch it clones. A fix in such a repo is a PR there. It reaches the next run without a change here, and nothing in this repo should be bent to pass a test whose expectation is stale.
- Some tests pin inventories or counts (PCell counts of test 027, cell lists of test 038). An upstream addition makes them fail on purpose: review the change, then update the expectation.

## 4. Check a newly built image for a change

When the maintainer reports a new `next` or registry build with a change in it:

- Pull it and confirm it is the expected build (step 1).
- Check the change in the image itself: the file, the patch, the removed workaround, the new version.
- Run the tests that guard the change, not only the full suite.
- Report what was checked, on which architecture, and what was not.

## 5. Slow or noisy tests

- Find long runners in `joblog.tsv` and keep `_tests/runtimes.tsv` up to date with the amd64 nightly. The runner orders the tests and balances the shards with it. A long runner that starts late sets the wall clock of the whole run.
- A hang is a bug: run the test alone with `DEBUG=1`, time its steps, and fix the hang in the test or in the repo it clones.
- Tests print extra output only with `DEBUG=1` and write only below their run dir. A test that writes elsewhere (home directory, the mounted source tree) is a bug.
- Delete old run dirs by hand, and never commit an `_run_tests_<id>.sh` left by an aborted run.

## Common Mistakes

| Mistake | Reality |
|---|---|
| Testing a local build without `IIC_TEST_NO_PULL=1` | The pull replaces it with the registry image of the same tag |
| Blaming the change for failures of fixes merged after the image | Compare the image's scripts with the worktree |
| Changing this repo for a failure in a cloned test repo | Fix it in that repo |
| Calling a test fixed after a run in an older image | Only the image that contains the change counts |
| One architecture only for a platform-dependent failure | Run both and compare |
