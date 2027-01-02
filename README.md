<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="_logo/svg/logo-horizontal-reversed.svg">
    <source media="(prefers-color-scheme: light)" srcset="_logo/svg/logo-horizontal.svg">
    <img src="_logo/svg/logo-horizontal.svg" alt="IIC-OSIC-TOOLS" width="480">
  </picture>
</p>

# IIC-OSIC-TOOLS

[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.14387234.svg)](https://doi.org/10.5281/zenodo.14387234)
[![Repository checks](https://github.com/iic-jku/IIC-OSIC-TOOLS/actions/workflows/repository-checks.yaml/badge.svg?branch=next_release)](https://github.com/iic-jku/IIC-OSIC-TOOLS/actions/workflows/repository-checks.yaml?query=branch%3Anext_release)
[![Docker Hub pulls](https://img.shields.io/docker/pulls/hpretl/iic-osic-tools?label=Docker%20Hub%20pulls)](https://hub.docker.com/r/hpretl/iic-osic-tools)
[![Nightly build](https://github.com/iic-jku/IIC-OSIC-TOOLS/actions/workflows/nightly.yaml/badge.svg?event=schedule)](https://github.com/iic-jku/IIC-OSIC-TOOLS/actions/workflows/nightly.yaml?query=event%3Aschedule)

**IIC-OSIC-TOOLS** (Integrated Infrastructure for Collaborative Open Source IC Tools) is an all-in-one Docker/Podman container for open-source-based integrated circuit designs for analog and digital circuit flows. The CPU architectures `x86_64/amd64` and `aarch64/arm64` are natively supported based on Ubuntu 24.04 LTS (since release `2025.01`). This collection of tools is curated by the [**Department for Integrated Circuits (ICD), Johannes Kepler University (JKU)**](https://iic.jku.at).

The pre-installed manufacturable PDKs are SkyWater `sky130A`, GlobalFoundries `gf180mcuD`, IHP `ihp-sg13g2` and `ihp-sg13cmos5l`, ICsprout `ics55` (digital-only) and Tokai Rika `TR-1um`. The predictive PDKs `asap7` (7 nm FinFET) and `nangate45` (45 nm, digital-only) come on top for teaching and research (see [Installed PDKs](#2-installed-pdks)).

## Table of Contents

- [IIC-OSIC-TOOLS](#iic-osic-tools)
  - [Table of Contents](#table-of-contents)
  - [1. How to Use These Open-Source (and Free) IC Design Tools](#1-how-to-use-these-open-source-and-free-ic-design-tools)
    - [1.0 Quick install (one-liner)](#10-quick-install-one-liner)
    - [1.1 Step 1: Clone/download this GitHub repository onto your computer](#11-step-1-clonedownload-this-github-repository-onto-your-computer)
    - [1.2 Step 2: Install Docker on your computer](#12-step-2-install-docker-on-your-computer)
    - [1.3 Step 3: Start and Use a Docker Container based on our IIC-OSIC-TOOLS Image](#13-step-3-start-and-use-a-docker-container-based-on-our-iic-osic-tools-image)
  - [2. Installed PDKs](#2-installed-pdks)
  - [3. Installed Tools](#3-installed-tools)
    - [3.1 SAK commands with JSON output](#31-sak-commands-with-json-output)
    - [3.2 Exit status and threads in batch jobs](#32-exit-status-and-threads-in-batch-jobs)
    - [3.3 Read-only batch containers](#33-read-only-batch-containers)
    - [3.4 OpenROAD-flow-scripts with Nangate45 and ics55](#34-openroad-flow-scripts-with-nangate45-and-ics55)
  - [4. Quick Launch for Designers](#4-quick-launch-for-designers)
    - [4.1 Customizing Environment](#41-customizing-environment)
    - [4.2 Using VNC and noVNC](#42-using-vnc-and-novnc)
      - [4.2.1 Variables for VNC](#421-variables-for-vnc)
    - [4.3 Using a Local X-Server](#43-using-a-local-x-server)
      - [4.3.1 Variables for X11](#431-variables-for-x11)
      - [4.3.2 macOS and Windows-specific Variables](#432-macos-and-windows-specific-variables)
      - [4.3.3 Linux-specific Variables](#433-linux-specific-variables)
      - [4.3.4 Installing X11-Server](#434-installing-x11-server)
    - [4.4 Overwriting Shell Variables](#44-overwriting-shell-variables)
      - [4.4.1 For the Linux/macOS Bash Scripts](#441-for-the-linuxmacos-bash-scripts)
      - [4.4.2 For the Windows Batch Scripts](#442-for-the-windows-batch-scripts)
      - [4.4.3 Using the Nightly Build](#443-using-the-nightly-build)
    - [4.5 Using as devcontainer](#45-using-as-devcontainer)
      - [4.5.1 Add it to project](#451-add-it-to-project)
  - [5. Using the Container with](#5-using-the-container-with)
    - [5.1 Podman](#51-podman)
      - [5.1.1 SELinux (Fedora, RHEL and Clones)](#511-selinux-fedora-rhel-and-clones)
    - [5.2 Distrobox](#52-distrobox)
    - [5.3 enroot](#53-enroot)
  - [6. Support with Issues/Problems/Bugs](#6-support-with-issuesproblemsbugs)
  - [7. Contributors](#7-contributors)

## 1. How to Use These Open-Source (and Free) IC Design Tools

**For great step-to-step instructions of installation and operation of our tool collection, please check out Kwantae Kim's [Setting Up Open Source Tools with Docker](https://kwantaekim.github.io/2024/05/25/OSE-Docker/)!**

It supports multiple *modes of operation*:

1. Using a complete desktop environment (XFCE) in `Xvnc` (a VNC server), either directly accessing it with a VNC client of your choice or the integrated [noVNC](https://novnc.com) server that runs in your browser.
2. Using a local X11 server and directly showing the application windows on your desktop.
3. Using a Jupyter Notebook running inside the container, opened on the hosts browser.
4. Using it as a development container in Visual Studio Code (or other IDEs)

### 1.0 Quick install (one-liner)

If you just want to get going on a fresh machine, the repository ships with an
interactive installer that takes care of the prerequisites (Git, Docker /
Docker Desktop or Podman, WSL2 on Windows, XQuartz on macOS) and clones this
repository for you. Every action is gated behind a `[y/N]` confirmation prompt.

**Linux and macOS** (Bash, `curl` required):

```bash
curl -fsSL https://osic.tools/install.sh | bash
```

**Windows 10 / 11** (PowerShell, run as Administrator for WSL2):

```powershell
powershell -c "irm https://osic.tools/install.ps1 | iex"
```

If you would rather review the script first (recommended), download it and run
it locally:

```bash
curl -fsSLO https://osic.tools/install.sh && less install.sh && bash install.sh
```

or on Windows, after cloning the repository, simply double-click
[install.bat](install.bat) (a thin shim around [install.ps1](install.ps1)).

The installer is **idempotent** — re-running it will skip components that are
already installed. It refuses to run as `root` on Linux/macOS and refuses to
clone into system directories. If you prefer a manual installation, follow
the three steps below instead.

### 1.1 Step 1: Clone/download this GitHub repository onto your computer

Use the green **Code** button, and either download the zip file or do a

```bash
git clone --depth=1 https://github.com/iic-jku/iic-osic-tools.git
```

### 1.2 Step 2: Install Docker on your computer

See instructions on how to do this in the section [**Quick Launch for Designers**](#4-quick-launch-for-designers) further down in this `README`.

### 1.3 Step 3: Start and Use a Docker Container based on our IIC-OSIC-TOOLS Image

Enter the directory of this repository on your computer, and use one of the methods described in the section [**Quick Launch for Designers**](#4-quick-launch-for-designers) to start up and run a Docker container based on our image. The easiest way is probably to use the **VNC** mode.

If you do this the first time, or we have pushed an updated image to DockerHub, this can take a while since the image is pulled (loaded) automatically from DockerHub. Since this image is ca. 4 GB, this takes time, depending on your internet speed. Please note that this compressed image will be extracted on your drive, so please provide at least **20 GB of free drive space**. If, after a while, the consumed space gets larger, this may be due to unused images piling up. In this case, delete old ones; please consult the internet for instructions on operating Docker.

If you know what you are doing and want full root access without a graphical interface, please use

```bash
./start_shell.sh
```

This mode is deliberately shell-only: it forwards no X11/Wayland socket and no X authority cookie, so GUI tools started from that shell fall back to text mode. Use `./start_x.sh` or `./start_vnc.sh` for graphical work.

## 2. Installed PDKs

The following open-source process-development kits (PDKs) are pre-installed. `sky130A`, `gf180mcuD`, `ihp-sg13g2`, `ihp-sg13cmos5l`, `ics55` and `TR-1um` are manufacturable, `asap7` and `nangate45` are predictive. The tables show how to switch by setting environment variables (you can do this per project by putting this into `.designinit` as explained below):

| SkyWater Technologies `sky130A` |
|---|

```bash
export PDK=sky130A
export PDKPATH=$PDK_ROOT/$PDK
export STD_CELL_LIBRARY=sky130_fd_sc_hd
export SPICE_USERINIT_DIR=$PDKPATH/libs.tech/ngspice
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

| Global Foundries `gf180mcuD` |
|---|

```bash
export PDK=gf180mcuD
export PDKPATH=$PDK_ROOT/$PDK
export STD_CELL_LIBRARY=gf180mcu_fd_sc_mcu7t5v0
export SPICE_USERINIT_DIR=$PDKPATH/libs.tech/ngspice
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

Next to the two 5V libraries `gf180mcu_fd_sc_mcu7t5v0` and `gf180mcu_fd_sc_mcu9t5v0`, `gf180mcuD` ships the 3.3V 7-track standard-cell library [`gf180mcu_as_sc_mcu7t3v3`](https://github.com/AvalonSemiconductors/gf180mcu_as_sc_mcu7t3v3) of Avalon Semiconductors, with a LibreLane configuration. Select it with `export STD_CELL_LIBRARY=gf180mcu_as_sc_mcu7t3v3` or `sak-pdk gf180mcuD gf180mcu_as_sc_mcu7t3v3`. Its Liberty files cover the corners `tt_025C_3v30`, `ss_125C_3v00` and `ff_n40C_3v60`.

`gf180mcuD` also ships the rest of the 3.3V set of the wafer.space template: the split-voltage IO library `gf180mcu_ocd_io`, whose core supply pads (`vdd`, `vss`) are separate from the IO supply pads (`dvdd`, `dvss`), selected in LibreLane with `--pad gf180mcu_ocd_io`, and the 3.3V SRAM `gf180mcu_ocd_ip_sram` (64x8, 256x8, 512x8 and 1024x8, Liberty at the same three corners). The SRAM's Verilog models are still copies of `gf180mcu_fd_ip_sram` with timing not yet revised for 3.3V, as their headers say.

| IHP Microelectronics `ihp-sg13g2` |
|---|

```bash
export PDK=ihp-sg13g2
export PDKPATH=$PDK_ROOT/$PDK
export STD_CELL_LIBRARY=sg13g2_stdcell
export SPICE_USERINIT_DIR=$PDKPATH/libs.tech/ngspice
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

The image also ships ETH Zurich's [EZ130 8T](https://iip.ethz.ch/ez-library/ihp130-8t.html)
8-track standard-cell library (v1.1, 220 cells) next to `sg13g2_stdcell` in
`$PDK_ROOT/ihp-sg13g2/libs.ref/ez130_8t` (Liberty, LEF, GDS, Verilog, CDL, datasheets).
Use it together with its own technology LEF `lef/ez130_sg13g2_tech.lef`, not the
stock `sg13g2_tech.lef`, as the routing pitches differ. There is no LibreLane
configuration for it yet, so `STD_CELL_LIBRARY=ez130_8t` does not work in LibreLane.
`ihp-sg13cmos5l` has the same library in `$PDK_ROOT/ihp-sg13cmos5l/libs.ref/ez130_8t` (links into `ihp-sg13g2`), with the technology LEF `lef/ez130_sg13cmos5l_tech.lef` for its M1-M4-TM1 metal stack.
In both PDKs, KLayout lists the cells in the Instance dialog as the library `ez130_8t`.

| IHP Microelectronics `ihp-sg13cmos5l` |
|---|

```bash
export PDK=ihp-sg13cmos5l
export PDKPATH=$PDK_ROOT/$PDK
export STD_CELL_LIBRARY=sg13cmos5l_stdcell
export SPICE_USERINIT_DIR=$PDKPATH/libs.tech/ngspice
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

| ICsprout `ics55` (digital-only) |
|---|

```bash
export PDK=ics55
export PDKPATH=$PDK_ROOT/$PDK
export STD_CELL_LIBRARY=ICsprout55_SC9T_BASIC_SVT
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

`ics55` is the [ICsprout 55 nm open PDK](https://github.com/openecos-projects/icsprout55-pdk) (55LLULP 1P6M) for digital designs only, in its v2 data set (1.2 V core, 2.5 V IO), which ICsprout requires from the next shuttle on: the 9-track standard cells `ICsprout55_SC9T_BASIC_SVT` (default), `ICsprout55_SC9T_BASIC_HVT` and `ICsprout55_SC9T_BASIC_LVT`, the GPIO library `ICsprout_55LLULP1225_IO_0901`, a LibreLane configuration, an OpenROAD-flow-scripts platform, OpenRCX rules of five corners, the KLayout DRC and antenna decks of [icsprout55-openpdk](https://github.com/ckdur/icsprout55-openpdk) (translated from the vendor Calibre decks) and a digital-only KLayout LVS (`sak-drc.py --engine klayout`, `sak-lvs.py --engine klayout`). The MOS models of ICsprout are encrypted for HSPICE and Spectre and are not installed, and there is no Magic setup. Neither the decks nor the OpenRCX rules are foundry sign-off. The PDK is a preview release, limited to education and research tapeouts. Commercial mass production is prohibited. `$PDK_ROOT/ics55/README.md` lists the LibreLane and OpenROAD-flow-scripts settings a design needs.

| ASU and Arm Research `asap7` (predictive, not manufacturable) |
|---|

```bash
export PDK=asap7
export PDKPATH=$PDK_ROOT/$PDK
export STD_CELL_LIBRARY=asap7sc7p5t
export SPICE_USERINIT_DIR=$PDKPATH/libs.tech/ngspice
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

[ASAP7](https://github.com/The-OpenROAD-Project/asap7) is a 7 nm FinFET **predictive** PDK for teaching and research. It is not tied to a foundry and cannot be manufactured. The PDK and its libraries are BSD-3-Clause licensed, the BSIM-CMG model under the BSIM license of the University of California, the KLayout DRC deck BSD-2-Clause (details in `$PDK_ROOT/asap7/README.md`). Its Calibre DRC, LVS and PEX decks are not redistributable and are not part of the image, the open decks below replace them. `$PDK_ROOT/asap7` contains:

* The 7.5-track standard cells `asap7sc7p5t` (`asap7sc7p5t_28`) in the flavors RVT, LVT, SLVT and SRAM: LEF, GDS (1x, no 4x scaling needed), NLDM Liberty (gzipped), CDL, Verilog. For LibreLane select `STD_CELL_LIBRARY=asap7sc7p5t` (RVT), `asap7sc7p5t_lvt` or `asap7sc7p5t_slvt`. The LibreLane setup follows the OpenROAD-flow-scripts platform `asap7`. The example in `libs.tech/librelane/example` shows the settings every design needs (no Magic steps, `CLOCK_PERIOD` in ps). The 6-track library `asap7sc6t_26` is not installed.
* BSIM-CMG models for the corners `tt`, `ff` and `ss` of the devices `nmos_{lvt,rvt,slvt,sram}` and `pmos_{lvt,rvt,slvt,sram}` (subcircuits with the parameters `l` and `nfin`) for ngspice, Xyce and VACASK, e.g. `.lib $PDK_ROOT/asap7/libs.tech/ngspice/models/asap7.lib tt`. Xyce runs the original cards (BSIM-CMG 107) and matches the per-fin currents of the ASAP7 paper. ngspice and VACASK use the same BSIM-CMG 107 compiled with OpenVAF and match Xyce.
* Passive devices for analog design, **added by IIC-OSIC-TOOLS and not part of ASAP7** (which defines FinFETs only): metal resistors `rm1` to `rm9`, a TiN thin-film resistor `rtfr` with assumed parameters, woven MOM capacitors `cmom_m<bot>m<top>` on M1 to M7 and MOS capacitor symbols. They come with models for the three simulators, xschem symbols and KLayout LVS and DRC rules. The assumptions are listed in `$PDK_ROOT/asap7/README.md`.
* The KLayout PCell library `ASAP7` with a PCell for every device that has a model (`nmos`, `pmos`, `ncap`, `pcap`, `rm`, `rtfr`, `cmom`) and the body contacts `ptap` and `ntap`. `libs.tech/klayout/python/asap7_layout.py` writes the same cells from the command line. `mm=1` on a FinFET or on `rtfr` adds mismatch (assumed coefficients).
* More for analog design, all **IIC-OSIC-TOOLS additions with assumed parameters**: gate lengths of 24, 28, 36, 60 and 80 nm next to the 20 nm of ASAP7, the 1.8 V IO FinFETs `nmos18_rvt` and `pmos18_rvt` (80, 160 or 240 nm, targets from the Intel 22 nm SoC process), LVS with body nets (`-rd body=true`), a netlist with wire capacitances and resistances for simulation (`-rd pex=<file>`, `-rd pex_res=true`), a pad plate, the junction diodes `ndio` and `pdio` and the vertical PNP `pnp` (for bandgap references and ESD diodes), and the routed example `libs.tech/klayout/python/asap7_example.py`.
* xschem symbols in `libs.tech/xschem/asap7` with inverter testbenches for ngspice and Xyce, and a VACASK example in `libs.tech/vacask/examples`.
* A KLayout technology, the DRC deck of [ASAP7_for_KLayout](https://github.com/laurentc2/ASAP7_for_KLayout) (`libs.tech/klayout/drc/asap7.lydrc`) and an LVS deck written for the image (`libs.tech/klayout/lvs/asap7.lvs`). The LVS deck compares FinFETs by gate length and fin count, and top-level pins by name. In a design the standard cells are compared at transistor level, except a list of cells whose layouts split or reorder transistor stacks against their CDL, which KLayout does not reduce. Those are compared as black boxes. There is no Magic technology, so `sak-drc.py --engine klayout` and `sak-lvs.py --engine klayout` run the KLayout decks for asap7, and a Magic run is refused, as for `ics55`.
* `libs.tech/pygmid/techsweep_asap7.py`, which writes gm/ID lookup tables for [pygmid](https://github.com/dreoilin/pygmid) with ngspice, in the `.mat` layout of the [analog-circuit-design](https://github.com/iic-jku/analog-circuit-design) course (incl. thermal and flicker noise), so its sizing notebooks work with ASAP7.
* The design rule manual in `libs.doc`.

| FreePDK45 with the Nangate Open Cell Library `nangate45` (digital-only, predictive, not manufacturable) |
|---|

```bash
export PDK=nangate45
export PDKPATH=$PDK_ROOT/$PDK
export STD_CELL_LIBRARY=NangateOpenCellLibrary
unset SPICE_USERINIT_DIR
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

`nangate45` is a common benchmark platform for research on synthesis and place and route, for digital designs only. **It cannot be manufactured.** `$PDK_ROOT/nangate45` holds the 135 standard cells of the `NangateOpenCellLibrary` with Liberty files of three corners, a LibreLane configuration, an OpenROAD-flow-scripts platform, OpenRCX rules, and KLayout DRC and digital-only LVS decks written for the image (`sak-drc.py --engine klayout`, `sak-lvs.py --engine klayout`). There are no SPICE models and there is no Magic setup. The antenna rules in the LEF and the repair of seven contacts are additions of the image. `$PDK_ROOT/nangate45/README.md` has the details and the settings for LibreLane.

| OpenSUSI `TR-1um` (Tokai Rika 1 um CMOS) |
|---|

```bash
export PDK=TR-1um
export PDKPATH=$PDK_ROOT/$PDK
export SPICE_USERINIT_DIR=$PDKPATH/libs.tech/ngspice
export STD_CELL_LIBRARY=tr1um_os_sc_11t
export KLAYOUT_PATH=$PDKPATH/libs.tech/klayout
```

[TR-1um](https://github.com/OpenSUSI/TR-1um) is the NDA-free 1 um 5 V CMOS PDK of Tokai Rika, published by OpenSUSI under Apache-2.0. `$PDK_ROOT/TR-1um` holds the xschem symbols (MOSFETs, resistors, capacitor, diodes, ESD and pad frame, `xschemrc` with DRC checks of the device sizes), the ngspice models (BSIM3, `.include $PDK_ROOT/TR-1um/libs.tech/ngspice/models/ip62_models`), the KLayout technology `TR-1um` with PCells, cell libraries and DRC and LVS decks for the drawing layers (`libs.tech/klayout/tech/drc/run.drc`, `libs.tech/klayout/tech/lvs/run.lvs`), and the 11-track standard cells `tr1um_os_sc_11t` (GDS, LEF, Liberty, Verilog, SPICE, xschem). `sak-drc.py --engine klayout` and `sak-lvs.py --engine klayout` run the KLayout decks. There is no Magic technology, so a Magic run is refused as for `ics55`, and there is no LibreLane configuration. The original Tokai Rika kit `openIP62` and the documentation stay in the upstream repository.

Probably the best way to switch between PDKs is to use the command `sak-pdk`. When called without arguments a list of installed PDKs is shown. To e.g. switch to IHP enter

```bash
sak-pdk ihp-sg13g2
```

or to switch to sky130A enter

```bash
sak-pdk sky130A
```

More options for selecting digital standard cell libraries are available; please check the PDK directories.

Commands started without a login shell (`docker exec`, a CI step, `docker run --entrypoint`) find the tools and use the default PDK `ihp-sg13g2`. To use another PDK there, start the command in a login shell, e.g. `docker run --rm -e PDK=sky130A --entrypoint bash hpretl/iic-osic-tools:latest -lc '<command>'`. Without the login shell, `-e PDK=sky130A` changes only `PDK`, and `PDKPATH`, `STD_CELL_LIBRARY`, `SPICE_USERINIT_DIR` and `KLAYOUT_PATH` keep the values of `ihp-sg13g2`.

## 3. Installed Tools

Below is a list of the current tools/PDKs already installed and ready to use:

- [abc](https://github.com/berkeley-abc/abc) sequential logic synthesis and formal verification
- [amaranth](https://github.com/amaranth-lang/amaranth) a Python-based HDL tool chain
- [apicula](https://github.com/YosysHQ/apicula) bitstream tools for Gowin FPGAs, providing `gowin_pack`
- [asap7](https://github.com/The-OpenROAD-Project/asap7) ASU and Arm Research 7 nm FinFET predictive PDK (not manufacturable) with the 7.5-track standard cells `asap7sc7p5t`
- [bitwuzla](https://github.com/bitwuzla/bitwuzla) SMT solver for bit-vectors, floating-point numbers and arrays, for `sby` (engine `smtbmc bitwuzla`)
- [btor2tools](https://github.com/hwmcc/btor2tools) simulator `btorsim` for BTOR2 models, writes the traces of the `sby` engine `btor`
- [cace](https://github.com/efabless/cace) a Python-based circuit automatic characterization engine
- [charlib](https://github.com/stineje/CharLib) a characterization library for standard cells
- [checkrtl](https://github.com/chipsalliance/uhdm2rtlil/tree/main/src/plugins/checkrtl) `yosys` plugin for structural RTL checks (drivers, loops, latches, clock and reset domain crossings, DFT), run as `yosys -m checkrtl`
- [chipify](https://github.com/santihofi/chipify) GUI and CLI wrapper for mismatch simulation, parameter sweeps, and yield analysis with `xschem` and `ngspice`
- [ciel](https://github.com/fossi-foundation/ciel) version manager (and builder) for open-source PDKs
- [cocotb](https://github.com/cocotb/cocotb) simulation library for writing VHDL and Verilog test benches in Python
- [cocotb-coverage](https://github.com/mciepluc/cocotb-coverage) functional coverage and constrained random verification for `cocotb`
- [cocotbext-axi](https://github.com/alexforencich/cocotbext-axi) AXI, AXI-Lite, AXI-Stream and APB models for `cocotb`
- [covered](https://github.com/hpretl/verilog-covered) Verilog code coverage
- [cvc](https://github.com/d-m-bailey/cvc) circuit validity checker (ERC)
- [davinci](https://github.com/IHP-GmbH/davinci) fast DRC engine of IHP with a [rule deck](https://github.com/IHP-GmbH/davinci_IHP_PDK) for `ihp-sg13g2` and `ihp-sg13cmos5l` (run `sak-drc.py --engine davinci` or `davinci-drc-ihp`), with a KLayout report database as output
- [door](https://github.com/IHP-GmbH/Door) Design Open Object Repository (formerly LibMan), design library manager to manage cells and views, also started as `libman`
- [edalize](https://github.com/olofk/edalize) Python abstraction library for EDA tools
- [fusesoc](https://github.com/olofk/fusesoc) package manager and build tools for SoC
- [gaw3-xschem](https://github.com/StefanSchippers/xschem-gaw) waveform plot tool for `xschem`
- [gds2openEMS](https://github.com/VolkerMuehlhaus/gds2openEMS) Python workflow from GDSII layouts to `openems` simulations, used by the openEMS examples of the IHP PDKs
- [gds2palace](https://github.com/VolkerMuehlhaus/setupEM)/`setupEM` setup tools for `palace` EM simulation
- [gds3d](https://github.com/trilomix/GDS3D) a 3D viewer for GDS files
- [gdscheck](https://github.com/aesc-silicon/gdscheck) Rust DRC engine for GDSII layouts, with rules in YAML decks and a KLayout-compatible report database as output (`sky130A`, `gf180mcuD`, `ihp-sg13g2`, `ihp-sg13cmos5l` and `asap7`)
- [gdsfactory](https://github.com/gdsfactory/gdsfactory) Python library for GDS generation
- [gdsfill](https://github.com/aesc-silicon/gdsfill) Rust tool for inserting dummy metal fill into semiconductor layouts
- [gdspy](https://github.com/heitzmann/gdspy) Python module for the creation and manipulation of GDS files
- [gf180mcu](https://github.com/google/gf180mcu-pdk) GlobalFoundries 180 nm CMOS PDK
- [ghdl-yosys-plugin](https://github.com/ghdl/ghdl-yosys-plugin) VHDL-plugin for `yosys`
- [ghdl](https://github.com/ghdl/ghdl) VHDL simulator
- [gmsh](https://gmsh.info/) three-dimensional finite element mesh generator
- [gtkwave](https://github.com/gtkwave/gtkwave) waveform plot tool for digital simulation
- [hdl21](https://github.com/dan-fritchman/Hdl21) analog hardware description library
- [icestorm](https://github.com/YosysHQ/icestorm) bitstream tools for Lattice iCE40 FPGAs, providing `icepack` and `iceprog`
- [ihp-sg13g2](https://github.com/IHP-GmbH/IHP-Open-PDK) IHP Microelectronics 130 nm SiGe:C BiCMOS PDK (partial PDK, not fully supported yet; `xschem` and `ngspice` simulation works incl. PSP MOSFET model)
- [ihp-sg13cmos5l](https://github.com/IHP-GmbH/IHP-Open-PDK) IHP Microelectronics 130 nm CMOS PDK (M1-M4-TM1 metal stack), shipped in the same repository as `ihp-sg13g2`
- [TR-1um](https://github.com/OpenSUSI/TR-1um) OpenSUSI NDA-free 1 um CMOS PDK of Tokai Rika with xschem, ngspice and KLayout support and the standard cells `tr1um_os_sc_11t`
- [ics55](https://github.com/openecos-projects/icsprout55-pdk) ICsprout 55 nm open PDK (55LLULP 1P6M, v2 with 9-track cells and 2.5 V IO), digital-only, with the KLayout DRC of [icsprout55-openpdk](https://github.com/ckdur/icsprout55-openpdk) and a LibreLane configuration
- [irsim](https://github.com/rtimothyedwards/irsim) switch-level digital simulator
- [iverilog](https://github.com/steveicarus/iverilog) Verilog simulator
- [kactus2](https://github.com/kactus2/kactus2dev) Kactus2 is a graphical editor for IP-XACT files, which are used to describe hardware components and their interfaces
- [kepler-formal](https://github.com/keplertech/kepler-formal) logic equivalence checking (LEC) tool for `openroad`
- [klayout](https://github.com/KLayout/klayout) layout viewer and editor for GDS and OASIS, with packages: [klive](https://github.com/KLayout/klive), [xsection](https://github.com/KLayout/xsection), [klayout_em_export](https://github.com/VolkerMuehlhaus/klayout_em_export) to set up `palace` and `openems` EM simulations from a layout, and [klayout-productivity-suite](https://github.com/iic-jku/klayout-productivity-suite) with various iic-jku KLayout plugins
- [KPEX](https://iic-jku.github.io/kpex-website/) parasitic resistance and capacitance extraction, with `gmsh`, `elmer` and `palace` exporter plugins
- [kpex-plugin-kqcircuits](https://github.com/iic-jku/kpex-plugin-kqcircuits) exports KPEX scenes as KQCircuits simulation scripts, GDS geometry and excitation maps for Gmsh/Elmer
- [KQCircuits](https://github.com/iqm-finland/KQCircuits) standalone quantum-circuit layout generation and simulation input export, including simulation and mask examples
- [lctime](https://codeberg.org/librecell/lctime) Characterization kit for CMOS cells
- [librelane](https://github.com/librelane/librelane) successor of OpenLane(2), RTL2GDS flow scripts
- [magic](https://github.com/rtimothyedwards/magic) layout editor with DRC and PEX
- [mom25d](https://github.com/erdarnel/mom25d) 2.5D method-of-moments EM solver in Python for planar circuits on layered substrates, from boards to chip passives (S-parameters, currents and fields, DXF and ODB++ import, fast direct solver `mom25d.skeleton` for chips), with the example models in `/foss/tools/mom25d/Models`
- [najaeda](https://github.com/najaeda/naja) data structures and APIs for the development of post logic synthesis EDA algorithms
- [nangate45](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts/tree/master/flow/platforms/nangate45) FreePDK45 with the Nangate Open Cell Library, a predictive 45 nm PDK (not manufacturable), digital-only, with KLayout DRC and LVS and a LibreLane configuration
- [netgen](https://github.com/rtimothyedwards/netgen) netlist comparison (LVS)
- [netlistsvg](https://github.com/iic-jku/netlistsvg) (our fork) draws schematics as SVG from `yosys` JSON, SPICE and Spectre netlists, used by `sak-net2svg.py` (Verilog, SystemVerilog, VHDL, SPICE, CDL or Spectre to SVG)
- [nextpnr](https://github.com/YosysHQ/nextpnr) FPGA place-and-route for Lattice iCE40 (`nextpnr-ice40`), Lattice ECP5 (`nextpnr-ecp5`), and Cologne Chip GateMate and Gowin (both `nextpnr-himbaechel`)
- [ngspice](http://ngspice.sourceforge.net) SPICE analog and mixed-signal simulator, with OSDI support
- [ngspyce](https://github.com/ignamv/ngspyce) Python bindings for `ngspice`
- [nvc](https://github.com/nickg/nvc) VHDL simulator and compiler
- [open_pdks](https://github.com/fossi-foundation/open-pdks) PDK setup scripts
- [opencdc](https://github.com/Ayoubbelguellaoui/CDC) static clock domain crossing (CDC) checker for Verilog/SystemVerilog RTL
- [openems](https://github.com/thliebig/openEMS) electromagnetic field solver using the EC-FDTD method
- [openram](https://github.com/VLSIDA/OpenRAM) OpenRAM Python library
- [openroad](https://github.com/The-OpenROAD-Project/OpenROAD) RTL2GDS engine used by `librelane`
- [openroad-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts) (ORFS) RTL-to-GDS flow around `openroad`, installed with the platforms `nangate45` and `ics55` (see [3.4](#34-openroad-flow-scripts-with-nangate45-and-ics55))
- [opensta](https://github.com/parallaxsw/OpenSTA) gate level static timing verifier
- [openvaf-reloaded](https://github.com/arpadbuermen/OpenVAF) Verilog-A compiler for device models
- [osic-multitool](https://github.com/iic-jku/osic-multitool) collection of useful scripts and documentation
- [padring](https://github.com/donn/padring) padring generation tool
- [palace](https://github.com/awslabs/palace) 3D finite element solver for computational electromagnetics
- [prep-ic](https://github.com/iic-jku/prep-ic) plans the pad ring, pinout and early floorplan of an IC and exports the LibreLane pad ring files
- [prjpeppercorn](https://github.com/YosysHQ/prjpeppercorn) bitstream tools for Cologne Chip GateMate FPGAs, providing `gmpack`
- [prjtrellis](https://github.com/YosysHQ/prjtrellis) bitstream tools and database for Lattice ECP5 FPGAs, providing `ecppack`
- [pulp-tools](https://github.com/pulp-platform/pulp) PULP platform tools consisting of [bender](https://github.com/pulp-platform/bender), [verible](https://github.com/chipsalliance/verible), and [sv2v](https://github.com/zachjs/sv2v)
- [pygmid](https://github.com/dreoilin/pygmid) Python version of the gm/Id starter kit from Boris Murmann
- [pyopus](https://codeberg.org/arpadbuermen/PyOPUS) simulation runner and optimization tool for analog circuits
- [pyrtl](https://github.com/UCSBarchlab/PyRTL) collection of classes for pythonic RTL design
- [pyspice](https://github.com/PySpice-org/PySpice) interface `ngspice` and `xyce` from Python
- [pyuvm](https://github.com/pyuvm/pyuvm) Universal Verification Methodology implemented in Python (instead of SystemVerilog) using `cocotb`
- [pyverilog](https://github.com/PyHDI/Pyverilog) Python toolkit for Verilog
- [qflow](https://github.com/RTimothyEdwards/qflow) collection of useful conversion tools
- [qucs-s](https://github.com/ra3xdh/qucs_s) simulation environment with RF emphasis
- [rggen](https://github.com/rggen/rggen) Code generation tool for control and status registers
- [rIC3](https://github.com/gipsyh/rIC3) hardware model checker for `sby` (engines `aiger rIC3` and `btor rIC3`)
- [risc-v toolchain](https://github.com/riscv/riscv-gnu-toolchain) GNU compiler toolchain for RISC-V cores
- [riscv-pk](https://github.com/riscv-software-src/riscv-pk) RISC-V proxy kernel and bootloader
- [romgen](https://github.com/iic-jku/romgen) generates mask ROM macros for `ihp-sg13g2` and `ihp-sg13cmos5l` from a binary file, with all views for LibreLane
- [schemdraw](https://github.com/cdelker/schemdraw) Python package for drawing electrical schematics
- [siliconcompiler](https://github.com/siliconcompiler/siliconcompiler) modular build system for hardware
- [sky130](https://github.com/google/skywater-pdk) SkyWater Technologies 130 nm CMOS PDK
- [slang yosys plugin](https://github.com/povik/yosys-slang) Slang-based plugin for `yosys` for SystemVerilog support
- [slang](https://github.com/MikePopoloski/slang) SystemVerilog parsing and translation (e.g. to Verilog)
- [snp2le](https://github.com/iic-jku/snp2le) converts Touchstone S-parameter files into lumped-element netlists for `ngspice`, `vacask` and `xyce`
- [spicebind](https://github.com/themperek/spicebind) lightweight bridge enabling co-simulation of analog `ngspice` circuits alongside HDL simulators
- [spicelib](https://github.com/nunobrum/spicelib) library to interact with SPICE-like simulators
- [spike](https://github.com/riscv-software-src/riscv-isa-sim) Spike RISC-V ISA simulator
- [spyci](https://github.com/gmagno/spyci) analyze/plot `ngspice`/`xyce` output data with Python
- [surelog](https://github.com/chipsalliance/Surelog) SystemVerilog parser, elaborator, and UHDM compiler
- [surfer](https://gitlab.com/surfer-project/surfer) waveform viewer with snappy usable interface and extensibility
- [svck](https://github.com/AsFigo/svck) customizable SystemVerilog linter (uses `verible`)
- [vacask](https://codeberg.org/arpadbuermen/VACASK) a modern Verilog-A based analog circuit simulator
- [verilator](https://github.com/verilator/verilator) fast Verilog simulator, incl. the UVM 2020-3.2 library Verilator is tested against (in `$UVM_HOME`, see `$UVM_HOME/README.md`)
- [verible](https://github.com/chipsalliance/verible) SystemVerilog parser, style-linter, formatter, and language server
- [veryl](https://github.com/veryl-lang/veryl) a modern hardware description language, based on SystemVerilog
- [vlog2verilog](https://github.com/RTimothyEdwards/qflow) Verilog file conversion
- [vlsirtools](https://github.com/Vlsir/Vlsir) interchange formats for chip design.
- [xcircuit](https://github.com/RTimothyEdwards/XCircuit) schematic editor
- [xezim](https://github.com/aionhw/xezim) SystemVerilog simulator (IEEE 1800-2023, UVM, DPI and VPI, `cocotb` runner `xezim_runner`)
- [xschem](https://github.com/StefanSchippers/xschem) schematic editor
- [xyce](https://github.com/Xyce/Xyce) fast parallel SPICE simulator
- [yosys](https://github.com/YosysHQ/yosys) Verilog synthesis tool (with GHDL plugin for VHDL synthesis and Slang plugin for SystemVerilog synthesis), incl. `eqy` (equivalence checker), `sby` (formal verification), and `mcy` (mutation coverage)
- [z3](https://github.com/Z3Prover/z3) SMT solver, for `sby` (engine `smtbmc z3`)
- RF toolkit with [FastHenry2](https://github.com/ediloren/FastHenry2), [FasterCap](https://github.com/iic-jku/FasterCap), [openEMS](https://github.com/thliebig/openEMS), and [scikit-rf](https://github.com/scikit-rf/scikit-rf).

Further KLayout packages can be installed with `Tools > Manage Packages` in KLayout. They go to `/headless/.klayout/salt` in the container, so they are lost when the container is removed. A package that is not part of the image but may be useful:

- [klayout-NAT](https://github.com/flagar0/klayout_nat) (Netlist Aware Toolkit) runs the DRC on every save (`ihp-sg13g2`), runs a Magic PEX from a panel (`ihp-sg13g2` and `sky130A`), places an `xschem` netlist as PCells and shows ratsnest lines between the placed devices (both `ihp-sg13g2`). The DRC on save and the PEX can be slow on larger layouts.

The KPEX exporter plugins write inputs for external tools. The KQCircuits exporter writes simulation scripts, GDS geometry and excitation maps for the bundled KQCircuits toolkit. The Elmer solver executables are not installed.

`kpex calibrate` prepares, solves and collects calibration cases. New solves require FasterCap `6.4.0` or newer, while saved `6.3.0` reports can still be collected.

KQCircuits uses the shared Python environment and a pinned source installation in `/foss/tools/kqcircuits`. From a writable project directory, list the bundled examples or export a small model without starting a GUI or solver:

```bash
kqc sim ls
kqc mask ls
kqc sim waveguides_sim_compare.py --quiet --export-only --n-guides-range 1 1
```

Outputs default to `./kqc-output`, including when using KQCircuits from Python. Set `KQC_TMP_PATH` before starting Python or `kqc` to choose another directory, for example `KQC_TMP_PATH="$PWD/simulation output" kqc sim waveguides_sim_compare.py --quiet --export-only --n-guides-range 1 1`. The installed source tree stays read-only to ordinary users. KQCircuits GUI integration and solver execution are outside the supported scope of this installation.

`mom25d` is installed from its pinned source checkout in `/foss/tools/mom25d`, which ordinary users cannot write to. Its example models write their results next to their scripts and read reference data from `Engine/tests/data` of the checkout, so copy the whole checkout to a writable place and run them there:

```bash
cp -r /foss/tools/mom25d /foss/designs/mom25d
python3 /foss/designs/mom25d/Models/notch_filter/analysis/vs_openems.py
```

The tool versions used for `librelane` (and other tools) are documented in `tool_metadata.yml`. The versions of the installed Python packages are listed in `/tool_metadata_python.txt` in the image, one `name==version` line per package. In addition to the EDA tools above, further valuable tools (like `git`) and editors (like `gvim`) are installed. If something useful is missing, please let us know!

### 3.1 SAK commands with JSON output

The SAK commands in `$TOOLS/sak` that summarize results can print one JSON object instead of text, for use in scripts, Makefiles and other automation.

- `sak-report.py`: summarizes DRC reports (KLayout `lyrdb`, Magic, `gdscheck`) or LVS reports (KLayout `lvsdb`, Netgen), one kind per call. Every report object names its `engine`, and DRC results list `waived` items separately from findings.
- `sak-gds-info.py`: layers, bounding box, cell tree and labels of a GDS2 or OASIS layout (`--layers`, `--cells`, `--labels`, `-c`, `--depth`, `--bbox`).
- `sak-run-summary.py`: timing (worst slack and violation counts, also per corner), checks, area and step run times of a LibreLane run directory.
- `sak-job.py`: starts a long command detached from the shell and asks for it later (`start`, `status`, `wait`, `tail`, `cancel`, `list`). Its `status` is `ok` for a finished job, `running`, `failed` (also for a cancelled job) or `error` (lost job, unknown ID), and `state` names the exact state.
- `sak-drc.py` and `sak-lvs.py`: `--json` prints the summary of `sak-report.py` for the reports of the run.
  Both and `sak-pex.py` have a long option for every letter, e.g. `--engine klayout --level precheck` for `-k -l precheck`, and `--help` lists them.
  The `.sh` names of earlier images, `sak-drc.sh`, `sak-lvs.sh` and `sak-pex.sh`, stay and run the same commands, and all three are Python modules too (see below).
- `sak-render.py`: `--json` lists the written images, and `--bbox=<x1,y1,x2,y2>` renders a region given in um.
- `sak-via-redundancy.py`: the single vias and contacts whose failure opens a net, that is, the only cut between two parts of a net that both reach a device, a pad, a label of the top cell or a black-box pin, each with a room test for a second cut. `-b` leaves cells out as black boxes and keeps their pin shapes (in a leaf cell grown to the metal they sit on), and the report names the black boxes that drop a connection the parent makes (a cell without pin shapes under a dangling cut, parent metal on a cell's metal outside its pins).
- `sak-current-density.py`: `check` holds the time-averaged DC current of every wire and via against the limits of the process specification, from the current budget of a chip (`-b`) or the current view of a macro (`-v`, with `--black-box` for the library cells of a digital macro). From its view alone a macro's net that the screen cannot clear stays unresolved, and a warning at the top of the report says that its wiring is not checked. A macro's own budget spreads the current of its view over its library cells and feeds each net at the pin shapes of its top cell, so the current along a pin stripe itself is judged neither there nor at chip level. A budget's `net_pins` black boxes take all the metal of each pin's net inside the cell as that pin, for analog cells whose label sits on a stub while their rails join the parent. A net below the current of the weakest single element passes, a net whose whole current fits through its narrowest wire and every single cut passes the screen, and every other net gets a resistive solve on a pixel mesh of its drawn metal. A solved net lists the current of each pad, its IR drop from the opening through its IO cell and the current at which that metal reaches its limit, and IO cell pins with a published rating (the IHP analog pad: 27 mA on `pad`, 0.6 mA on `padres` behind its series resistor) are held against it. A budget's `ir_drop` limits hold the static IR drop at each load instance, the drop on its supply plus the rise on its ground, against a limit in mV, and their nets are solved even when they pass the screen. `view` writes the current view of a macro, the average current into each pin per operating state (one state named `default` unless `--state` names it, `-s` and the budget pick one only when a view has several) with a digest of its GDS, from a data file of `<pin> <ampere>` lines, from `--current` values or from an OpenSTA power report.

Both read the conductors and cuts as the KLayout LVS deck of the PDK derives them, except that a metal resistor or inductor stays metal and carries current (the pins of a black box stay apart across one, as in LVS), from the metal stack in `sak_tech.py`, which `ihp-sg13g2`, `ihp-sg13cmos5l`, `sky130A` and `gf180mcuD` have. The limits come from the process specification for the IHP PDKs, from the tech LEF for `sky130A` (Tj = 90 C, no limit for `li1`, which is solved but not judged) and from the design manual at 125 C for `gf180mcuD`, whose standard cells mark a pin by its label only. They write a text report and a `.lyrdb` marker database for the marker browser of KLayout.

Without `--json` the commands print a short text. With `--json` stdout holds exactly one JSON object and all other messages go to stderr, also on errors. The object has the fields `schema`, `tool`, `input` (path and modification time of every input) and `status`, and paths are given as on the command line. An error object has `status` `error`, an `error` text and the `exit_code`.
The exit codes of `sak-report.py`, `sak-gds-info.py`, `sak-run-summary.py`, `sak-job.py` and `sak-current-density.py` are `0` for clean, `1` for findings, `2` for input that is missing, unreadable, truncated or stale, and `3` for wrong usage. `sak-via-redundancy.py` reports its findings with `0`, since a single cut without room is often the right layout, and exits with `1` only with `--strict` when a reported cut has room for a second one. `sak-job.py` adds `4` for a job that is still running, so `sak-job.py wait <id> && next-step` never goes on after a timeout.
`sak-drc.py`, `sak-lvs.py` and `sak-render.py` keep their own exit codes with `--json`, and the `status` field of the JSON object carries the verdict. If the report summary contradicts the verdict of `sak-drc.py` or `sak-lvs.py`, they print an error object.
Commands that list items cap the lists at 20 entries, `--max <n>` changes the cap (`0` for no cap), and the object states `cap` and the full count. `sak-report.py --newer-than <file>` exits with `2` for a report older than `<file>` instead of reporting a stale result.

```bash
sak-drc.py --json --engine magic inverter      # DRC with Magic, JSON result on stdout
sak-report.py --json --max 0 inverter.klayout.drc/*.lyrdb
sak-job.py start -n drc -- sak-drc.py --engine klayout inverter
sak-job.py wait <id> --timeout 600
```

A Python program imports `sak_drc`, `sak_lvs` and `sak_pex` and calls `run()` with the arguments of the command. The PDK comes from the environment (`PDK`, `PDK_ROOT`, `PDKPATH`, `STD_CELL_LIBRARY`), messages go to stdout, and `SakError` is raised where the command ends without a result (`code` is its exit code).

```python
import sak_drc, sak_pex
from sak_common import SakError

try:
    result = sak_drc.run(["--engine", "klayout", "--workdir", "out", "inverter.gds"])
    print(result.clean, result.reports)
    netlist = sak_pex.run(["--mode", "3", "--workdir", "out", "inverter.gds"])  # path of the netlist
except SakError as exc:
    print(exc.code, exc)
```

### 3.2 Exit status and threads in batch jobs

A direct tool call can exit with status 0 even when it reports an error. Check the exit status and the result of the current run.

| Tool | Example with exit status 0 | How to check |
|---|---|---|
| Magic | A Tcl script fails or is missing with `magic -dnull -noconsole script.tcl`. | Run a guard script containing `if {[catch {source script.tcl} msg]} {puts stderr $msg; exit 1}`. Make sure the guard itself exists. |
| Netgen | `netgen -batch lvs` reports a mismatch. | Require a fresh report with a positive match verdict. |
| Icarus Verilog | `vvp` prints an error for a failed immediate assertion. | Use `assert (condition) else $fatal(1, "failed");`. |
| Icarus Verilog | `$stop` ends `vvp` when its input is closed. | Run `vvp -N`, which returns 1 at `$stop`. |
| KLayout | A DRC deck reports violations. | Check the items in a fresh `.lyrdb` and account for waivers. |

For the SAK wrappers, check the JSON `status` field as described in section 3.1. Give Xschem a writable home directory. It can exit silently with status 1 if it cannot create `$HOME/.xschem`.

A command started with `docker exec` keeps running in the container when its client is killed or disconnects. Set the time limit inside the container, e.g. `docker exec <container> bash -lc 'exec timeout -k 2 60 vvp -N sim'`, which sends SIGTERM after 60 s and SIGKILL 2 s later.

Two limits of a container are easy to miss:

- `--pids-limit` counts threads, not only processes. `librelane -j <n>` limits only the steps that run in parallel, while OpenROAD, the STA and KLayout use all visible CPUs, also under `--cpus`. Set their number as well, e.g. `librelane -j 2 -c OPENROAD_THREADS=2 -c STA_THREADS=2 config.json`, and `KLAYOUT_DRC_THREADS`, `KLAYOUT_XOR_THREADS` and `KLAYOUT_DENSITY_THREADS` for the KLayout steps.
- Files in a `--tmpfs` directory count towards `--memory`. Limit its size, e.g. `--tmpfs /tmp:exec,size=2g`, and write large results to a mounted directory.

To compare the results of two runs byte by byte, leave out the timestamps:

- `ngspice` raw files contain a `Date:` line. Write the vectors as text instead, e.g. `wrdata values.txt v(out)`.
- KLayout writes the time into GDS files. In Python, set `gds2_write_timestamps = False` in the `pya.SaveLayoutOptions()` passed to `layout.write()`.
- `yosys -T` leaves out the footer of the log with the run time.

`ngspice` evaluates BSIM4 and similar devices with 8 threads by default (`num_threads` in its `spinit`), and `OMP_NUM_THREADS` does not change that. To use another number, put e.g. `set num_threads=2` into the `.control` block before the analysis, or `set num_threads=1` for no extra threads.

The EM solvers do not follow the CPU quota of a container (`docker run --cpus <n>`) by themselves:

- openEMS starts threads for all visible CPUs and ignores `OMP_NUM_THREADS`, which slows it down under a quota. Pass the number to the run in Python: `FDTD.Run(sim_path, numThreads=int(os.environ.get("OMP_NUM_THREADS", 0)))`. A login shell sets `OMP_NUM_THREADS` to the quota (see section 4.1), and `0` selects the number automatically.
- `palace` and `run_palace` start one process unless `-np` is given. In a login shell, `nproc` prints the CPUs of the quota, so `OMP_NUM_THREADS=1 palace -np "$(nproc)" config.json` uses them all. Every process needs memory of its own, and Open MPI refuses more processes than the machine has CPU cores, so use a smaller number if a run stops for one of these reasons.

### 3.3 Read-only batch containers

A batch job can run with a read-only root file system and a private `/tmp`:

```bash
docker run --rm --read-only --tmpfs /tmp:exec --network none -v "$PWD":/foss/designs hpretl/iic-osic-tools:latest --skip bash -c '
    export MPLCONFIGDIR=$(mktemp -d)
    cd /foss/designs && python3 plot.py
'
```

- `exec` allows programs in `/tmp` to run, such as a simulation that Verilator built there. Files in `/tmp` are gone when the container ends, so write results to a mounted directory.
- `MPLCONFIGDIR` gives Matplotlib a writable directory for its font cache. Without it, every Python process that imports Matplotlib (also through `gdsfactory`) builds the cache again.
- Tools that write to the home directory `/headless` need a writable one, e.g. `HOME=$(mktemp -d)` for Xschem.
- `mom25d` stops at `import` with `RuntimeError: cannot cache function` when its `numba` kernels have no writable cache: set `NUMBA_CACHE_DIR=$(mktemp -d)`.

### 3.4 OpenROAD-flow-scripts with Nangate45 and ics55

The core of [OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts) (ORFS) is installed in `$TOOLS/openroad/orfs`, in the version that belongs to the `openroad` of the image. It runs without a clone, a network connection or further settings. Start it in the directory that should hold the results (`logs`, `objects`, `reports` and `results`):

```bash
make -f $TOOLS/openroad/orfs/flow/Makefile DESIGN_CONFIG=$PWD/config.mk
```

A minimal `config.mk`:

```make
DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
export DESIGN_NAME = counter
export PLATFORM = nangate45
export VERILOG_FILES = $(DIR)counter.v
export SDC_FILE = $(DIR)constraint.sdc
export CORE_UTILIZATION = 40
```

The platforms are:

- `nangate45` is the platform of the installed PDK, see `$PDK_ROOT/nangate45/README.md`. It has DRC and LVS (`make ... drc`, `make ... lvs`) and differs from the platform in the ORFS repository, which has no antenna rules in its LEF and no LVS.
- `ics55` is the platform of the installed PDK, see `$PDK_ROOT/ics55/README.md`.

The other platforms and example designs of the ORFS need a clone, see [KNOWN_ISSUES.md](KNOWN_ISSUES.md#the-openroad-flow-scripts-orfs).

## 4. Quick Launch for Designers

Download and install **Docker** for your operating system:

- [All platforms (Linux)](https://docs.docker.com/engine/install/)
- [Windows](https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe)
- [Mac with Intel Chip](https://desktop.docker.com/mac/main/amd64/Docker.dmg)
- [Mac with Apple Chip](https://desktop.docker.com/mac/main/arm64/Docker.dmg)

Note for Linux: Do not run docker commands or the start scripts as root (`sudo`)! Follow the instructions in [Post-installation steps for Linux](https://docs.docker.com/engine/install/linux-postinstall/)

The following start scripts are intended as helper scripts for local or small-scale (single instance) deployment. Consider starting the containers with a custom start script if you need to run many instances.

### 4.1 Customizing Environment

All user data is persistently placed in the directory pointed to by the environment variable `DESIGNS` (the default is `$HOME/eda/designs` for Linux/macOS and `%USERPROFILE%\eda\designs` for Windows, respectively).

If a file `.designinit` is put in this directory, it is sourced last when starting the Docker environment. In this way, users can adapt settings to their needs.

In a container with a CPU quota (`docker run --cpus <n>`), programs still see all CPUs of the host, and one thread per CPU is much slower than one per CPU of the quota. A login shell therefore sets `OMP_NUM_THREADS` and `OPENBLAS_NUM_THREADS` to the quota, rounded up, unless they already have a value. To choose the number yourself, set both, as OpenBLAS prefers its own variable. `OMP_NUM_THREADS` also changes the output of `nproc`. Commands started without a login shell do not get these defaults, so pass the values there, e.g. `docker exec -e OMP_NUM_THREADS=2 -e OPENBLAS_NUM_THREADS=2 <container> <command>`.

Commands that bypass both the entrypoint and a login shell find a user name only for UID 1000, which has an account (`designer`) in the image. With another UID, pass one with `-e USER=<name>`, or Python programs such as `gdsfactory` stop with `KeyError: 'getpwuid(): uid not found'`.

### 4.2 Using VNC and noVNC

This mode is recommended for remote operation on a separate server or if you prefer the convenience of a full desktop environment. To start it up, you can use (in a Bash/Unix shell):

```bash
./start_vnc.sh
```

On Windows, you can use the equivalent batch script (if the defaults are acceptable, it can also be started by double-clicking in Explorer):

```terminal
.\start_vnc.bat
```

You can now access the Desktop Environment through your browser at `http://localhost:<WEBSERVER_PORT>/?password=abc123`, where `abc123` is the default password. `WEBSERVER_PORT` defaults to `80` (so plain [http://localhost](http://localhost) works), except with rootless Podman — including on macOS and Windows — where it defaults to `8080`; the start scripts print the exact URL. Omit the `?password=` part to be prompted for it instead.

The browser session uses the full noVNC client, whose control bar (the small tab on the left edge) provides clipboard transfer to and from the container, fullscreen, ctrl-alt-del, and connection settings. By default the container desktop resizes to match the browser window; change "Scaling Mode" in the settings panel if you prefer a fixed resolution, and your choice is remembered.

#### 4.2.1 Variables for VNC

Both scripts will use default settings, which you can tweak by settings shell variables (`VARIABLE=default` is shown):

- `DRY_RUN` (unset by default); if set to any value (also `0`, `false`, etc.), the start scripts print all executed commands instead of running. Useful for debugging/testing or just creating "template commands" for unique setups.
- `CONTAINER_ENGINE` (auto-detected) selects the container engine CLI. `install.sh` records the engine you picked in `$HOME/.config/iic-osic-tools/env`, which the start scripts source; without that file, `docker` is used if installed, otherwise `podman`. A value set in the environment always wins (e.g. `CONTAINER_ENGINE=podman ./start_x.sh`).
- `IIC_OSIC_TOOLS_SELINUX_LABEL` (unset by default) controls the SELinux workaround on Fedora/RHEL hosts, see [5.1.1 SELinux (Fedora, RHEL and Clones)](#511-selinux-fedora-rhel-and-clones).
- `IIC_OSIC_TOOLS_NO_STARTUP_CHECK` (unset by default); if set to any value, the start scripts skip the few seconds they otherwise spend verifying that the container is still running after the start.
- `DESIGNS=$HOME/eda/designs` (`DESIGNS=%USERPROFILE%\eda\designs` for `.bat`) sets the directory that holds your design files. This directory is mounted into the container on `/foss/designs`. A relative path starts at the folder the script is called from, and the name of a Docker volume is taken as such a path. A folder that does not exist yet is created.
- `WEBSERVER_PORT=80` sets the port on which the Docker daemon will map the webserver port of the container to be reachable from localhost and the outside world. `0` disables the mapping. With rootless Podman (which cannot bind ports below 1024) the default is `8080`.
- `VNC_PORT=5901` sets the port on which the Docker daemon will map the VNC server port of the container to be reachable from localhost and the outside world. This is only required to access the UI with a different VNC client. `0` disabled the mapping.
- `DOCKER_REGISTRY="docker.io"` registry prefix used to fully qualify the image name (required for Podman, which does not resolve short names non-interactively). The prefix is skipped automatically when `DOCKER_USER` already names a registry (i.e. it contains a `.` or a `:`, or is `localhost`). Set it to `none` (the `.sh` scripts also accept `""`) to force unqualified names.
- `DOCKER_USER="hpretl"` username for the Docker Hub repository from which the images are pulled. Usually, no change is required. To pull from a private registry, either set it to the registry (e.g. `DOCKER_USER="myregistry.example.com:5000"`, optionally followed by a namespace such as `ghcr.io/hpretl`), or put the registry in `DOCKER_REGISTRY` and leave `DOCKER_USER` empty, which means the image sits at the root of the registry. Emptying it works as `DOCKER_USER=""` for the `.sh` scripts; for the `.bat` scripts `cmd` treats an empty variable as unset, so the default has to be emptied in the script itself.
- `DOCKER_IMAGE="iic-osic-tools"` Docker Hub image name to pull. Usually, no change is required.
- `DOCKER_TAG="latest"` Docker Hub image tag. By default, it pulls the latest version; this might be handy to change if you want to match a specific version set. For the nightly build, see [Using the Nightly Build](#443-using-the-nightly-build).
- `CONTAINER_USER=$(id -u)` (the current user's ID, `CONTAINER_USER=1000` for `.bat`) The user ID (and also group ID) is especially important on Linux and macOS because those are the IDs used to write files in the `DESIGNS` directory. For debugging/testing, the user and group ID can be set to `0` to gain root access inside the container.
- `CONTAINER_GROUP=$(id -g)` (the current user's group ID, `CONTAINER_GROUP=1000` for `.bat`)
- `CONTAINER_NAME="iic-osic-tools_xvnc_uid_"$(id -u)` (attaches the executing user's ID to the name on Unix, or only `CONTAINER_NAME="iic-osic-tools_xvnc` for `.bat`) is the name that is assigned to the container for easy identification. It is used to identify if a container exists and is running.
- `XKB_KEYBOARD_LAYOUT=us` sets the keyboard layout for the X server. This is necessary for KLayout shortcuts to behave propertly. E.g. you are a student at JKU using a German keyboard, you should set this to `at`.
- `XKB_KEYBOARD_VARIANT=` sets the keyboard variant for the X server. E.g. this could be set to `nodeadkeys`.

To overwrite the default settings, see [Overwriting Shell Variables](#44-overwriting-shell-variables)

### 4.3 Using a Local X-Server

This mode is recommended if the container is run on the local machine. It is significantly faster than VNC (as it renders the graphics locally), is more lightweight (no complete desktop environment is running), and integrates with the desktop (copy-paste, etc.). To start the container, run the following:

```bash
./start_x.sh
```

or

```terminal
.\start_x.bat
```

**Attention macOS users:** The X-server connection is automatically killed if there is a too-long idle period in the terminal (when this happens, it looks like a **crash** of the system). A **workaround** is to start a second terminal from the initial terminal that pops up when executing the start scripts `./start_x.sh` or `.\start_x.bat` and then start `htop` in the initial terminal. In this way, there is an ongoing display activity in the initial terminal, and as a positive side effect, the usage of the machine can be monitored. We are looking for a better long-term solution.

**Attention macOS users:** Please disable the *Enable VirtioFS accelerated directory sharing* setting available as "Beta Setting," as this will cause issues accessing the mounted drives! However, enabling the *VirtioFS* general setting works in Docker >v4.15.0!

**Attention macOS users:** On macOS the X11 mode talks to XQuartz over TCP (no local Unix socket or MIT-SHM across the Docker VM boundary), so it is bound by network round-trip latency. For redraw-heavy GUIs (e.g. KLayout, GTKWave), the VNC mode (`./start_vnc.sh`) renders inside the container and is usually noticeably faster and smoother.

#### 4.3.1 Variables for X11

The following environment variables are used for configuration:

- `DRY_RUN` (unset by default), if set to any value (also `0`, `false`, etc.), makes the start scripts print all executed commands instead of running. Useful for debugging/testing or just creating "template commands" for unique setups.
- `CONTAINER_ENGINE` (auto-detected) selects the container engine CLI. `install.sh` records the engine you picked in `$HOME/.config/iic-osic-tools/env`, which the start scripts source; without that file, `docker` is used if installed, otherwise `podman`. A value set in the environment always wins (e.g. `CONTAINER_ENGINE=podman ./start_x.sh`).
- `IIC_OSIC_TOOLS_SELINUX_LABEL` (unset by default) controls the SELinux workaround on Fedora/RHEL hosts, see [5.1.1 SELinux (Fedora, RHEL and Clones)](#511-selinux-fedora-rhel-and-clones).
- `IIC_OSIC_TOOLS_NO_STARTUP_CHECK` (unset by default); if set to any value, the start scripts skip the few seconds they otherwise spend verifying that the container is still running after the start.
- `DESIGNS=$HOME/eda/designs` (`DESIGNS=%USERPROFILE%\eda\designs` for `.bat`) sets the directory that holds your design files. This directory is mounted into the container on `/foss/designs`. A relative path starts at the folder the script is called from, and the name of a Docker volume is taken as such a path. A folder that does not exist yet is created.
- `DOCKER_REGISTRY="docker.io"` registry prefix used to fully qualify the image name (required for Podman, which does not resolve short names non-interactively). The prefix is skipped automatically when `DOCKER_USER` already names a registry (i.e. it contains a `.` or a `:`, or is `localhost`). Set it to `none` (the `.sh` scripts also accept `""`) to force unqualified names.
- `DOCKER_USER="hpretl"` username for the Docker Hub repository from which the images are pulled. Usually, no change is required. To pull from a private registry, either set it to the registry (e.g. `DOCKER_USER="myregistry.example.com:5000"`, optionally followed by a namespace such as `ghcr.io/hpretl`), or put the registry in `DOCKER_REGISTRY` and leave `DOCKER_USER` empty, which means the image sits at the root of the registry. Emptying it works as `DOCKER_USER=""` for the `.sh` scripts; for the `.bat` scripts `cmd` treats an empty variable as unset, so the default has to be emptied in the script itself.
- `DOCKER_IMAGE="iic-osic-tools"` Docker Hub image name to pull. Usually, no change is required.
- `DOCKER_TAG="latest"` Docker Hub image tag. By default, it pulls the latest version; this might be handy to change if you want to match a specific Version set. For the nightly build, see [Using the Nightly Build](#443-using-the-nightly-build).
- `CONTAINER_USER=$(id -u)` (the current user's ID, `CONTAINER_USER=1000` for `.bat`) The user ID (and also group ID) is especially important on Linux and macOS because those are the IDs used to write files in the `DESIGNS` directory.
- `CONTAINER_GROUP=$(id -g)` (the current user's group ID, `CONTAINER_GROUP=1000` for `.bat`)
- `CONTAINER_NAME="iic-osic-tools_xserver_uid_"$(id -u)` (attaches the executing user's ID to the name on Unix, or only `CONTAINER_NAME="iic-osic-tools_xserver` for `.bat`) is the name that is assigned to the container for easy identification. It is used to identify if a container exists and is running.

#### 4.3.2 macOS and Windows-specific Variables

For Windows, WSLg (the graphical subsystem for WSL) is used, which is provided by a socket file inside the container. The display number is `:0`.
For Mac, the X11 server is accessed through TCP (defaults to `host.docker.internal:0`, `host.docker.internal` resolves to the host's IP address inside the docker containers, `:0` corresponds to display 0 which corresponds to TCP port 6000.).

Normally, it should not be necessary to modify these settings, but to control the server's address, you can set the following variable:

- `DISP` is the environment variable that is copied into the `DISPLAY` variable of the container.

For TCP based connections, access control might be modified. If the executable `xauth` is in `PATH`, the startup script automatically disables access control for localhost, so the X11 server is open for connections from the container. A warning will be shown if not, and you must disable access control.

#### 4.3.3 Linux-specific Variables

For Linux, the local X11 server is accessed through a Unix socket. There are multiple variables to control:

- `XSOCK=/tmp/.X11-unix` is typically the default location for the Unix sockets. The script will probe if it exists and, if yes, mount it into the container.
- `DISP` has the same function as macOS and Windows. It is copied to the container's `DISPLAY` variable. If it is not set, the value of `DISPLAY` from the host is copied.
- `XAUTH` defines the file that holds the cookies for authentication through the socket. If it is unset, the host's `XAUTHORITY` contents are used. If those are unset too, it will use `$HOME/.Xauthority`.

When the display is SSH X11 forwarding (`ssh -X`, so `DISPLAY=localhost:N`), sshd offers it only on TCP port 6000+N of the host loopback and creates no socket in `/tmp/.X11-unix`. The script then starts the container with `--net=host` so it can reach that port. A network option already present in `DOCKER_EXTRA_PARAMS` is kept.

Docker installed as a snap (offered by the Ubuntu Server installer) runs its daemon with a private `/tmp`, so it cannot see the X11 sockets or the cookie file under the host's `/tmp`. The script detects this and writes the cookie file to `$HOME/eda` instead, which makes SSH X11 forwarding work. A local display still needs the socket in `/tmp`, so with the snap only SSH forwarding works. Install Docker CE from Docker's apt repository instead (e.g. with `install.sh`).

The defaults for these variables are tested on native X11 servers, X2Go sessions, and Wayland. The script copies and modifies the cookie from the`.Xauthority` file into a separate, temporary file. This file is then mounted into the container.

#### 4.3.4 Installing X11-Server

Everything should be ready on Linux with a desktop environment / UI (this setup has been tested on X11 and XWayland). For Windows, WSL should be updated to the latest version to provide WSLg (No additional X-Server needs to be installed, and it should be readily available on Windows 10 (from Build 19044) and Windows 11). For macOS, the installation of an X11 server is typically required. Due to the common protocol, every X11-server should work, although the following are tested:

- For macOS: [XQuartz](https://www.xquartz.org/) **Important:** Please enable *"Allow connections from network clients"* in the XQuartz preferences [CMD+","], tab *"Security"*

It is strongly recommended enabling OpenGL:

- The `start_x.sh` script will take care of that on macOS and set it according to configuration values. Only a manual restart of XQuartz is required after the script is run once (observe the output!).

### 4.4 Overwriting Shell Variables

#### 4.4.1 For the Linux/macOS Bash Scripts

There are multiple ways to configure the start scripts using Bash. Two of them are shown here. First, the variables can be set directly for each run of the script; they are not saved in the active session:

```bash
DESIGNS=/my/design/directory DOCKER_USER=another_user ./start_x.sh
```

The second variant is to set the variables in the current shell session (not persistent between shell restarts or shared between sessions):

```bash
export DESIGNS=/my/design/directory
export DOCKER_USER=another_user
./start_x.sh
```

As those variables are stored in your current shell session, you only have to set them once. After setting, you can directly run the scripts.

#### 4.4.2 For the Windows Batch Scripts

In `CMD` you can't set the variables directly when running the script. So for the `.bat` scripts, it is like the second variant for Bash scripts:

```batch
SET DESIGNS=\my\design\directory
SET DOCKER_USER=another_user
.\start_x.bat
```

#### 4.4.3 Using the Nightly Build

Besides the monthly releases on Docker Hub, a CI workflow rebuilds the image from the `next_release` branch with the newest upstream tool versions and publishes it as `ghcr.io/iic-jku/iic-osic-tools:nightly` (for `amd64` and `arm64`). It runs every night and skips nights in which nothing changed. Use it to try a fix or a tool version before the next release, not for tapeout work. The tag can change every night. The workflow runs the regression tests on both architectures against the published tag, so the tag already points to the new build while they run and stays there if they fail. The result of each night is listed under [Actions, Nightly build](https://github.com/iic-jku/IIC-OSIC-TOOLS/actions/workflows/nightly.yaml).

The start scripts need no change. Set `DOCKER_USER` to the registry and namespace, `DOCKER_TAG` to `nightly`, and give the container a name of its own (shown for `start_x`, the other start scripts work the same way):

```bash
DOCKER_USER=ghcr.io/iic-jku DOCKER_TAG=nightly CONTAINER_NAME=iic-osic-tools_xserver_nightly ./start_x.sh
```

```batch
SET DOCKER_USER=ghcr.io/iic-jku
SET DOCKER_TAG=nightly
SET CONTAINER_NAME=iic-osic-tools_xserver_nightly
.\start_x.bat
```

- Give each start script a name of its own, as the defaults do (`_xserver`, `_xvnc`, `_shell`, `_jupyter`). If a container of that name exists, the start scripts do not create a new one: the `.sh` scripts offer to restart it, the `.bat` scripts print how to, and it still runs the image it was created from (usually `latest`).
- Not every start script pulls the image when it creates a container. To move to a newer nightly, run `docker pull ghcr.io/iic-jku/iic-osic-tools:nightly` (or `podman pull`), stop and remove the container (`docker stop iic-osic-tools_xserver_nightly`, then `docker rm iic-osic-tools_xserver_nightly`), and start it again.
- To stay on one nightly build, pin its digest, e.g. `DOCKER_TAG=nightly@sha256:<digest>`. `docker images --digests` shows the digest of the pulled image.

### 4.5 Using as devcontainer

This is a new usage mode, that might fit your needs. [Devcontainers](https://code.visualstudio.com/docs/devcontainers/containers) are a great way to provide a working build environment along your own project. It is supported by the [devcontainer](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers) extension in Visual Studio Code.

#### 4.5.1 Add it to project

Create the configuration file `.devcontainer/devcontainer.json`:

```json
{
 "name": "IIC-OSIC-TOOLS",
 "image": "hpretl/iic-osic-tools-devcontainer:latest",
 "pullPolicy": "always",
 "customizations": {
  "vscode": {
   "extensions": [
    "mshr-h.veriloghdl",
    "surfer-project.surfer"
   ]
  }
 }
}
```

You can now commit the file to the repository, and all developers will be asked if they want to reopen their development in this container, all they need is Docker and VS Code.

## 5. Using the Container with

The IIC-OSIC-TOOLS are meant to be beginner friendly. If you have limited knowledge of the tools involved (Docker, Podman, etc..), we suggest you follow [4. Quick Launch for Designers](#4-quick-launch-for-designers).
For container experts, there is also support for other container engines and additional tools, see the subsections below.

### 5.1 Podman

[Podman](https://podman.io/) is a demonless, OCI compatible container engine, that supports rootless containers to contain privileges inside the container. Podman is supported as a co-equal runtime by all start scripts: they auto-detect the installed engine (preferring `docker` if both are present; override with `CONTAINER_ENGINE=podman`), so no `podman-docker` compatibility alias and no script modification is needed. The interactive installers (`install.sh`/`install.ps1`) can install Podman instead of Docker.

The start scripts automatically handle the classic Podman pitfalls:

- In rootless mode on Linux, they add `--userns=keep-id` (unless a `--userns` option is already given via `DOCKER_EXTRA_PARAMS`), so the host user launching the container is mapped to the same UID/GID inside the container, preventing access issues between the container and mounted directories from the host. On macOS and Windows the bind mount passes through the Podman machine VM, which does the ID mapping itself, so `keep-id` is not added there.
- With `keep-id`, rootless Podman cannot remap file ownership on the fly, so the first container of each image version gets an ID-mapped copy of every image layer. This copy runs without progress output, takes several minutes (5 min 24 s on an Ubuntu 24.04 host with an NVMe disk for image `latest` in 2026-10) and needs about as much disk space as the image again. Later containers of the same image reuse it. The start scripts print a notice before this step, do not interrupt it. Starting with `CONTAINER_USER=0 CONTAINER_GROUP=0` skips `keep-id` and the copy: in rootless Podman, root inside the container is the host user, so files in `DESIGNS` still belong to you, but all tools then run as root inside the container.
- Since rootless mode cannot bind host ports below 1024, `start_vnc.sh` defaults the webserver port to `8080` instead of `80` (an explicitly set `WEBSERVER_PORT` below 1024 produces a warning). This also applies on macOS and Windows, where the Podman machine VM runs rootless by default and its `rootlessport` helper enforces the same limit.
- `start_vnc.sh` passes `--sysctl net.ipv4.ip_unprivileged_port_start=0` to Podman (rootful and rootless). Docker sets this namespaced sysctl in every container by default, Podman does not — without it, the noVNC webserver (which runs as a non-root user) cannot bind port 80 *inside* the container and the VNC mode fails.
- On SELinux hosts they add `--security-opt label=disable`, see [5.1.1 SELinux (Fedora, RHEL and Clones)](#511-selinux-fedora-rhel-and-clones).

So in most cases, simply running `./start_<mode>.sh` works out of the box with Podman.

By default, the container uses [nss_wrapper](https://cwrap.org/nss_wrapper.html) to fake a passwd/group entry (`designer`) for the arbitrary UID/GID the container is started with. With Podman and `--userns=keep-id` a real passwd entry for the current user already exists inside the container, so the wrapper can optionally be disabled by setting the container environment variable `IIC_OSIC_TOOLS_DISABLE_NSSWRAPPER` (any non-empty value):

`DOCKER_EXTRA_PARAMS="-e IIC_OSIC_TOOLS_DISABLE_NSSWRAPPER=1" ./start_<mode>.sh`

As a safety net, the request is ignored (with a warning) if no passwd entry exists for the container UID, because the TigerVNC server refuses to start without one ("vncserver: I do not know who you are").

> **Note on Docker Rootless Mode:** Docker in rootless mode has known limitations with X11/Wayland socket forwarding due to UID/GID mismatches between the host and container. There is no straightforward fix for Docker rootless mode, and we therefore recommend using Podman with `--userns=keep-id` as the preferred solution for rootless container operation.

#### 5.1.1 SELinux (Fedora, RHEL and Clones)

On hosts with SELinux the container process runs as `container_t`, while bind-mounted host paths keep their host label. SELinux then denies the container access to them: the X11 socket and the Wayland socket are labelled `user_tmp_t`, and the designs directory is labelled `user_home_t`. This affects every launch mode:

| Mode | Symptom without the workaround |
| --- | --- |
| `start_x.sh` | No terminal window appears, and the container exits a few seconds after the start. |
| `start_vnc.sh` | The desktop comes up, but `/foss/designs` is inaccessible. |
| `start_jupyter.sh` | The notebook server comes up, but `/foss/designs` is inaccessible. |
| `start_shell.sh` | The shell works, but `/foss/designs` is inaccessible. (That GUI tools stay in text mode here is by design, this mode forwards no X11/Wayland socket.) |

The matching denial in `sudo ausearch -m avc -ts recent` looks like this (see [issue #352](https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/352)):

```text
avc: denied { write } for pid=23821 comm="xfce4-terminal" name="X0" dev="tmpfs" ino=39
scontext=system_u:system_r:container_t:s0:c546,c994
tcontext=unconfined_u:object_r:user_tmp_t:s0 tclass=sock_file permissive=0
```

The start scripts therefore add `--security-opt label=disable` whenever the host kernel has SELinux enabled, in enforcing as well as in permissive mode. This applies to Podman and to Docker (Docker only labels containers when the daemon runs with `"selinux-enabled": true`, but where labelling is off the option is simply a no-op), and it is skipped if `DOCKER_EXTRA_PARAMS` already carries a `--security-opt label=…` option.

This switches off SELinux **type enforcement for this one container**. Seccomp, capabilities, cgroups, the user namespace and rootless mode are unaffected, and nothing on the host is relabelled. The alternative, relabelling the mounted paths with `:z`, is not an option here: `/tmp/.X11-unix` and `/run/user/$UID` belong to the host session, relabelling them would let *any* container talk to your X server, and both live on tmpfs, so it would have to be repeated after every login.

The behavior can be changed with `IIC_OSIC_TOOLS_SELINUX_LABEL`:

| Value | Effect |
| --- | --- |
| unset (default) | Auto-detect, and add `--security-opt label=disable` on SELinux hosts. |
| set to empty | Never add a label option. |
| set to a value | Always add `--security-opt label=<value>`, e.g. `type:container_runtime_t`. |

To keep type enforcement on instead, switch the workaround off and relabel the designs directory by hand (this makes `/foss/designs` work, but **not** the X11 mode):

```bash
export IIC_OSIC_TOOLS_SELINUX_LABEL=
chcon -Rt container_file_t "$HOME/eda/designs"   # undo with: restorecon -R -v "$HOME/eda/designs"
```

Container options are fixed when a container is created, so a container created before this fix cannot pick the option up on restart. Press `r` at the prompt to remove it (or run `podman rm iic-osic-tools_xserver_uid_$(id -u)`), then start the script again to re-create it. With an older checkout, the option can be passed by hand:

```bash
DOCKER_EXTRA_PARAMS="--security-opt label=disable" ./start_x.sh
```

### 5.2 Distrobox

[Distrobox](https://distrobox.it) is a *fancy wrapper around Podman or Docker to create and start containers highly integrated with the hosts*. Like the `start_x` scripts, Distrobox manages the forwarding of X11/Wayland to the container, but allows for even more tight integration, by also forwarding the users home directory, and seamlessly integration other services like the systemd journal, D-Bus etc...
Distrobox specifically mentions that its main focus lies on integration, and not on sandboxing and security.

The IIC-OSIC-TOOLS support the usage of Distrobox, even though the usage is slightly different, compared to the start scripts. Noteably, the /headless is not the in-container-user's home directory, and /foss/designs will not be mounted. But `/home/<username>` will have full access to the users home directory.

A IIC-OSIC-TOOLS Distrobox can be started and accessed with:

`distrobox create -n iic-osic-tools -i hpretl/iic-osic-tools:latest`
`distrobox enter iic-osic-tools`

### 5.3 enroot

[enroot](https://github.com/NVIDIA/enroot) runs container images without a daemon and without root, and is common on compute clusters with Slurm. It is Linux only, and its containers have a read-only root filesystem and share the network of the host. The start scripts for Docker and Podman do not support it, use `start_enroot.sh` instead:

```bash
./start_enroot.sh shell            # interactive shell (default mode)
./start_enroot.sh shell make sim   # run one command
./start_enroot.sh x                # terminal on the local X server
./start_enroot.sh vnc              # XFCE desktop through VNC and noVNC
./start_enroot.sh jupyter          # JupyterLab
```

The first start imports the image, which downloads and unpacks several GB. The container runs in the foreground and ends with the script. The script handles the differences to Docker and Podman:

- `/headless` is a directory of the host, `$HOME/.local/share/iic-osic-tools/enroot-home/<container>`, filled from the image on the first start. Settings and `pip install --user` packages persist there. Everything else in the container is read-only, except `/foss/designs` and `/tmp`, which is a RAM disk.
- VNC and JupyterLab listen on localhost only, and get a random password or token at each start, which the script prints with the URL. From another computer, use an SSH tunnel, e.g. `ssh -L 8080:localhost:8080 <host>`.
- Each VNC session gets a free display and free ports, so several users can work on one host.

To update the image, run `enroot remove <container>` (`enroot list` shows the name) and start the script again. The home directory is kept. Move it away to get the one of the new image.

Mode `jupyter` needs an image from `2027.01` on, and stops with an error otherwise, because an older image would open JupyterLab to the whole network without a password. Mode `vnc` works with older images, but prints a warning, because its ports are then open to the network.

These variables change the defaults. `DRY_RUN`, `DESIGNS`, `DOCKER_REGISTRY`, `DOCKER_USER`, `DOCKER_IMAGE`, `DOCKER_TAG`, `XKB_KEYBOARD_LAYOUT` and `XKB_KEYBOARD_VARIANT` work as in [4.2.1](#421-variables-for-vnc), but a folder given with `DESIGNS` has to exist.

- `CONTAINER_NAME` (default e.g. `hpretl+iic-osic-tools+latest`) name of the enroot container.
- `ENROOT_IMAGE` (unset by default) path of a squashfs image to start without unpacking, e.g. one that all users of a cluster share. Create it with `enroot import -o iic-osic-tools.sqsh docker://hpretl/iic-osic-tools:latest`. Starting it needs `squashfuse`, and `fuse-overlayfs` on older enroot versions.
- `ENROOT_HOME_DIR` directory to use as `/headless`.
- `ENROOT_EXTRA_PARAMS` more options for `enroot start`, e.g. `-e PDK=sky130A`.
- `WEBSERVER_PORT`, `JUPYTER_PORT` (first free port from `8080` or `8888` on).
- `VNC_PW`, `JUPYTER_TOKEN` (random). VNC uses only the first 8 characters of the password.
- `IIC_OSIC_TOOLS_LOCALHOST_ONLY=1` set to empty to open the ports to the network. The connections are not encrypted.

On Ubuntu 24.04, enroot needs its AppArmor profile or `kernel.apparmor_restrict_unprivileged_userns=0`, see the [enroot requirements](https://github.com/NVIDIA/enroot/blob/main/doc/requirements.md).

With the Slurm plugin [pyxis](https://github.com/NVIDIA/pyxis), the entrypoint of the image does not run by default. If the tools are missing from `PATH`, start the command through a login shell, which sets them up:

```bash
srun --container-image=/shared/iic-osic-tools.sqsh --container-mounts="$HOME/eda/designs:/foss/designs" bash -lc "ngspice -b /foss/designs/sim.spice"
```

## 6. Support with Issues/Problems/Bugs

We are open to your questions about this container and are very thankful for your input! If you run into a problem, and you are sure it is a bug, please let us know by following this routine:

- Take a look at the [KNOWN_ISSUES](KNOWN_ISSUES.md) and the [RELEASE_NOTES](RELEASE_NOTES.md). Both these files can include problems that we are already aware of and maybe include a workaround.
- Check the existing [Issues](https://github.com/iic-jku/IIC-OSIC-TOOLS/issues) on GitHub and see if the problem has been reported already. If yes, please participate in the discussion and help by further collecting information.
- Is the problem in connection with the container, or rather a problem with a specific tool? If it is the second, please also check out the sources of the tool and further contact the maintainer!
- To help us fix the problem, please open an issue on GitHub and report the error. Please give us as much information as possible without being verbose, so filter accordingly. It is also fine to open an issue with very little information, we will help you to narrow down the source of the error.
- Finally, if you can exactly know how to fix the reported error, we are also happy if you open a pull request with a fix!

 Thank you for your cooperation!

## 7. Contributors

The following people contributed to IIC-OSIC-TOOLS (listed alphabetically, based on the git history):

- Adan Kvitschal
- Aquiles Viza
- Clyde Laforge
- Daniel Gerlicher
- Daniel Schultz
- Dario Quintero
- fkwilken
- Gaofeng Fan
- Georg Zachl
- Harald Pretl
- JakobRat
- Julian Schwarz
- Kareem Farid
- Manuel Moser
- Martin Jan Köhler
- Mateo Buteler
- Matt Venn
- Matt Young
- Michael Köfinger
- mixkrip
- Mohamed Kassem
- Patrick Fath
- Philippe Sauter
- Rob Taylor
- Santiago Hofwimmer
- Simon Dorrer
- Stefan Wallentowitz
- Taichi Ishitani
