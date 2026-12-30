# IIC-OSIC-TOOLS Known Issues

## Container

### Using the X11-mode on Linux with Docker Desktop

Docker Desktop passes no sockets into the container. On a Wayland desktop (Xwayland), `start_x.sh` therefore needs `socat` to forward the X11 socket to the container. On a plain X11 desktop it is not needed.
To install `socat`, here are the commands for popular distributions:

- Ubuntu/Debian (deb-based): `sudo apt-get -y install socat`
- Arch/Manjaro (pacman-based): `pacman -S socat`
- Fedora/RHEL/Rocky/Alma (rpm-based, RHEL-clones): `dnf -y install socat`
- SuSE/openSUSE (rpm-based, SuSE-clones): `zypper install socat`

### Switching to WSLg for Graphical Applications on Windows

The current variant of the `start_x.bat` for Windows uses WSLg for audio & visual output, which comes preinstalled/packaged with WSL (Windows 10 Build 19044 or Windows 11). If problems arise, update WSL according to [the Microsoft website](https://learn.microsoft.com/en-us/windows/wsl/tutorials/gui-apps).

### Issues with OpenGL on Some Environments

A few applications are using OpenGL graphics, which can lead to issues on some computing environments. A (potential) remedy is to enable software rendering by setting the following environment variable inside the container:

```bash
export LIBGL_ALWAYS_SOFTWARE=1
```

`start_x.sh` sets `LIBGL_ALWAYS_INDIRECT=1` on macOS, with Docker Desktop, and on Linux hosts without `/dev/dri`. `export LIBGL_ALWAYS_INDIRECT=0` switches indirect GLX off again, which can help as well.

### Mouse Gestures Break the Right-Button Drag in the Browser (noVNC) Session

Some browsers reserve *hold the right mouse button and move* for their own mouse gestures and consume it before the page sees it. In the browser session this silently swallows every right-button drag: the press and the release still arrive, the motion in between does not. In KLayout the visible effect is that the right-drag zoom box never appears and the context menu opens instead; the same applies to any other right-button drag in any tool.

`Vivaldi` ships this enabled; switch it off under `Settings > Mouse > Gestures` by unticking `Allow Gestures`. If left/right button combinations misbehave as well, `Rocker Gestures` on the same page does the same thing to those. Other browsers with a gesture feature (`Opera`, or a gesture extension in `Chrome`/`Firefox`) can intercept the drag in the same way; look for a "mouse gestures" option and turn it off. `Safari`, `Chrome` and `Firefox` have no such feature by default and are unaffected, as is the plain VNC mode, where no browser sits in the path.

Note that up to image `2026.07` this was partly masked by a defect in the shipped noVNC `1.3.0`: a lost button release left the button held down at the X server, which made the zoom box follow the pointer anyway. Fixing that in `2026.08` (noVNC `1.7.0`) removed the accidental workaround, so the gesture conflict now shows up plainly.

### Issues with KLayout PCell Libraries

Some pcell libraries were developed for older `gdsfactory` versions:

- Skywater `sky130A`: pcells were written against the `gdsfactory` 8.x APIs and private kfactory 0.17.x internals (`_get_default_kcl`, `_kdb_cell`, `Component.add_array`, implicit generic-PDK activation), which later `gdsfactory`/kfactory versions removed.
- Global Foundries `gf180mcuD`: pcells rely on the implicit generic-PDK activation that `gdsfactory` removed in 9.29.0.

The image addresses these automatically (issue <https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/162>): both pcell libraries are patched at PDK-install time so they work with the current system `gdsfactory` and need no dedicated virtual environment.

Two further pcell defects are patched at PDK-install time as well, and the patches are removed once they are fixed upstream:

- IHP `ihp-sg13g2`: `sealring` obtained the PDK version by running `git` inside the PDK tree, which is installed without its `.git`. It now reads the `COMMIT` file next to the PDK. `isolbox` defaulted its length and width below the minimum its own callback enforces, warning on every default instantiation.
- Global Foundries `gf180mcuD`: the `efuse` pcell came out empty, because `draw_efuse()` was called without its required `device_name` argument and looked for its GDS in `~/.klayout/pymacros`, where nothing installs it.

Regression test 27 (`_tests/27`) instantiates every pcell of every packaged PDK with its default parameters and pins the outcome, so a regression or an upstream fix is reported.

### The OpenROAD Flow Scripts (ORFS)

The ORFS require a recent version of `openroad`. Since image tag `2024.12` a recent version is installed alongside the OpenROAD version required by `librelane`. In tag `2025.10` and beyond the `openroad` and `sta` found in `PATH` are this recent version.

The core of the ORFS (the Makefile, the scripts, and links to the platforms of the PDKs `ics55` and `nangate45`) is installed in `$TOOLS/openroad/orfs`, see "OpenROAD-flow-scripts" in `README.md`. It needs neither a clone nor a network connection nor any of the settings below. The other platforms (`asap7`, `gf180`, `ihp-sg13g2`, `sky130hd`, ...) and designs of the ORFS are left out, as they take about 900 MB. To use them, clone the ORFS and set the following env vars **before** calling `make`:

```bash
export YOSYS_EXE=$TOOLS/yosys/bin/yosys
export OPENROAD_EXE=$TOOLS/openroad/bin/openroad
export OPENSTA_EXE=$TOOLS/openroad/bin/sta
```

Since the OpenROAD and ORFS version are tightly interlinked with regular interface breaks, the ORFS Git commit hash that belongs to the OpenROAD of the image is stored in `$TOOLS/openroad/ORFS_COMMIT` (regression test 10 runs against it). After cloning ORFS from GitHub use the following command to switch to that ORFS version:

```bash
git checkout $(cat $TOOLS/openroad/ORFS_COMMIT)
```

The ORFS have no platform for `ics55`, the PDK brings its own. In a clone, set `export PLATFORM_HOME=$PDK_ROOT/ics55/libs.tech/orfs` and use `PLATFORM = ics55`, see `$PDK_ROOT/ics55/README.md`. The platform `nangate45` of a clone is the original one, without LVS and without antenna rules in its LEF. `export PLATFORM_HOME=$PDK_ROOT/nangate45/libs.tech/orfs` selects the one of the image.

### Yosys Miscompiles or Rejects Some SystemVerilog

Yosys reads SystemVerilog either through its built-in frontend (`read_verilog -sv`) or through the `yosys-slang` plugin (`read_slang`). LibreLane uses the built-in frontend unless `USE_SLANG: true` is set. Synthesis of the OpenBLAU SoC found the following defects of the built-in frontend in Yosys `0.70`:

- **Silent wrong netlist:** a unary `-`, `~` or `!` in front of a size cast is parsed as part of the cast width, so `-8'(16)` is read as `(-8)'(16)`. With a constant operand the operator is dropped without any message (`-8'(16)` synthesizes to `8'd16` instead of `8'd240`). With a non-constant operand Yosys stops with `ERROR: Static cast with zero or negative size!`. RTL simulation and lint stay clean, only gate-level simulation or an equivalence check catches it. See <https://github.com/YosysHQ/yosys/issues/6249>. This affected images up to `2026.10` and is fixed since `2026.11` (Yosys `0.71`). On older images write `-(8'(x))`, `8'(-x)` or `a - 8'(x)` instead, or use `read_slang`.
- **Rejected constructs:** the built-in frontend stops with a syntax error on unpacked `localparam` arrays (e.g. ROM tables), packed 2-D `localparam`s, a package `import` inside a module, a part-select of a function call (`f(x)[3:0]`), and `return` in a function. Rewriting a design around these ended in an internal assertion in `frontends/ast/simplify.cc`. `read_slang` (LibreLane `USE_SLANG: true`) reads all of them as written, alternatively convert the sources with `sv2v` first. Yosys `0.71` (image `2026.12`) still rejects all five constructs, and the parser of Yosys `0.72` has no change for them. The assertion was not rechecked.

The `arith_tree` pass dropped the width of a narrower operand folded into a wider sum (<https://github.com/YosysHQ/yosys/pull/6130>). This affected images up to `2026.08` and is fixed since `2026.09` (Yosys `0.69`).

### Magic DRC Error Count Is Not Exact

`sak-drc.py --engine magic` reports the markers that Magic's `drc listall why` lists, and on a layout with subcells their number is not the number of errors. When the first list holds an error, the subcells are not checked, so the errors of a subcell farther than the DRC halo (150 um on the IHP PDKs) from the shapes of the top cell are left out. Even after `drc catchup` Magic can list fewer errors than it stores, 1 of 3 for a top cell with three instances of cells with one error each, and a list can also hold more markers than `drc listall count` counts errors. The verdict holds, since one listed error fails the run and an empty list makes `sak-drc.py` check every subcell first. In Magic, `drc catchup` followed by `drc listall count` gives the count per cell, and `sak-drc.py --engine klayout` reports every error KLayout finds.

### Surfer Crashing

As of image `2025.01` Surfer has been added. Surfer used to crash on various platforms due to issues with OpenGL drivers, most notably on macOS in X11 mode (`start_x.sh` with XQuartz), where it aborted with a `GLXBadFBConfig` panic.

Since image `2026.07` Surfer is started through a wrapper that forces the EGL rendering path (GLX is unusable against XQuartz) and, on TCP X connections, disables MIT-SHM presentation (SHM cannot be shared between the container and the host X server, which previously resulted in a blank window). With this wrapper, Surfer works in both VNC and X11 mode.

Note that in X11 mode Surfer is software-rendered inside the container and every frame is pushed uncompressed over the X connection, so the VNC mode feels snappier when working with Surfer. If Surfer still crashes on your platform, please file a bug report.

### Illegal Instruction (SIGILL) on Apple Silicon

On Apple Silicon the Linux VM that backs the container engine advertises the CPU
feature `SVE2` in `HWCAP2` while the base `SVE` bit in `HWCAP` stays clear, a
combination that cannot occur on real hardware, since SVE2 implies SVE. SVE
instructions then trap. The CPU probe of AWS-LC/OpenSSL trusts the SVE2 bit and
executes one (`cntb`, in `_armv8_sve_get_vl_bytes`) at library load time, so any
binary using that dispatch dies with `Illegal instruction (core dumped)`.

Which consumers trip over this changes as the bundled libraries move, so the
symptom is a better guide than any single example. Re-checked on an Apple M4 with
Podman 6.1.1 (Fedora CoreOS 41, kernel 6.12.13) against image `2026.08`:
`import siliconcompiler` dies with `Illegal instruction (core dumped)` and exit
code 132, and every `cocotb` simulation dies the same way inside the simulator
process, right after cocotb prints its `Initialized cocotb` banner. The backend
makes no difference, both the Icarus and the Verilator flow were checked: the
crash happens in the embedded Python that cocotb loads, before the simulator
itself does any work. `import cryptography` is *not* affected any more, though
it was in earlier images, so it is no longer a usable probe for this problem.
Older cocotb releases reported the crash as `Simulation failed: -4`, that is the
negative of signal 4, `SIGILL`; cocotb 2.x lets the `Illegal instruction`
message through instead.

That the mask is what matters can be confirmed directly: pinning
`OPENSSL_armcap` to any value avoids the crash, both `0` and `1` do, because the
pin replaces the runtime capability detection rather than correcting it.

The same image and library versions run fine on native `arm64` Linux, so this is
a property of the VM, not of the `arm64` image. It is not specific to Podman
either: the incoherent feature pair comes from the guest kernel on Apple's
hypervisor, so Docker Desktop can be affected in the same way, depending on the
kernel its VM ships.

Since image `2026.08` the `start_*.sh` scripts detect Apple Silicon and pass
`OPENSSL_armcap=0` into the container, which makes the probe use that mask
instead of detecting capabilities and avoids the crash. The only cost is ARM
crypto acceleration inside the container. Export `OPENSSL_armcap` yourself to
pin a different mask, or export it empty to switch the workaround off.

Container options are fixed at create time, so a container created before this
fix has to be removed (press `r` at the prompt) and re-created; a container that
is reused silently keeps its old environment and still crashes. Check from
inside the container with `printenv OPENSSL_armcap`: the workaround is in effect
when that prints `0`, and absent when it prints nothing. Starting the container
directly with `docker run` or `podman run` instead of through a `start_*.sh`
script bypasses the workaround the same way. With an older checkout, use
`DOCKER_EXTRA_PARAMS="-e OPENSSL_armcap=0" ./start_shell.sh`.

### SELinux Hosts (Fedora, RHEL and Clones)

On hosts with SELinux the container runs as `container_t`, while the bind-mounted
X11/Wayland sockets keep their host label `user_tmp_t` and the designs directory
keeps `user_home_t`. Access to both is denied: `start_x.sh` shows no window and
the container exits a few seconds after the start, and `/foss/designs` is
inaccessible in every mode. The denials show up in `sudo ausearch -m avc -ts recent`.
See <https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/352>.

Since image `2026.08` the `start_*.sh` scripts add `--security-opt label=disable`
when the host kernel has SELinux enabled, which switches off type enforcement for
that container only. Set `IIC_OSIC_TOOLS_SELINUX_LABEL` to pick a different label
option, or export it empty to switch the workaround off, see
[Section 5.1.1 of the README](README.md#511-selinux-fedora-rhel-and-clones).

Container options are fixed at create time, so a container created before this
fix has to be removed (press `r` at the prompt) and re-created. With an older
checkout, use `DOCKER_EXTRA_PARAMS="--security-opt label=disable" ./start_x.sh`.
If you relabelled the designs directory by hand, undo it with
`restorecon -R -v ~/eda/designs`.

### Podman Compatibility

The IIC-OSIC-TOOLS container can be run using Podman instead of Docker. The start scripts auto-detect the installed engine (override with `CONTAINER_ENGINE=podman`), and in rootless mode they automatically add `--userns=keep-id` and default the VNC webserver port to `8080`, see [Section 5.1 of the README](README.md#51-podman). On Fedora/RHEL also see the SELinux section above.

If you run *rootful* Podman with a non-root `CONTAINER_USER`, bind-mounts are mounted as root, which creates problems when accessing files inside the container. In this case, either switch to rootless Podman (recommended), or edit the desired start script and find/replace all occurrences of `:rw` with `:U,rw`, so Podman will chown the mounted directories to the given `UID` inside the container.

### Docker Rootless Mode

Running Docker in rootless mode with X11/Wayland forwarding (`start_x.sh`) is not fully supported. The X11 and Wayland sockets are not accessible from the container due to UID/GID mismatches in the user namespace. There is no straightforward fix for Docker rootless mode.

**Workaround:** Switch to [Podman](https://podman.io/) in rootless mode (see [Section 5.1 of the README](README.md#51-podman)). The start scripts automatically detect Podman rootless mode and add `--userns=keep-id`. On Fedora/RHEL also see the SELinux section above.

### GDS3D crashing on macOS

At least since tag `2025.12` GDS3D is crashing with an error message. Unfortunately, there is no known fix at the moment, and upstream GDS3D has seen no changes since 2024. See <https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/220> (closed without a fix).

### The setupEM 3D Field Viewer Needs Extra Packages

The image does not ship the `vtk` and `pyvista` Python packages (about 600 MB on disk). `setupEM` itself works, but `fieldViewer` and the field viewer buttons in `setupEM` and `setupThermal` stop with `ModuleNotFoundError: No module named 'pyvista'`.

**Workaround:** Install the packages into the user site of the running container:

```bash
pip3 install --user --break-system-packages pyvista pyvistaqt
```

### mom25d Runs Without triangle

The image ships `mom25d` without its optional package `triangle`, which wraps Shewchuk's Triangle: that may not be used in commercial products without its author's permission. Without it, the unstructured mesh (`Layout.mesh(kind="tri")`), the 3D viewers (`mom25d.view3d`), the leakage map (`mom25d.leakage`), the copper loss of planes around their openings (`Layout.add_aperture` in a stack with `sigma`), the de-embedding of slot ports (`Layout.add_slot_port(deembed=True)`) and the EM steps of `python -m mom25d.rfpcb`, which always meshes with `kind="tri"`, stop with `ModuleNotFoundError: No module named 'triangle'`. The default grid mesh and the chip solver `mom25d.skeleton` do not need it.

**Workaround:** Install it into the user site of the running container:

```bash
pip3 install --user --break-system-packages triangle
```

On arm64 this fails: `triangle` has no wheel for it, and pip falls back to its source release of 2020, which needs the Python headers that the image does not have.

### mom25d Compiles Its Kernels at First Use

`mom25d` compiles its `numba` kernels at the first solve in a container. A line on a chip, solved with the chip solver `mom25d.skeleton` and the dense solver, took 448 s of CPU time on a laptop the first time and 34 s once the kernels were compiled. They are kept in `~/.cache/numba` (about 10 MB) for later runs in the same container. To keep them for a new container as well, set `NUMBA_CACHE_DIR` to a folder in the designs folder before starting Python:

```bash
export NUMBA_CACHE_DIR=/foss/designs/.numba-cache
```

### numba Stops With "Illegal instruction" on an Apple M4

In a Linux VM on an Apple M4 (seen with Podman and kernel 6.12.13), the CPU can report the feature `sve2` without `sve`. `numba` code, and with it `mom25d`, then stops with `Illegal instruction`. A login shell of the image detects this and sets `NUMBA_CPU_NAME=generic`. A command started without one (`docker exec`, a CI step, `docker run --entrypoint`) needs the setting by hand.

**Workaround:** Set the variable before starting Python:

```bash
export NUMBA_CPU_NAME=generic
```

### PyOPUS Runs Over MPI

- PyOPUS copies everything in the folder a run starts from to each worker. Start it from a folder of its own: started in `/tmp` itself, the copy stops on Open MPI's files there and the run hangs. Copy a demo with `cp -r` to keep its hidden `.vacaskrc.toml`.

## Build

### The IHP PDKs Are Built from a Branch, Not from a Pinned Commit

Unlike every other component of the image, the IHP PDKs are installed from the tip of a branch: both `ihp-sg13g2` and `ihp-sg13cmos5l` come from the `dev` branch of `iic-jku/IHP-Open-PDK`, which carries the two of them side by side since SG13CMOS5L moved into that repository. This is deliberate (the PDKs move fast and the image is expected to carry their current state), but it means two rebuilds of the same commit of this repository can produce different PDK content, and that new devices can appear without any change here. The commit actually installed is recorded in `$PDK_ROOT/<pdk>/COMMIT`, the same hash for both PDKs.

That is not free, and the failure it causes is indirect. When the PDK gains a device, the corner files gain an `.include` for it, while the tools that consume the PDK are pinned and know nothing about it. VACASK's `sg13cmos5ltovc.py` converter, for example, names the model files it converts and the Verilog-A it compiles in two hardcoded lists, so a device missing there is silently skipped, yet the corner file including it is converted verbatim. Every VACASK deck pulling in that corner then fails on a missing include, even one that uses none of its devices. The metal fringe MoM capacitor `cap_cmomf`, added to both PDKs on 2026-08-11, broke the entire `ihp-sg13cmos5l` VACASK capacitor path exactly this way.

The converters of the pinned VACASK cover the MOS and MoM capacitors themselves by now. With the PDK of 2026-12-24, the steps below that complete their lists only add the Verilog-A model `vbic_1p3` to `sg13g2tovc.py`. They stay in place for the next device, as the image does not assume the two sides agree:

- `sg13cmos5ltovc.py`'s device lists are completed from the installed PDK before it runs, so a device the PDK ships but VACASK does not know about is converted and compiled anyway (a no-op once VACASK catches up). A model file the PDK no longer ships is dropped from them, unless a model file of the PDK still includes it. Without that, the converter aborts the image build on `resistors_mod_mismatch.lib`, which IHP folded into `resistors_mod.lib` (IHP-Open-PDK#1286, 2026-10-19);
- `sg13g2tovc.py`'s model file list is reconciled with the PDK in both directions before it runs: a file the PDK no longer ships is dropped, unless a model file of the PDK still includes it, and a corner file the PDK ships, or a file a corner file includes, is added if the list lacks it. Without the former, the converter aborts on the first stale entry and takes the image build with it, as it did when `sg13g2_hbt_mod_mismatch.lib` was folded into `sg13g2_hbt_mod.lib` on 2026-09-17. Without the latter, the `dio_tt_stat` section of `cornerDIO.lib` shipped unloadable from 2025-09 to 2026.09, because `sg13g2_dschottky_nbl1_stat.lib` was never converted, and the MOS capacitor (`cornerMOSCAP.lib`, in the PDK since 2026-07-22) never reached VACASK at all;
- every converted model file that sets `SWSOA` globally gets that line patched out, for both PDKs, also if the converter does not list the file. The MOS capacitor's model files carry this line and were not listed, so every `cornerMOSCAP.lib` section of `ihp-sg13cmos5l` failed with "Parameter redefinition." up to 2026.09;
- the Verilog-A models missing in `sg13g2tovc.py` are added from the installed PDK, and a subckt default written as a `.param` constant is made literal. The MoM capacitors `cap_cmomi` and `cap_cmomf` (in `ihp-sg13g2` since 2026-07-30 and 2026-08-11) were otherwise converted without their OSDI objects, so every VACASK deck instantiating either failed up to 2026.09, and `cap_cmomi`'s `feed` could not be overridden;
- after the conversion, every include in the converted model files is resolved (for both PDKs), and for `ihp-sg13cmos5l` every OSDI object the PDK's own `.spiceinit` loads is checked to exist, so an incomplete conversion fails the build instead of shipping;
- regression test 36 loads every section of every converted corner file of both PDKs in VACASK, which also catches a model line the converter mistranslates (the `stuac 40` typo in `sg13g2_svaricaphv_mod_mismatch.lib` broke all five `cornerMOShv.lib` mismatch sections of both PDKs), and compares the MOS capacitor, the MoM capacitors and the Schottky diode with ngspice;
- regression test 27 pins the pcell count of every PDK, which turns an inventory change into a failure that has to be looked at rather than a silent drift.

The counts in `_tests/27/check_pcells.py` consequently need updating whenever the PDKs legitimately gain or lose a pcell; the test reports the expected and the actual number so the change can be reviewed.

No other known build issues at the moment. However, be warned that building the image is quite involved and may take several hours depending on the host system performance and network connection. For a multi-architecture build (`amd64` + `arm64`) dedicated build servers with sufficient resources are recommended. Cross-architecture builds take ages and are not recommended. Plus, a private Docker registry is currently used by the build system to store intermediate build stages, which requires a fast network connection to the registry server.
