#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

# Unlike the base install, no --ignore-installed here: (1) it would re-install
# every dependency already provided by the base image (scipy, pandas, ...) as
# a shadow copy in this layer, growing the image by several 100 MB; (2) pip
# must honour the APT-provided python3-gmsh as satisfying the gmsh
# dependency of gds2palace/setupEM — upstream gmsh ships no
# Linux-aarch64 wheel, so a forced PyPI reinstall would fail on arm64
PIP_FLAGS="--upgrade --no-cache-dir --break-system-packages"

# Nothing below reads PIP_NO_CACHE_DIR -- pip itself does: every pip option has
# a PIP_<OPTION> environment variable equivalent, so this is the same as adding
# --no-cache-dir to every pip run, including ones this script never spells out.
#
# That is the point, because the flag in PIP_FLAGS only covers the outer pip.
# It is not always handed down to the nested pip that PEP 517 build isolation
# runs to fetch a package's build dependencies. The venvs below are the clearest
# case: "python3 -m venv" bootstraps the pip bundled with CPython (24.0), which
# does not forward the flag, so building the git+ packages pulls setuptools,
# virtualenv, distlib, dulwich, numpy, ... straight into $HOME/.cache/pip. With
# HOME=/headless during the build that left ~55 MB of download residue in the
# image. An environment variable IS inherited by those nested invocations.
export PIP_NO_CACHE_DIR=1

echo "[INFO] Install EDA packages via APT"
apt-get update
# gfortran builds PyOPUS on arm64 (no PyPI wheel).
apt-get install -y \
	gfortran \
	gnuplot \
	gnuplot-x11 \
	libqhull-dev \
	potrace \
	python3-dev \
	python3-gmsh

echo "[INFO] Install EDA packages via PIP"

# Without --ignore-installed, pip must UNINSTALL a package when an EDA
# dependency needs a newer version than the visible one — and that fails for
# Debian-installed packages ("RECORD file not found"). Shadow-install those
# packages first: --ignore-installed puts a pip-managed copy into /usr/local
# that hides the Debian one, and the main install below can then upgrade it
# cleanly. Currently blinker (Debian 1.7.0, Flask needs >=1.9) and PyJWT
# (Debian 2.7.0, siliconcompiler 0.39.0 needs >=2.10.0). Add further packages here if a build fails with
# "Cannot uninstall X ... installed by debian".
pip3 install $PIP_FLAGS --ignore-installed \
	blinker \
	PyJWT

# The openEMS examples of the IHP PDKs import gds2openEMS. --no-deps, because it
# requires openEMS and CSXCAD, which come from ${TOOLS}/openems (openEMS on PyPI is
# only a placeholder that fails to build). Its other requirements come with the
# packages below. It has to stay before setupEM: both install a stackupEditor
# command, the last one wins, and the one of setupEM (for Palace) is kept.
pip3 install $PIP_FLAGS --no-deps gds2openEMS==0.12.0

