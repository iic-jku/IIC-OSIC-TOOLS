#!/bin/bash
# SPDX-FileCopyrightText: 2024-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check Python packages and tool module path registration.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ERR=0

if ! python "$DIR/pkgs.py" 
then
    echo "[ERROR] Test <Loading Python-packages> FAILED."
    ERR=1
else
    echo "[INFO] Test <Loading Python-packages> passed."
fi

if ! python "$DIR/pyside6_files.py"
then
    echo "[ERROR] Test <PySide6 installation complete> FAILED."
    ERR=1
else
    echo "[INFO] Test <PySide6 installation complete> passed."
fi

if ! /foss/tools/charlib/bin/python -c "import charlib"
then
    echo "[ERROR] Test <Loading charlib> FAILED."
    ERR=1
else
    echo "[INFO] Test <Loading charlib> passed."
fi

# A bare "import charlib" passes even when CharLib is unusable, so exercise the
# PySpice API it actually needs. This catches the venv's pinned PySpice fork
# being shadowed by the system PySpice on a caller-supplied PYTHONPATH (which
# the charlib wrapper unsets, see install_links.sh).
if ! charlib_pyspice=$(env -u PYTHONPATH /foss/tools/charlib/bin/python -c \
    "import PySpice
assert PySpice.__file__.startswith('/foss/tools/charlib/'), PySpice.__file__
PySpice.Circuit('t')" 2>&1)
then
    echo "[ERROR] Test <charlib PySpice API> FAILED: ${charlib_pyspice}"
    ERR=1
else
    echo "[INFO] Test <charlib PySpice API> passed."
fi

# The charlib on PATH must be the wrapper that unsets PYTHONPATH, not a bare
# symlink into the venv (see install_links.sh).
if ! grep -q "unset PYTHONPATH" "$(command -v charlib)" 2>/dev/null
then
    echo "[ERROR] Test <charlib PYTHONPATH wrapper> FAILED."
    ERR=1
else
    echo "[INFO] Test <charlib PYTHONPATH wrapper> passed."
fi

# The tool module paths are registered with the system interpreter by a .pth
# file (skel/headless/scripts/install_python_paths.sh), not by a generated
# PYTHONPATH. Two fresh child shells (FOSS_INIT_DONE and PYTHONPATH unset)
# check:
#   - sourcing the profile leaves PYTHONPATH unset, the tool packages import
#     without it, a synthetic PYTHONUSERBASE marker is seen by a normal
#     python3 (user site) but not by `python3 -s`, and an isolated venv only
#     imports the tool paths once reconfigured with --system-site-packages,
#   - a caller-provided PYTHONPATH comes back verbatim.
if ! marker_dir=$(mktemp -d); then
    echo "[ERROR] Test <profile PYTHONPATH .pth> FAILED: mktemp failed."
    ERR=1
else
    pth_status=0
    pyver=$(python3 -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')")
    mkdir -p "$marker_dir/lib/python${pyver}/site-packages/iic_pth_marker" \
             "$marker_dir/designs"
    : > "$marker_dir/lib/python${pyver}/site-packages/iic_pth_marker/__init__.py"
    if ! pth_fail=$(env -u FOSS_INIT_DONE -u PYTHONPATH \
            PYTHONUSERBASE="$marker_dir" DESIGNS="$marker_dir/designs" bash -ec '
                . /etc/profile.d/iic-osic-tools-setup.sh > /dev/null
                if [ -n "${PYTHONPATH+x}" ]; then
                    echo "profile set PYTHONPATH to: ${PYTHONPATH}"
                    exit 1
                fi
                python3 -c "import ngspyce, openEMS, pyopus, sak_drc" 2>&1 || {
                    echo "tool imports failed"
                    exit 1
                }
                if python3 -s -c "import iic_pth_marker" 2>/dev/null; then
                    echo "python3 -s saw the user-site marker"
                    exit 1
                fi
                if ! python3 -c "import iic_pth_marker" 2>/dev/null; then
                    echo "normal python3 did not see the user-site marker"
                    exit 1
                fi
                python3 -m venv --without-pip "$PYTHONUSERBASE/venv"
                "$PYTHONUSERBASE/venv/bin/python" -c "import importlib.util, sys; assert importlib.util.find_spec(sys.argv[1]) is None, sys.argv[1]" ngspyce
                python3 -m venv --without-pip --system-site-packages "$PYTHONUSERBASE/venv"
                "$PYTHONUSERBASE/venv/bin/python" -c "import ngspyce" || {
                    echo "venv with --system-site-packages cannot import ngspyce"
                    exit 1
                }' 2>&1); then
        echo "[ERROR] Test <profile PYTHONPATH .pth> FAILED: ${pth_fail}"
        pth_status=1
    fi
    if ! pth_fail=$(env -u FOSS_INIT_DONE PYTHONPATH=/iic-test-caller-path \
            DESIGNS="$marker_dir/designs" bash -ec '
                . /etc/profile.d/iic-osic-tools-setup.sh > /dev/null
                [ "${PYTHONPATH-}" = "/iic-test-caller-path" ] || {
                    echo "profile changed the caller PYTHONPATH to: ${PYTHONPATH-}"
                    exit 1
                }' 2>&1); then
        echo "[ERROR] Test <profile PYTHONPATH .pth> FAILED: ${pth_fail}"
        pth_status=1
    fi
    rm -rf "$marker_dir"
    if [ "$pth_status" -eq 0 ]; then
        echo "[INFO] Test <profile PYTHONPATH .pth> passed."
    fi
    ERR=$((ERR + pth_status))
fi

# gdsfill is no longer a Python package: the image installs the Rust
# implementation via cargo (see install_eda.sh), so it is covered here as a CLI
# instead of as an import.
if ! gdsfill --help > /dev/null 2>&1
then
    echo "[ERROR] Test <gdsfill CLI> FAILED."
    ERR=1
else
    echo "[INFO] Test <gdsfill CLI> passed."
fi

if ! /foss/tools/vlsirtools/bin/python -c "import hdl21"
then
    echo "[ERROR] Test <Loading hdl21> FAILED."
    ERR=1
else
    echo "[INFO] Test <Loading hdl21> passed."
fi

# install_eda.sh removes the vtk wheel, which setupEM declares but needs only
# for its field viewer. setupEM itself must still import without it.
if ! QT_QPA_PLATFORM=offscreen python -c \
    "import importlib.util, setupEM.setupEM
assert importlib.util.find_spec('vtkmodules') is None, 'vtk wheel is installed'"
then
    echo "[ERROR] Test <setupEM without vtk> FAILED."
    ERR=1
else
    echo "[INFO] Test <setupEM without vtk> passed."
fi

# Clean up log file created by najaeda import
rm -f naja_perf.log

exit $ERR
