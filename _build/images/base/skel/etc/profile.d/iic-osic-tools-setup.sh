# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=dash
#
# Single source of truth for the IIC-OSIC-TOOLS shell environment.
# This file is sourced from /etc/profile (login shells) and from
# /headless/.bashrc (interactive shells); a guard prevents double init.
# Keep it parseable by dash: the login shell can be /bin/sh (Podman adds a
# passwd entry with /bin/sh for the container UID), and a syntax error aborts
# `sh -l`, which PyOPUS spawns to read the environment (pyopus/misc/env.py).

# True if directory $2 is in the list $1. The image presets PATH and PYTHONPATH.
_path_has() {
    case ":$1:" in
        *":$2:"*) return 0 ;;
    esac
    return 1
}

_path_add_tool() {
    local tool_name=$1
    local d
    for d in "$TOOLS/$tool_name" ; do
        if [ -d "${d}" ] && ! _path_has "$PATH" "${d%/}"; then
            export PATH=$PATH:${d%/}
        fi
    done
}

_path_add_tool_custom() {
    local custom_path=$1
    local d
    for d in "$TOOLS/$custom_path/" ; do
        if [ -d "${d}" ] && ! _path_has "$PATH" "${d%/}"; then
            export PATH=$PATH:${d%/}
        fi
    done
}

_path_add_tool_python() {
    local tool_name=$1
    local d
    for d in "$TOOLS/$tool_name"/local/lib/python3*/dist-packages ; do
        if [ -d "${d}" ]; then
            _pythonpath_add "${d}"
        fi
    done
}

_pythonpath_add() {
    if ! _path_has "$PYTHONPATH" "$1"; then
        export PYTHONPATH=$PYTHONPATH:$1
    fi
}

_add_resolution() {
    # $1=X, $2=Y
    # Do only in VNC mode
    if [ -n "${VNCDESKTOP+x}" ]; then
        local x=$1 y=$2
        local mline mline_trim
        # and only when resolution not yet available
        if ! xrandr 2> /dev/null | awk '{print $1}' | grep -q "${x}x${y}"; then
            mline=$(cvt "$x" "$y" 60 | grep -oP '(?<=Modeline ).*')
            mline_trim=$(echo "$mline" | sed 's/^[^"]*"[^"]*"//')
            # shellcheck disable=SC2086
            xrandr --newmode "${x}x${y}" $mline_trim
            xrandr --addmode VNC-0 "${x}x${y}"
        fi
    fi
}