# amaranth deliberately without [builtin-yosys]: that extra pulls in the
# WASM-based amaranth-yosys + wasmtime (~75 MB); amaranth uses the native
# yosys from PATH instead
#
# pyopus has a PyPI wheel for x86_64 only, pip builds it from source on arm64.
#
# ezdxf and numba are for mom25d, installed below. numba 0.68.1 needs numpy
# below 2.6, which base/scripts/70_install_from_pip.sh holds, so numba is held
# with it. Drop once a numba supports numpy 2.6, together with that hold.
# version-hold: numba
pip3 install $PIP_FLAGS \
	"amaranth==0.5.10" \
	cace==2.13.0 \
	chipify==0.2.3 \
	ciel==3.3.0 \
	cocotb==2.1.0 \
	cocotb-coverage==2.0 \
	cocotbext-ams==0.1.0 \
	cocotbext-axi==0.1.28 \
	edalize==0.6.8 \
	ezdxf==1.4.5 \
	fusesoc==2.4.7 \
	gds2palace==0.18.0 \
	gdsfactory==9.51.0 \
	gdspy==1.6.13 \
	jsonschema2md==1.7.0 \
	kpex==0.17.0 \
	kpex-plugin-elmer==0.3.1 \
	kpex-plugin-gmsh==0.4.1 \
	kpex-plugin-kqcircuits==0.5.0 \
	kpex-plugin-palace==0.5.1 \
	klayout-vector-file-export-cli==0.5 \
	lctime==0.0.26 \
	librelane==3.1.1 \
	najaeda==0.8.16 \
	numba==0.68.1 \
	prep-ic==0.2.4 \
	pygmid==1.2.12 \
	pyopus==0.17.2 \
	pyrtl==1.0.3 \
	pyuvm==5.0.0 \
	pyverilog==1.3.0 \
	qutip==5.4.0 \
	romgen==0.2.0 \
	"schemdraw[svgmath]==0.23" \
	scikit-rf==2.3.0 \
	setupEM==0.28.0 \
	setuptools-git-versioning==3.2.2 \
	siliconcompiler==0.39.2 \
	snp2le==0.2.2 \
	spicelib==1.6.5 \
	spyci==1.0.2 \
	versiontag==1.2.0

# The PyOPUS wheel holds neither the demos nor the HTML docs. Take the demos from
# the source distribution and build the docs from it: upstream's doc-demo tarball
# is not published for every release (none for 0.17.1 and 0.17.2). Sphinx and its
# theme live in a throwaway venv, HOME keeps the caches of the imported packages
# out of /headless.
echo "[INFO] Installing PyOPUS demos and documentation"
PYOPUS_VER=$(pip3 show pyopus | awk '/^Version:/{print $2}')
[ -n "$PYOPUS_VER" ] || { echo "[ERROR] pyopus not installed"; exit 1; }
PYOPUS_TMP=$(mktemp -d)
wget --no-verbose --tries=5 -O "$PYOPUS_TMP/sdist.tar.gz" \
	"https://files.pythonhosted.org/packages/source/p/pyopus/pyopus-${PYOPUS_VER}.tar.gz"
mkdir "$PYOPUS_TMP/src"
tar xzf "$PYOPUS_TMP/sdist.tar.gz" -C "$PYOPUS_TMP/src" --strip-components=1 --no-same-owner
python3 -m venv --system-site-packages "$PYOPUS_TMP/venv"
"$PYOPUS_TMP/venv/bin/pip" install sphinx sphinx_rtd_theme
(
	cd "$PYOPUS_TMP/src/docsrc"
	HOME="$PYOPUS_TMP" LC_ALL=C PYOPUS_NOGUI=1 QT_QPA_PLATFORM=offscreen \
		"$PYOPUS_TMP/venv/bin/python" -m sphinx -b html -d "$PYOPUS_TMP/doctrees" . "$PYOPUS_TMP/html"
)
mkdir -p "${TOOLS}/pyopus"
mv "$PYOPUS_TMP/src/demo" "${TOOLS}/pyopus/demo"
mv "$PYOPUS_TMP/html" "${TOOLS}/pyopus/doc"
chmod -R u=rwX,go=rX "${TOOLS}/pyopus"
rm -rf "$PYOPUS_TMP"

# The source checkout includes simulation and mask scripts omitted from the PyPI wheel.
# Register it at its final path without replacing shared dependencies, including APT's gmsh.
pip3 install $PIP_FLAGS --no-deps -e "${TOOLS}/kqcircuits/klayout_package/python"

# Keep the editable metadata and kqc entry point. Replace the startup import
# with a path that exposes only kqcircuits, leaving scripts and drc private.
python3 - "${TOOLS}/kqcircuits" <<'PY'
import base64
import csv
import hashlib
import sys
import sysconfig
from pathlib import Path

root = Path(sys.argv[1])
site = root / "site"
package = root / "klayout_package/python/kqcircuits"
lib = Path(sysconfig.get_path("purelib"))
record, = lib.glob("kqcircuits-*.dist-info/RECORD")
with record.open(newline="") as stream:
    rows = list(csv.reader(stream))
