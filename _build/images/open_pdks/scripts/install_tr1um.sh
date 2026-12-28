#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Install the TR-1um PDK of OpenSUSI (Tokai Rika 1 um CMOS, Apache-2.0) at
# $PDK_ROOT/TR-1um (issue 509).
#
# The repository ships libs.tech (KLayout, ngspice, xschem) and libs.ref in the
# layout of the other PDKs, ready to use without an open_pdks build, so this
# copies them from the pinned commit. Not installed: the original Tokai Rika
# kit openIP62 (superseded by libs.tech, documentation in Japanese), the
# workshop data, the conversion tools and the Document folder, which stay in
# the upstream repository.

set -e
set -o pipefail

PDK="TR-1um"
PDK_DIR="$PDK_ROOT/$PDK"

TR1UM_PDK_REPO_URL="${TR1UM_PDK_REPO_URL:-https://github.com/OpenSUSI/TR-1um.git}"
TR1UM_PDK_REPO_COMMIT="${TR1UM_PDK_REPO_COMMIT:-79d27a16af76cb7105583babac93e848db430d0b}"

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

echo "[INFO] Fetching the TR-1um PDK."
SRC="$WORK_DIR/TR-1um"
git clone --filter=blob:none --no-checkout "$TR1UM_PDK_REPO_URL" "$SRC"
git -C "$SRC" sparse-checkout set --no-cone \
	"/libs.tech/" "/libs.ref/" "/LICENSE" "/README.md" "/ERRATA.md" "/TODO.md"
git -C "$SRC" checkout --quiet "$TR1UM_PDK_REPO_COMMIT"

rm -rf "$PDK_DIR"
mkdir -p "$PDK_DIR"
# -a keeps the relative symlinks of the repository (IP62LIB -> TR-1umLIB, and
# the KLayout library tr1um_os_sc_11t.gds -> ../../../libs.ref/...).
cp -a "$SRC/libs.tech" "$SRC/libs.ref" "$PDK_DIR/"
cp "$SRC/LICENSE" "$SRC/README.md" "$SRC/ERRATA.md" "$SRC/TODO.md" "$PDK_DIR/"
echo "$TR1UM_PDK_REPO_COMMIT" > "$PDK_DIR/COMMIT"
echo "TR-1um $TR1UM_PDK_REPO_URL $TR1UM_PDK_REPO_COMMIT" > "$PDK_DIR/SOURCES"

chmod -R u+w,a+rX "$PDK_DIR"

# The image ships open-source tool data only. Refuse setup files of commercial
# tools (SKILL, Virtuoso tech and display files, Calibre/SVRF runsets, Spectre
# netlists, OpenAccess), so an upstream bump cannot add them unnoticed.
VENDOR_FILES=$(find "$PDK_DIR" -type f \( -iname '*.il' -o -iname '*.ils' -o -iname '*.tf' \
	-o -iname '*.drf' -o -iname 'cds.lib' -o -iname '*.svrf' -o -iname '*.cal' -o -iname '*calibre*' \
	-o -iname '*.scs' -o -iname '*.oa' \))
if [ -n "$VENDOR_FILES" ]; then
	echo "[ERROR] Commercial tool files in the TR-1um PDK:"
	echo "$VENDOR_FILES"
	exit 1
fi

# The xschemrc, the KLayout library macro and sak-pdk expect these files.
# A path the upstream layout moves fails here instead of in the user's session.
echo "[INFO] Checking the installed views."
MISSING=0
for f in libs.tech/xschem/xschemrc \
	libs.tech/ngspice/.spiceinit libs.tech/ngspice/models/ip62_models \
	libs.tech/klayout/tech/TR-1um.lyt libs.tech/klayout/tech/TR-1um.lyp \
	libs.tech/klayout/tech/pymacros/TR-1um_libraries.lym \
	libs.tech/klayout/tech/drc/run.drc libs.tech/klayout/tech/lvs/run.lvs \
	libs.tech/klayout/tr1um-libraries/tr1um_os_sc_11t.gds \
	libs.ref/tr1um_os_sc_11t/lef/tr1um_os_sc_11t.lef \
	libs.ref/tr1um_os_sc_11t/gds/tr1um_os_sc_11t.gds; do
	if [ ! -e "$PDK_DIR/$f" ]; then
		echo "[ERROR] $PDK_DIR/$f is missing."
		MISSING=1
	fi
done
if [ "$MISSING" -ne 0 ]; then
	exit 1
fi

echo "[INFO] TR-1um PDK installed to $PDK_DIR ($(du -sh "$PDK_DIR" | cut -f1))."
