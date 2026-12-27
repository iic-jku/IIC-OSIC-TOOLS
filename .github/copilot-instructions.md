# IIC-OSIC-TOOLS AI Agent Instructions

## Project Overview

IIC-OSIC-TOOLS is a comprehensive Docker/Podman-based container distribution for open-source IC design tools, supporting both analog and digital flows. It packages 80+ EDA tools with multiple Process Development Kits (PDKs) for both x86_64/amd64 and aarch64/arm64 architectures, based on Ubuntu 24.04 LTS.

**Key directories:**
- `_build/`: Multi-stage Docker build system with tool images and build orchestration
- `_tests/`: Regression test suite (35 tests covering PDKs, tools, and workflows)
- Root scripts: Container startup scripts for VNC, X11, Jupyter, and shell modes

## Architecture & Build System

### Multi-Stage Build Process

The build uses **docker buildx** with multi-architecture support across distributed build machines:

1. **Base images**: `base` (runtime) and `base-dev` (build dependencies) from `_build/images/base/`
2. **Tool images**: Each tool has a Dockerfile in `_build/images/<tool>/` (e.g., `magic`, `yosys`, `klayout`)
3. **Final image**: `_build/images/iic-osic-tools/` combines all tools with PDKs

**Build orchestration:**
```bash
./builder-create.sh   # Creates buildx builder with remote SSH contexts
./build-all.sh        # Builds base, all tools and the final image as one DAG
```

The individual steps are still available (`./build-base.sh`, `./build-tools.sh`,
`./build-images.sh`), but they are no longer required to run in a fixed order:
each one pulls in whatever it depends on.

**Critical conventions:**
- `tool_metadata.yml`: Single source of truth for tool versions (git commit hashes)
- `docker-bake.hcl`: Docker Bake configuration defining targets, platforms, and cache strategies
- Inter-image dependencies are declared as named build contexts bound to bake
  targets (`contexts = { "ctx-yosys" = tooldep("yosys") }`), so BuildKit derives
  the dependency graph itself and schedules the build with maximum parallelism.
  When a tool gains or loses a `FROM`/`COPY --from` on another tool image, the
  corresponding `contexts`/`args` entry in `docker-bake.hcl` must be updated.
- The `tools-level-*` groups are kept for staged builds only; they no longer
  determine ordering.
- Each tool Dockerfile uses multi-stage builds to minimize final image size

### Builder Configuration

- Remote build machines: `buildx86` (amd64) and `buildaarch` (arm64) via passwordless SSH
- Custom builder name: `tools-builder-$USER`
- Registry: `registry.iic.jku.at:5000` for intermediate images, DockerHub (`hpretl/iic-osic-tools`) for distribution
- Set `DRY_RUN=1` on any build script to preview commands without execution

## PDK Management

These PDKs are pre-installed with automatic environment setup:

**Switching PDKs**: Use `sak-pdk <pdk-name>` (not raw export commands)
```bash
sak-pdk sky130A                    # SkyWater 130nm
sak-pdk gf180mcuD                  # GlobalFoundries 180nm  
sak-pdk ihp-sg13g2                 # IHP 130nm SiGe BiCMOS (default)
sak-pdk ihp-sg13cmos5l             # IHP 130nm CMOS
sak-pdk ics55                      # ICsprout 55nm, digital-only
sak-pdk TR-1um                     # Tokai Rika 1um CMOS (OpenSUSI)
sak-pdk asap7                      # ASAP7 7nm FinFET, predictive (not manufacturable)
```

The script sets: `PDK`, `PDKPATH`, `STD_CELL_LIBRARY`, `SPICE_USERINIT_DIR`, `KLAYOUT_PATH`

**Per-project PDK config**: Create `$DESIGNS/.designinit` with environment overrides (auto-sourced on container start)

## Developer Workflows

### Container Launch Modes

Scripts in repository root (`.sh` for Linux/macOS, `.bat` for Windows):

- `start_vnc.sh`: Full XFCE desktop via VNC/noVNC (port 80, password: abc123)
- `start_x.sh`: Direct X11 forwarding to host X server
- `start_shell.sh`: Shell-only access (runs as root by default)
- `start_jupyter.sh`: Jupyter notebook server
- `start_enroot.sh`: all four modes with enroot instead of Docker or Podman (Linux only)

**Environment variables** (set before running scripts):
- `DESIGNS`: Host directory mounted to `/foss/designs` (default: `$HOME/eda/designs`)
- `DOCKER_USER`, `DOCKER_IMAGE`, `DOCKER_TAG`: Image selection
- `WEBSERVER_PORT`, `VNC_PORT`: Port mappings
- `DRY_RUN`: Print commands without execution

### Testing Strategy

Run tests inside container with `_tests/run_integration_tests.sh` or individually:
```bash
cd _tests/01 && ./test_librelane_sky130a.sh
```

Tests verify: LibreLane RTL2GDS flows, DRC/LVS, SPICE simulation, RISC-V toolchain, Python packages, etc.

**Test naming**: `_tests/NN/test_<description>_<pdk>.sh` where NN is test number (see `_tests/TESTS.md`)

### Key Tool Commands