entry, = (row for row in rows if row[0].startswith("__editable__.kqcircuits-") and row[0].endswith(".pth"))
pth = lib / entry[0]
if not package.is_dir() or "__editable___kqcircuits_" not in pth.read_text():
    sys.exit("Unexpected KQCircuits editable install layout")
site.mkdir()
(site / "kqcircuits").symlink_to(package)
data = f"{site}\n".encode()
pth.write_bytes(data)
# The finder stays installed but is no longer imported. Keep pip's file list valid.
digest = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode()
entry[1:] = ["sha256=" + digest, str(len(data))]
with record.open("w", newline="") as stream:
    csv.writer(stream, lineterminator="\n").writerows(rows)
PY

# mom25d is not on PyPI: install the checkout of its tool image. pip builds it
# in the source tree, so remove what that leaves there. Its extra tri is left
# out: it names triangle (see the check below), and mom25d has its own mesher.
pip3 install $PIP_FLAGS "${TOOLS}/mom25d/Engine[chip,dxf,odb,vf]"
rm -rf "${TOOLS}/mom25d/Engine/build" "${TOOLS}/mom25d/Engine/mom25d.egg-info"

# librelane's Toolbox.get_lib_voltage() is the only Liberty reader in the flow
# that opens the file with a plain open(), so with the PDKs' LIB pointing at
# .lib.gz (see open_pdks/scripts/gzip_liberty.sh) OpenROAD.IRDropReport -- the
# LAST step of the Classic flow -- dies with
#   RuntimeError: Syntax error in liberty file on line 1.  Unexpected token:
# after synthesis, routing, RCX and post-PnR STA have all passed. Reported as
# librelane/librelane#627. The patch header explains why librelane's own
# gzopen() does not fix it (libparse reads through fileno()).
#
# The patch is deliberately NOT forgiving: if a librelane bump changes that
# function, `patch` fails and the build stops, which is the signal to re-check
# whether the fix landed upstream and this block can go.
echo "[INFO] Patching librelane get_lib_voltage() to read gzipped Liberty"
LIBRELANE_SITE=$(python3 -c 'import importlib.util as u, os; print(os.path.dirname(os.path.dirname(u.find_spec("librelane").origin)))')
LIBRELANE_TOOLBOX="${LIBRELANE_SITE}/librelane/common/toolbox.py"
[ -f "$LIBRELANE_TOOLBOX" ] || { echo "[ERROR] librelane toolbox.py not found"; exit 1; }
patch -p0 --batch -r - -d "$LIBRELANE_SITE" < /headless/scripts/patches/librelane-get-lib-voltage-gzip.patch
python3 -m py_compile "$LIBRELANE_TOOLBOX"

# librelane runs its Yosys scripts with plain python3 as soon as a pyosys
# module is importable there. A pyosys wheel has no ghdl and slang plugins and
# is not the Yosys built for the image, so make librelane prefer "yosys -y"
# (see the patch header). The wheel came in through nl2bench (fault-dft), which
# is gone, so the patch now only guards against a package pulling it in again.
# Like the patch above, it stops the build when a librelane bump changes the
# patched code.
echo "[INFO] Patching librelane to prefer the Yosys binary over the pyosys wheel"
patch -p0 --batch -r - -d "$LIBRELANE_SITE" < /headless/scripts/patches/librelane-pyosys-prefer-yosys-binary.patch
python3 -m py_compile "${LIBRELANE_SITE}/librelane/steps/pyosys.py"

