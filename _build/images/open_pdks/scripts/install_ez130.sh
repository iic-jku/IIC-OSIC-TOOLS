#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Install ETH Zurich's EZ130 8T standard-cell library into the IHP SG13G2 PDK,
# next to sg13g2_stdcell as libs.ref/ez130_8t, and make it available in the
# IHP SG13CMOS5L PDK as libs.ref/ez130_8t too (see the end of this script).
#
# The archive is pinned by URL and SHA-256 (see the EZ130_* build arguments in
# the Dockerfile), so a re-published or renamed file fails the build instead
# of silently changing the image. Landing page: https://iip.ethz.ch/ez-library/
#
# Both PDKs also get the autorun macro ez130_8t.lym (from ../ez130), which
# registers the cells as a KLayout library for the Instance dialog.
#
# EZ130_MIRROR_URL is tried only when the download from EZ130_URL fails, because
# the ETH server is a single host and a nightly failed on its outage (issue 420).
# A checksum mismatch does not switch to the mirror, it fails the build.
#
# The archive ships its own technology LEFs (ez130_sg13g2_tech.lef and
# ez130_sg13cmos5l_tech.lef, derived from the IHP ones with changed routing
# pitches/offsets). Use those with the cell LEF, not the stock *_tech.lef.
#
# Liberty compression is left to gzip_liberty.sh, which install_ihp.sh runs
# over the whole PDK after this script.

set -e
set -o pipefail

PDK="ihp-sg13g2"
PDK_CMOS5L="ihp-sg13cmos5l"
LIB_NAME="ez130_8t"
EZ130_URL="${EZ130_URL:-https://iis-people.ee.ethz.ch/~iisdatasets/iip/ezlib/ihp130_8t/v1p1/ez130_8t_v1p1.zip}"
EZ130_MIRROR_URL="${EZ130_MIRROR_URL:-https://github.com/osic-tools/ez130-mirror/releases/download/v1p1/ez130_8t_v1p1.zip}"
EZ130_SHA256="${EZ130_SHA256:-4c072bae2089f13d258f7c8a9b2bdb4e74002791cc30be89f6d2beac3069d517}"
TARGET_DIR="$PDK_ROOT/$PDK/libs.ref/$LIB_NAME"
CMOS5L_DIR="$PDK_ROOT/$PDK_CMOS5L/libs.ref/$LIB_NAME"
CMOS5L_TECH_LEF="ez130_sg13cmos5l_tech.lef"
KLAYOUT_MACRO="$(cd "$(dirname "$0")/.." && pwd)/ez130/libs.tech/klayout/tech/pymacros/$LIB_NAME.lym"
PYMACROS_DIR="libs.tech/klayout/tech/pymacros"

if [ ! -d "$PDK_ROOT/$PDK/libs.ref" ]; then
	echo "[ERROR] $PDK_ROOT/$PDK/libs.ref not found, install the IHP PDK first."
	exit 1
fi
if [ ! -f "$KLAYOUT_MACRO" ]; then
	echo "[ERROR] $KLAYOUT_MACRO not found."
	exit 1
fi

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

DOWNLOADED=0
for URL in "$EZ130_URL" "$EZ130_MIRROR_URL"; do
	echo "[INFO] Downloading the EZ130 8T library from $URL"
	if wget --no-verbose --tries=3 --timeout=60 -O "$WORK_DIR/ez130.zip" "$URL"; then
		DOWNLOADED=1
		break
	fi
	echo "[WARNING] Download from $URL failed."
done
if [ "$DOWNLOADED" -ne 1 ]; then
	echo "[ERROR] Could not download the EZ130 8T library from any source."
	exit 1
fi
echo "$EZ130_SHA256  $WORK_DIR/ez130.zip" | sha256sum -c -

unzip -q "$WORK_DIR/ez130.zip" -d "$WORK_DIR/extract"

# The archive has a single versioned top-level directory (ez130_8t_v1p1/).
shopt -s nullglob
SRC_DIRS=("$WORK_DIR"/extract/*/)
shopt -u nullglob
if [ "${#SRC_DIRS[@]}" -ne 1 ] || [ ! -f "${SRC_DIRS[0]}lef/$LIB_NAME.lef" ]; then
	echo "[ERROR] Unexpected EZ130 archive layout, expected <dir>/lef/$LIB_NAME.lef."
	exit 1
fi

rm -rf "$TARGET_DIR"
cp -r "${SRC_DIRS[0]%/}" "$TARGET_DIR"

# The archive stores files as 0600 and directories as 0500, which would leave
# the library unreadable for the container user and undeletable for later
# cleanup steps.
chmod -R u+w,a+rX "$TARGET_DIR"
install -D -m 644 "$KLAYOUT_MACRO" "$PDK_ROOT/$PDK/$PYMACROS_DIR/$LIB_NAME.lym"

echo "[INFO] EZ130 8T library installed to $TARGET_DIR"

# SG13CMOS5L uses the same front end as SG13G2: IHP's own sg13cmos5l_stdcell
# differs from sg13g2_stdcell only in the cell name prefix (Liberty, LEF, CDL
# and Verilog). The EZ130 cells use Metal1 only and their names carry no PDK,
# so every view applies to CMOS5L unchanged except the technology LEF, whose
# metal stack is M1-M4-TM1. CMOS5L therefore gets a directory of relative
# symlinks into the SG13G2 copy, the way the PDK borrows sg13g2_sram, with lef/
# holding the CMOS5L technology LEF and a link to the cell LEF. Each PDK keeps
# only the technology LEF of its own metal stack.
if [ ! -d "$PDK_ROOT/$PDK_CMOS5L/libs.ref" ]; then
	echo "[WARNING] $PDK_ROOT/$PDK_CMOS5L/libs.ref not found, EZ130 8T not added to $PDK_CMOS5L."
	exit 0
fi
if [ ! -f "$TARGET_DIR/lef/$CMOS5L_TECH_LEF" ]; then
	echo "[ERROR] $CMOS5L_TECH_LEF missing in the EZ130 archive."
	exit 1
fi

rm -rf "$CMOS5L_DIR"
mkdir -p "$CMOS5L_DIR/lef"
# A PDK directory sits right below $PDK_ROOT, so ../../../$PDK reaches the
# SG13G2 tree from libs.ref/ez130_8t/, as the PDK's own links do.
REL_TARGET="../../../$PDK/libs.ref/$LIB_NAME"
shopt -s nullglob dotglob
for entry in "$TARGET_DIR"/*; do
	name=$(basename "$entry")
	[ "$name" = "lef" ] && continue
	ln -s "$REL_TARGET/$name" "$CMOS5L_DIR/$name"
done
for lef in "$TARGET_DIR"/lef/*.lef; do
	name=$(basename "$lef")
	case "$name" in
		ez130_sg13g2_tech.lef) ;;
		"$CMOS5L_TECH_LEF") mv "$lef" "$CMOS5L_DIR/lef/$name" ;;
		*) ln -s "../$REL_TARGET/lef/$name" "$CMOS5L_DIR/lef/$name" ;;
	esac
done
shopt -u nullglob dotglob

BROKEN=$(find "$CMOS5L_DIR" -xtype l)
if [ -n "$BROKEN" ]; then
	echo "[ERROR] Broken EZ130 links in $PDK_CMOS5L:"
	echo "$BROKEN"
	exit 1
fi
install -D -m 644 "$KLAYOUT_MACRO" "$PDK_ROOT/$PDK_CMOS5L/$PYMACROS_DIR/$LIB_NAME.lym"

echo "[INFO] EZ130 8T library linked into $CMOS5L_DIR"