if [ -z "${FOSS_INIT_DONE+x}" ]; then
    # For commands started without a shell, the image presets the values of this
    # script for the default PDK (ENV in _build/images/iic-osic-tools/Dockerfile,
    # keep the two in sync, _tests/098 compares them). Drop the presets that depend
    # on the PDK, or they would stay after `-e PDK=<other>` or `-e PDK_ROOT=<dir>`.
    [ "${PDKPATH}" = "/foss/pdks/ihp-sg13g2" ] && unset PDKPATH
    [ "${STD_CELL_LIBRARY}" = "sg13g2_stdcell" ] && unset STD_CELL_LIBRARY
    [ "${SPICE_USERINIT_DIR}" = "/foss/pdks/ihp-sg13g2/libs.tech/ngspice" ] && unset SPICE_USERINIT_DIR
    [ "${KLAYOUT_PATH}" = "/headless/.klayout:/foss/pdks/ihp-sg13g2/libs.tech/klayout:/foss/pdks/ihp-sg13g2/libs.tech/klayout/tech" ] && unset KLAYOUT_PATH

    _path_add_tool          "kactus2"
    _path_add_tool          "klayout"
    _path_add_tool_custom   "osic-multitool"

    export SAK=$TOOLS/sak
    # /usr/local/sbin is already part of the image's default PATH, so do not
    # prepend it again here (it would show up twice).
    # The tools have to come first. Distrobox puts the PATH of the host in front of
    # the one of the image, and /usr/local/bin/librelane would hide the wrapper.
    case "$PATH" in
        "$TOOLS/bin:$SAK:"*) ;;
        *) export PATH=$TOOLS/bin:$SAK:$PATH ;;
    esac

    # Seed PYTHONPATH with the interpreter's default paths so the tool-specific
    # entries appended below extend (rather than shadow) the system modules.
    PYTHONPATH=$(python3 -c "import sys; print(':'.join(x for x in sys.path if x))") && export PYTHONPATH
    _path_add_tool_python "davinci"
    _path_add_tool_python "fpga"
    _path_add_tool_python "ngspyce"
    _path_add_tool_python "openems"
    _pythonpath_add "$TOOLS/yosys/share/yosys/python3"
    _pythonpath_add "$TOOLS/klayout/pymod"
    _pythonpath_add "$TOOLS/vacask/lib/vacask/python"
    # the SAK modules (import sak_drc)
    _pythonpath_add "$SAK"
    # cocotb runner backend of xezim (import xezim_runner)
    _pythonpath_add "$TOOLS/xezim/share/cocotb"

    # Add local directories in $HOME so the user can upgrade PIP packages.
    PYTHON_VERSION=$(python3 -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')")
    export PATH=$HOME/.local/bin:$PATH
    export PYTHONPATH=$HOME/.local/lib/python${PYTHON_VERSION}/site-packages:$PYTHONPATH
    unset PYTHON_VERSION

    # shellcheck disable=SC2086
    LD_LIBRARY_PATH="${TOOLS}/klayout:${TOOLS}/ngspice/lib:${TOOLS}/iverilog/lib:${TOOLS}/openems/lib:${TOOLS}/kactus2:${TOOLS}/gtkwave/lib/$(uname -m)-linux-gnu:${TOOLS}/kepler-formal/lib:${TOOLS}/door/lib" && export LD_LIBRARY_PATH
    export EDITOR="gedit"
    # KLayout writes its settings there. The packages of the image stay available through KLAYOUT_PATH if /headless is read-only.
    export KLAYOUT_HOME="/headless/.klayout"
    if [ ! -w "$KLAYOUT_HOME" ] && [ -w "$HOME" ]; then
        export KLAYOUT_HOME="$HOME/.klayout"
    fi
    export SHELL=/bin/bash
    export UVM_HOME="${TOOLS}/verilator/share/uvm"

    # With a CPU quota (docker run --cpus), OpenMP and OpenBLAS still start one
    # thread per visible CPU, which is much slower than one per CPU of the quota.
    # Reads the limit of cgroup v2, or of v1, and changes nothing without one.
    _iic_math_threads() {
        local q='' period='' dir threads cpus
        if [ -r /sys/fs/cgroup/cpu.max ]; then
            IFS=' ' read -r q period 2>/dev/null < /sys/fs/cgroup/cpu.max || return 0
        else
            for dir in /sys/fs/cgroup/cpu /sys/fs/cgroup/cpu,cpuacct /sys/fs/cgroup/cpuacct,cpu; do
                [ -r "$dir/cpu.cfs_quota_us" ] && [ -r "$dir/cpu.cfs_period_us" ] || continue
                read -r q 2>/dev/null < "$dir/cpu.cfs_quota_us" || return 0
                read -r period 2>/dev/null < "$dir/cpu.cfs_period_us" || return 0
                break
            done
        fi
        case "$q" in ''|0*|*[!0-9]*) return 0 ;; esac
        case "$period" in ''|0*|*[!0-9]*) return 0 ;; esac
        # Rounded up. nproc obeys OMP_NUM_THREADS, so ask it without.
        threads=$(( (q - 1) / period + 1 ))
        cpus=$(env -u OMP_NUM_THREADS -u OMP_THREAD_LIMIT nproc) || return 0
        if [ "$threads" -gt 0 ] && [ "$threads" -lt "$cpus" ]; then
            export OMP_NUM_THREADS="${OMP_NUM_THREADS:-$threads}"
            export OPENBLAS_NUM_THREADS="${OPENBLAS_NUM_THREADS:-$threads}"
        fi
    }
    _iic_math_threads
    unset -f _iic_math_threads

    # A Linux VM on an Apple M4 can report sve2 without sve. LLVM then emits SVE instructions for numba code, which stops with "Illegal instruction" (kernel bug, fixed in Linux 6.12.14 and 6.14 by commit 064737920bdb, but older VMs stay in use).
    case " $(grep -m 1 '^Features' /proc/cpuinfo 2>/dev/null | tr '\t' ' ') " in
        *" sve "*) ;;
        *" sve2 "*) export NUMBA_CPU_NAME="${NUMBA_CPU_NAME:-generic}" ;;
    esac

    # LibreLane's Odb steps run `openroad -python`, which only the CMake build
    # openroad-librelane supports. The librelane wrapper in $TOOLS/bin puts it
    # first on PATH, but `python3 -m librelane` and the Python API bypass the
    # wrapper and got the Bazel-built openroad (issue #453). LibreLane reads
    # this internal variable in OpenROADStep.get_openroad_path(), re-check it
    # when bumping librelane.
    export _LLN_OVERRIDE_OPENROAD="${_LLN_OVERRIDE_OPENROAD:-${TOOLS}/openroad-librelane/bin/openroad}"

    # PyOPUS starts MPI jobs only from a directory below one listed here, and
    # without it takes $HOME alone, which leaves out the designs folder.
    export PARALLEL_MIRRORED_STORAGE="${PARALLEL_MIRRORED_STORAGE:-${DESIGNS:-/foss/designs}:$HOME:/tmp}"

    # Open MPI refuses to start as root, the default user of start_shell.sh
    if [ "$(id -u)" = 0 ]; then
        export OMPI_ALLOW_RUN_AS_ROOT="${OMPI_ALLOW_RUN_AS_ROOT:-1}"
        export OMPI_ALLOW_RUN_AS_ROOT_CONFIRM="${OMPI_ALLOW_RUN_AS_ROOT_CONFIRM:-1}"
    fi

    # Enable ngspice co-simulation with VHDL
    export CPATH="${TOOLS}/ghdl/include:${TOOLS}/ghdl/include/ghdl:${CPATH}"
    export LIBRARY_PATH="${TOOLS}/ghdl/lib:${LIBRARY_PATH}"

    # Default PDK — only set when not already provided by the user/sub-shell.
    export PDK=${PDK:-ihp-sg13g2}
    export PDKPATH=${PDKPATH:-$PDK_ROOT/$PDK}
    export SPICE_USERINIT_DIR=${SPICE_USERINIT_DIR:-$PDK_ROOT/$PDK/libs.tech/ngspice}
    export KLAYOUT_PATH=${KLAYOUT_PATH:-"/headless/.klayout:$PDKPATH/libs.tech/klayout:$PDKPATH/libs.tech/klayout/tech"}

    # Everything above follows $PDK, so the per-PDK settings below have to as
    # well: starting the container with `-e PDK=<other>` used to leave these at
    # their ihp-sg13g2 values, which pointed the standard cell library at the
    # wrong PDK. Same mapping as sak-pdk-script.sh, which switches the PDK of a
    # running session; keep the two in sync. An explicit value still wins, so a
    # custom or unpackaged library can be selected as before.
    if [ -z "${STD_CELL_LIBRARY}" ]; then
        case "$PDK" in
            sky130A|sky130B)      STD_CELL_LIBRARY="sky130_fd_sc_hd" ;;
            ihp-sg13g2)           STD_CELL_LIBRARY="sg13g2_stdcell" ;;
            ihp-sg13cmos5l)       STD_CELL_LIBRARY="sg13cmos5l_stdcell" ;;
            gf180mcuC|gf180mcuD)  STD_CELL_LIBRARY="gf180mcu_fd_sc_mcu7t5v0" ;;
            ics55)                STD_CELL_LIBRARY="ICsprout55_SC9T_BASIC_SVT" ;;
            asap7)                STD_CELL_LIBRARY="asap7sc7p5t" ;;
            TR-1um)               STD_CELL_LIBRARY="tr1um_os_sc_11t" ;;
            nangate45)            STD_CELL_LIBRARY="NangateOpenCellLibrary" ;;
            *)
                [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && \
                    echo "[WARN] No standard cell library known for PDK '$PDK', leaving STD_CELL_LIBRARY unset."
                ;;
        esac
    fi
    export STD_CELL_LIBRARY

    # gf180mcu needs GF_PDK_OPTION set, otherwise KLayout warns and assumes D.
    case "$PDK" in
        gf180mcuC) export GF_PDK_OPTION="${GF_PDK_OPTION:-C}" ;;
        gf180mcuD) export GF_PDK_OPTION="${GF_PDK_OPTION:-D}" ;;
        # digital-only PDKs without SPICE models
        ics55|nangate45) unset SPICE_USERINIT_DIR ;;
    esac

    # This gets rid of the DBUS warning
    # https://unix.stackexchange.com/questions/230238/x-applications-warn-couldnt-connect-to-accessibility-bus-on-stderr/230442#230442
    export NO_AT_BRIDGE=1

    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Final PATH variable: $PATH"
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Final PYTHONPATH variable: $PYTHONPATH"

    export FOSS_INIT_DONE=1