# The six packages pulling in PySide6 (chipify, prep-ic, pyopus, snp2le, gds2palace, setupEM)
# only use QtWidgets/QtCore/QtGui/QtSvg, all of which live in
# PySide6-Essentials. The rest is not imported by anything in the image, so
# remove it: PySide6-Addons (Qt3D/Quick3D/Multimedia/Charts, ...) and, split off
# from Addons since 6.12, PySide6-WebEngine (~270 MB, an embedded Chromium) and
# PySide6-Pdf. Before 6.12 Addons held all three, and pip skips the two names
# that are not installed.
#
# Catch: the Essentials and Addons wheels BOTH ship the shared top-level PySide6
# files (PySide6/__init__.py, _config.py, __feature__.py, _git_pyside_version.py),
# and pip does no cross-package refcounting -- so "pip uninstall PySide6-Addons"
# also deletes the PySide6/__init__.py that Essentials still needs. That leaves
# PySide6 importable only as a namespace package with no __version__, which breaks
# matplotlib's Qt backend ("cannot import name '__version__' from 'PySide6'") and
# every GUI built on it. So force-reinstall Essentials afterwards to rewrite the
# shared files (--no-deps stops Addons from being pulled back in).
#
# The PySide6 meta-package is kept on purpose: gds2palace and setupEM depend on it
# by name, so removing it would leave their dependency unsatisfied. pip check will
# note the meta-package wants the removed wheels, which is harmless at runtime.
# Since 6.12 the .pyi stubs of the removed modules (Qt3D*, QtWebEngine*, ...) are
# shared by the meta-package and the removed wheels only, so the uninstall deletes
# them too. Reinstall the meta-package as well, or its RECORD lists files that are
# gone (test 003 checks).
echo "[INFO] Removing unused PySide6-Addons, -WebEngine and -Pdf"
# Pin the reinstall to the version already resolved above, so it cannot pull a
# newer PySide6-Essentials that mismatches the installed shiboken6.
PYSIDE6_VER=$(pip3 show PySide6-Essentials | awk '/^Version:/{print $2}')
[ -n "$PYSIDE6_VER" ] || { echo "[ERROR] PySide6-Essentials not installed"; exit 1; }
pip3 uninstall -y --break-system-packages PySide6-Addons PySide6-WebEngine PySide6-Pdf
pip3 install $PIP_FLAGS --no-deps --force-reinstall "PySide6-Essentials==${PYSIDE6_VER}" "PySide6==${PYSIDE6_VER}"

# What is left of PySide6 is still the largest Qt stack in the image, several
# times the size of the system Qt6 that the C++ tools share. Two directories of
# it are dead weight here:
#   Qt/translations (~59 MB) -- Qt's own UI translations, loaded only when an
#     application installs a QTranslator from that path; the image is English.
#   Qt/qml (~35 MB) -- QML module plugins for QtQuick. Every Qt GUI in the
#     image is widget-based, nothing loads a QML engine.
# The .so libraries are untouched, so imports keep working.
echo "[INFO] Pruning PySide6 translations and QML modules"
PYSIDE6_DIR=$(python3 -c 'import os, PySide6; print(os.path.dirname(PySide6.__file__))')
rm -rf "${PYSIDE6_DIR}/Qt/translations" "${PYSIDE6_DIR}/Qt/qml"

# setupEM requires pyvista and pyvistaqt unconditionally, but only its optional
# 3D field viewer (setupEM/field_viewer.py, the fieldViewer command) imports
# them, and only when it is opened. Their vtk wheel is ~590 MB on disk and
# ~150 MB compressed in the image. Remove the stack, KNOWN_ISSUES.md describes
# how a user gets the viewer back. pip check will report the two requirements
# of setupEM as missing. Drop this block if setupEM moves them to an extra (no
# upstream issue yet): the pip install above then no longer pulls them in.
echo "[INFO] Removing vtk and pyvista, used only by the setupEM field viewer"
pip3 uninstall -y --break-system-packages vtk pyvista pyvistaqt pyvista-validation

echo "[INFO] Install EDA packages via Cargo"

export RUSTUP_HOME=/tmp/rustup
export CARGO_HOME=/tmp/cargo
export PATH=$CARGO_HOME/bin:$PATH
rustup default stable

# Pinned with the crate@version form rather than --version: cargo accepts that
# flag only for a single crate, so a second one would break the invocation.
cargo install \
	gdscheck@0.2.3 \
	gdsfill@0.1.12 \
	--root "${TOOLS}"

