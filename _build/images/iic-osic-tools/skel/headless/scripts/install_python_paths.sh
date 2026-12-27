#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

# Register the Python module paths of the tools with the system interpreter
# through a plain .pth file in its purelib (the profile no longer generates
# PYTHONPATH): Python owns the sys.path precedence, --system-site-packages
# venvs append the paths after their own site-packages, isolated venvs never
# process them, and site.addpackage silently skips nonexistent entries. The
# lines are plain directories, nothing is executed at interpreter startup.
#
# Same paths, in the same order, that the profile used to append to
# PYTHONPATH. The pip --prefix installs follow the interpreter's major.minor,
# so purelib and version come from the same /usr/bin/python3 that will
# process the file.
py_info=$(/usr/bin/python3 -I -c 'import sys, sysconfig; print(sysconfig.get_paths()["purelib"], f"{sys.version_info.major}.{sys.version_info.minor}")')
PYPATH_PURELIB=${py_info% *}
PY_MAJOR_MINOR=${py_info#* }
PYPATH_FILE="${PYPATH_PURELIB}/iic-osic-tools.pth"

{
    echo "${TOOLS}/davinci/local/lib/python${PY_MAJOR_MINOR}/dist-packages"
    echo "${TOOLS}/fpga/local/lib/python${PY_MAJOR_MINOR}/dist-packages"
    echo "${TOOLS}/ngspyce/local/lib/python${PY_MAJOR_MINOR}/dist-packages"
    echo "${TOOLS}/openems/local/lib/python${PY_MAJOR_MINOR}/dist-packages"
    echo "${TOOLS}/yosys/share/yosys/python3"
    echo "${TOOLS}/klayout/pymod"
    echo "${TOOLS}/vacask/lib/vacask/python"
    # the SAK modules (import sak_drc)
    echo "${TOOLS}/sak"
    # cocotb runner backend of xezim (import xezim_runner)
    echo "${TOOLS}/xezim/share/cocotb"
} > "$PYPATH_FILE"

echo "[INFO] Registered tool Python paths in ${PYPATH_FILE}"