- **LibreLane**: `librelane <config.json>` (RTL to GDS digital flow, successor to OpenLane)
- **OpenROAD**: Use `openroad` (latest) or `openroad-librelane` (older version for LibreLane compatibility)
- **Magic**: `magic -T <tech>` for layout editing (tech files in `$PDKPATH/libs.tech/magic/`)
- **Netgen**: `netgen -batch lvs` for LVS checking
- **ngspice**: Auto-loads PDK models from `$SPICE_USERINIT_DIR`
- **Xyce**: Use alias `xyce` which preloads IHP PSP103 plugin for SG13G2

## Critical Implementation Details

### Tool Installation Pattern

Each tool's `_build/images/<tool>/scripts/install.sh`:
1. Clones from git using commit from `tool_metadata.yml`
2. Builds/installs to `/foss/tools/<tool>` (shared via volume in multi-stage)
3. Updates `tool_metadata.yml` with actual commit used

### Environment Setup

`_build/images/base/skel/etc/profile.d/iic-osic-tools-setup.sh`:
- Sourced on container start, sets up PATH, LD_LIBRARY_PATH (PYTHONPATH is
  neither generated nor modified, see Python Environment below)
- Initializes default PDK (ihp-sg13g2)
- Defines helper functions like `_path_add_tool`, `_add_resolution` (VNC display modes)
- Sources `$DESIGNS/.designinit` last for user overrides

### Python Environment

- System Python 3.12 with extensive EDA packages (see `_build/images/base/Dockerfile`)
- Tools with Python bindings: ngspyce, pyopus, gdsfactory, cocotb, amaranth, etc.
- Tool Python module paths (DaVinci, fpga, ngspyce, OpenEMS, Yosys, KLayout, VacasK,
  SAK, xezim) are registered by a root-owned `.pth` file in the system
  interpreter's purelib, installed at final image build time by
  `_build/images/iic-osic-tools/skel/headless/scripts/install_python_paths.sh`.
  A caller-supplied `PYTHONPATH` still takes precedence over them

## Common Pitfalls

1. **Don't run build scripts as root**: Follow Docker post-install for non-root execution
2. **PDK switching**: Always use `sak-pdk`, not manual exports (sets 6+ environment variables correctly)
3. **Tool version conflicts**: OpenROAD has two versions; LibreLane wrapper auto-selects `openroad-librelane`
4. **Multi-arch builds**: Ensure both build machines (`buildx86`, `buildaarch`) are accessible before `builder-create.sh`
5. **Image size**: Final image is ~20GB extracted; clear unused images periodically with `docker image prune`
6. **Registry access**: Local registry needs `"insecure-registries"` in `/etc/docker/daemon.json` if using HTTP

## Project-Specific Patterns

- **Start script customization**: Set shell variables before running (e.g., `DESIGNS=/my/path ./start_vnc.sh`)
- **Version tagging**: Images tagged as `YYYY.MM` and `latest` (see `_build/build-all.sh`)
- **SAK scripts**: shell and Python utilities in `$TOOLS/sak/` (Swiss Army Knife), e.g., `sak-pdk-script.sh`, `sak-pex.sh`
- **SAK commands with JSON output**: for scripts and assistants, each takes `--json` (one JSON object on stdout, messages on stderr). Exit codes of `sak-report.py`, `sak-gds-info.py`, `sak-run-summary.py`, `sak-job.py` and `sak-current-density.py`: 0 clean, 1 findings, 2 input missing or stale, 3 usage, and 4 from `sak-job.py` while a job runs. `sak-via-redundancy.py` reports with 0, and with 1 only under `--strict`. `sak-drc.sh`, `sak-lvs.sh` and `sak-render.py` keep their own exit codes, read the `status` field of the JSON object. Every error object has `error` (text) and `exit_code`.
  - `sak-drc.sh`, `sak-lvs.sh` and `sak-pex.sh` start `sak-drc.py`, `sak-lvs.py` and `sak-pex.py`. From Python use `import sak_drc` (`sak_lvs`, `sak_pex`) and `run([...])` with the arguments of the command.
  - `sak-drc.sh --json` and `sak-lvs.sh --json`: run DRC or LVS and print the result. Use `sak-report.py --json <report>...` for existing reports (add `--newer-than <layout>` to refuse a stale one).
  - `sak-gds-info.py`: use it before writing a layout query script, to get layers, bounding box, cell tree and labels instead of guessing them.
  - `sak-run-summary.py`: use it after a LibreLane run for timing (with violation counts per corner), checks, area and step run times.
  - `sak-job.py`: use it for anything that runs longer than a minute (`start`, then `wait` or `status`, `tail` for the log, `cancel`). `status` is `ok` (done), `running`, `failed` (failed or cancelled) or `error` (lost or unknown ID), `state` holds the exact state.
  - `sak-render.py --bbox=<x1,y1,x2,y2> --json`: render a region of a layout and list the written images.
- **Tool wrappers**: Some tools have wrapper scripts that set environment or select versions (see `librelane`, `xyce` aliases)

## File Organization

- **Dockerfiles**: `_build/images/<component>/Dockerfile` (base, tools, final)
- **Install scripts**: `_build/images/<tool>/scripts/install.sh` (tool-specific build logic)
- **Skeleton files**: `_build/images/base/skel/` (copied to container at `/`, includes config files)
- **Examples**: `_build/images/iic-osic-tools/skel/foss/examples/` (demo projects for sky130A, gf180mcuD)

## External References

- Tool list & versions: `README.md` section 3 and `tool_metadata.yml`
- Release history: `RELEASE_NOTES.md`
- Known issues: `KNOWN_ISSUES.md`
- Build details: `_build/README.md`