# The venvs use --system-site-packages so large dependencies already in the
# system Python (numpy, scipy, pandas, ...) are not duplicated inside them;
# only packages with conflicting pins get venv-local copies
echo "[INFO] Installing CharLib"
python3 -m venv --system-site-packages /foss/tools/charlib
/foss/tools/charlib/bin/pip install --no-cache-dir \
	git+https://github.com/stineje/charlib

echo "[INFO] Installing Hdl21/vlsirtools"
python3 -m venv --system-site-packages /foss/tools/vlsirtools
# Hdl21 declares requires-python <3.13 and vlsir pins protobuf~=4.23. Both are
# untested caps: protobuf 4 crashes on import under Python 3.14 (Metaclasses with
# custom tp_new), while Hdl21 netlists fine on 3.14 with protobuf 7. Drop both
# overrides once Hdl21 and vlsir allow Python 3.14 (no upstream issue yet).
/foss/tools/vlsirtools/bin/pip install --no-cache-dir --ignore-requires-python \
	git+https://github.com/dan-fritchman/Hdl21
/foss/tools/vlsirtools/bin/pip install --no-cache-dir "protobuf>=6"

# triangle may not be used in commercial products without its author's permission, so it must not come in as a dependency, e.g. of a newer mom25d.
if find /usr/local/lib/python3*/dist-packages /foss/tools/charlib/lib /foss/tools/vlsirtools/lib -iname "triangle-*.dist-info" | grep .; then
	echo "[ERROR] The Python package triangle is installed, its license does not allow shipping it"
	exit 1
fi

# Setup Qucs-S for IHP SG13G2
echo "[INFO] Setting up Qucs-S for IHP SG13G2"
python3 "$PDK_ROOT"/ihp-sg13g2/libs.tech/qucs-s/install.py --no-model-compile --no-qucs-check

# Setup .vacaskrc.toml for IHP SG13G2
echo "[INFO] Setting up VacasK for IHP SG13G2"
cp "$PDK_ROOT"/ihp-sg13g2/libs.tech/vacask/.vacaskrc.toml /headless

echo "[INFO] Setting up Veryl toolchain"
# Run verylup setup at build time: it creates the veryl/veryl-ls proxy
# hardlinks next to verylup in $TOOLS/veryl/bin (a normal user cannot create
# them at runtime since that directory is root-owned) and installs the
# default toolchain into the XDG data dir (/headless/.local/share/veryl).
# install_links.sh later picks the proxies up into $TOOLS/bin, and the
# Dockerfile chmods the toolchain tree writable so users can update/pin
# toolchains with verylup themselves.
"${TOOLS}/veryl/bin/verylup" setup

echo "[INFO] Install EDA packages via GEM"
gem install \
	rggen:0.36.1 \
	rggen-verilog:0.14.0 \
	rggen-vhdl:0.13.0 \
	rggen-veryl:0.8.0

# Drop the Rust toolchain and registry cache so they don't bloat the image.
# This must stay at the END of this script: RUSTUP_HOME/CARGO_HOME remain
# exported above, and any later build step that merely probes cargo/rustc
# (Ubuntu's rustup proxies) re-creates $RUSTUP_HOME/settings.toml.
rm -rf "$RUSTUP_HOME" "$CARGO_HOME"

echo "[INFO] EDA package installation completed"

echo "[INFO] Removing build dependencies"
apt-get purge -y libqhull-dev python3-dev
apt-get autoremove -y
rm -rf /var/lib/apt/lists/*

echo "[INFO] Removing bundled Python package test suites"
find /usr/local/lib/python3*/dist-packages \
	/foss/tools/charlib/lib /foss/tools/vlsirtools/lib \
	-type d \( -name tests -o -name test \) -prune -exec rm -rf {} +

# Belt and braces: PIP_NO_CACHE_DIR above should keep this empty, but a tool
# invoking pip with its own environment could still populate it, and the cache
# is pure build residue that must not reach the image. HOME is /headless for
# the whole build, so that is the only cache pip can write.
echo "[INFO] Removing pip download cache"
rm -rf "${HOME:-/headless}/.cache/pip"