fi

# Ensure USER is set — gdsfactory's pydantic-settings reads it at startup.
# When the container is run with a numeric UID (--user UID:GID) without a matching
# /etc/passwd entry, the shell may not populate USER automatically.
# Without that entry (a docker exec does not inherit the entrypoint's nss_wrapper), id -un still prints the numeric UID before it fails, so the fallback stays outside the command substitution (inside it, USER became "1000\ndesigner").
if [ -z "${USER}" ]; then
    USER=$(id -un 2>/dev/null) || USER=designer
    export USER
fi

# First, check if XDG_RUNTIME_DIR is set. If not (or if it still points at
# the legacy shared /tmp/runtime-default), use a per-user directory: the XDG
# spec requires the directory to be owned by the current user with mode
# 0700, and programs like dbus-daemon verify this before using it.
if [ -z "${XDG_RUNTIME_DIR+x}" ] || [ "$XDG_RUNTIME_DIR" = "/tmp/runtime-default" ]; then
    XDG_RUNTIME_DIR="/tmp/runtime-$(id -u)"
    export XDG_RUNTIME_DIR
fi
# Second, verify if the actual directory exists, if not, create it.
if [ ! -d "$XDG_RUNTIME_DIR" ]; then
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
fi

# A Wayland socket forwarded by start_x.sh is bind-mounted at a neutral path
# (mounting it directly into the per-user XDG_RUNTIME_DIR would re-create
# that directory root-owned); link it into place.
if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -S "/tmp/host-wayland/${WAYLAND_DISPLAY}" ] \
    && [ ! -e "${XDG_RUNTIME_DIR}/${WAYLAND_DISPLAY}" ]; then
    ln -s "/tmp/host-wayland/${WAYLAND_DISPLAY}" "${XDG_RUNTIME_DIR}/${WAYLAND_DISPLAY}"
fi

# XDG_DATA_HOME is intentionally left at its spec default ($HOME/.local/share).
# It was once forced to a custom directory for a pre-installed Veryl toolchain;
# since only verylup is shipped, tools create the default directory on demand.

#----------------------------------------
# Source user configs from $DESIGNS
#----------------------------------------

if [ -n "${DESIGNS}" ] && [ -f "$DESIGNS/.designinit" ]; then
    # shellcheck source=/dev/null
    . "$DESIGNS/.designinit"
fi
