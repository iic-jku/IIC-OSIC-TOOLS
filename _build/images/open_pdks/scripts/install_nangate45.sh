#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Install nangate45, the predictive FreePDK45 with the Nangate Open Cell Library
# (PDKv1.3 v2010.12, Apache-2.0), as a digital-only PDK at $PDK_ROOT/nangate45.
#
# Sources, each pinned (build arguments in the Dockerfile):
# - OpenROAD-flow-scripts (ORFS), the nangate45 platform: the LEF, GDS, CDL and
#   typical Liberty of the library, the OpenRCX rules, the layer properties and
#   the flow scripts.
# - freepdk45, the release of the library itself: the Verilog models and the
#   Liberty files of the slow and fast corner, which ORFS does not have.
#
# Kept in this repository (images/open_pdks/nangate45): the KLayout DRC and LVS
# decks, the KLayout technology, the LibreLane configuration and the antenna
# areas of the cells. nangate45_views.py repairs a few contacts of the cells and
# adds the antenna rules and areas to the LEF, the power pins to the Verilog and
# the licence of the release to the files with the old licence header.
#
# Not shipped: the DRC deck of ORFS (GPLv3, several rules switched off), its
# Magic technology and the LEF variants that ORFS does not use.

set -e
set -o pipefail

PDK="nangate45"
SCL="NangateOpenCellLibrary"
PDK_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PDK_FILES_DIR="$(cd "$PDK_SCRIPT_DIR/../nangate45" && pwd)"
TARGET_DIR="${PDK_ROOT:?PDK_ROOT is not set}/$PDK"
# Takes the place of an earlier installation only when it is complete.
PDK_DIR="$TARGET_DIR.new"

OPENROAD_FLOW_SCRIPTS_REPO_URL="${OPENROAD_FLOW_SCRIPTS_REPO_URL:-https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git}"
# No default, as it would go stale: the version bumps only change the Dockerfile.
OPENROAD_FLOW_SCRIPTS_REPO_COMMIT="${OPENROAD_FLOW_SCRIPTS_REPO_COMMIT:?is not set}"
FREEPDK45_REPO_URL="${FREEPDK45_REPO_URL:-https://foss-eda-tools.googlesource.com/third_party/freepdk45}"
FREEPDK45_REPO_COMMIT="${FREEPDK45_REPO_COMMIT:-356e90646f5ef26ea09b1ed8ce4796871403a0c7}"

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

clone_pinned() {
	# $1 URL, $2 commit, $3 target directory, further arguments: sparse paths
	local url="$1" commit="$2" dir="$3"
	shift 3
	git clone --filter=blob:none --no-checkout "$url" "$dir"
	git -C "$dir" sparse-checkout set --no-cone "$@"
	git -C "$dir" checkout --quiet "$commit"
}

echo "[INFO] Fetching the nangate45 sources."
clone_pinned "$OPENROAD_FLOW_SCRIPTS_REPO_URL" "$OPENROAD_FLOW_SCRIPTS_REPO_COMMIT" "$WORK_DIR/orfs" "/flow/platforms/nangate45/"
clone_pinned "$FREEPDK45_REPO_URL" "$FREEPDK45_REPO_COMMIT" "$WORK_DIR/freepdk45" "/LICENSE" "/NOTICE" "/Front_End/Verilog/" \
	"/Front_End/Liberty/NLDM/${SCL}_slow.lib" "/Front_End/Liberty/NLDM/${SCL}_fast.lib"

SRC="$WORK_DIR/orfs/flow/platforms/nangate45"
RELEASE="$WORK_DIR/freepdk45/Front_End"
VIEWS="$PDK_SCRIPT_DIR/nangate45_views.py"

rm -rf "$PDK_DIR"
REF="$PDK_DIR/libs.ref/$SCL"
TECH="$PDK_DIR/libs.tech"
mkdir -p "$REF"/{cdl,gds,lef,lib,verilog} "$TECH"/{techlef,openrcx}
cp -r "$PDK_FILES_DIR/libs.tech/." "$TECH/"
# Apache-2.0 asks for a copy of the NOTICE file of the release.
cp "$PDK_FILES_DIR/README.md" "$SRC/LICENSE" "$WORK_DIR/freepdk45/NOTICE" "$PDK_DIR/"

echo "[INFO] Installing $SCL."
python3 "$VIEWS" licence "$SRC/cdl/$SCL.cdl" "$REF/cdl/$SCL.cdl"
python3 "$VIEWS" gds "$SRC/gds/$SCL.gds" "$REF/gds/$SCL.gds"
python3 "$VIEWS" cell-lef "$SRC/lef/$SCL.macro.mod.lef" "$PDK_FILES_DIR/antenna_areas.txt" "$REF/lef/$SCL.lef"
python3 "$VIEWS" tech-lef "$SRC/lef/$SCL.tech.lef" "$TECH/techlef/$SCL.tech.lef"
python3 "$VIEWS" verilog "$RELEASE/Verilog/$SCL.v" "$SRC/lib/${SCL}_typical.lib" "$REF/verilog/$SCL.v"
python3 "$VIEWS" licence "$SRC/lib/${SCL}_typical.lib" "$REF/lib/${SCL}_typical.lib"
for corner in slow fast; do
	python3 "$VIEWS" corner "$corner" "$RELEASE/Liberty/NLDM/${SCL}_$corner.lib" "$SRC/lib/${SCL}_typical.lib" "$REF/lib/${SCL}_$corner.lib"
done
# Every tool in the image that reads Liberty takes .lib.gz.
gzip -9 -n "$REF"/lib/*.lib

cp "$SRC/rcx_patterns.rules" "$TECH/openrcx/nangate45_typ.rules"
cp "$SRC/FreePDK45.lyp" "$TECH/klayout/tech/nangate45.lyp"

# The ORFS platform, with links in place of the files that the PDK has. The
# fake memories (LEF and Liberty) are only of use there.
echo "[INFO] Installing the ORFS platform."
ORFS="$TECH/orfs/nangate45"
cp "$SRC"/{config.mk,cells_adders.v,cells_clkgate.v,cells_latch.v,fakeram.cfg,fakeram.tcl,fastroute.tcl,global_connect.tcl,grid_strategy-M1-M4-M7.tcl,LICENSE,make_tracks.tcl,setRC.tcl,tapcell.tcl,template_pga.cfg} "$ORFS/"
patch --fuzz=0 --no-backup-if-mismatch -d "$ORFS" -p1 < "$PDK_SCRIPT_DIR/../patches/nangate45-orfs-config.patch"
mkdir "$ORFS"/{cdl,gds,lef,lib}
cp "$SRC"/lef/fakeram45_*.lef "$ORFS/lef/"
cp "$SRC"/lib/fakeram45_*.lib "$ORFS/lib/"
ln -s "../../../../libs.ref/$SCL/cdl/$SCL.cdl" "$ORFS/cdl/"
ln -s "../../../../libs.ref/$SCL/gds/$SCL.gds" "$ORFS/gds/"
ln -s "../../../../libs.ref/$SCL/lef/$SCL.lef" "$ORFS/lef/$SCL.macro.mod.lef"
ln -s "../../../techlef/$SCL.tech.lef" "$ORFS/lef/"
for corner in typical slow fast; do
	ln -s "../../../../libs.ref/$SCL/lib/${SCL}_$corner.lib.gz" "$ORFS/lib/"
done
ln -s ../../openrcx/nangate45_typ.rules "$ORFS/rcx_patterns.rules"

# The library is Apache-2.0, but its files have the header of an older licence.
for f in $(find "$PDK_DIR" -type f); do
	{ gzip -dcf "$f" || true; } > "$WORK_DIR/text"
	if grep -aq "pursuant to a License Agreement" "$WORK_DIR/text" && ! head -n 5 "$WORK_DIR/text" | grep -q "SPDX-License-Identifier: Apache-2.0"; then
		echo "[ERROR] $f has the old licence header without the licence of the release."
		exit 1
	fi
done

{
	echo "nangate45 (FreePDK45 with the Nangate Open Cell Library, digital-only), installed by IIC-OSIC-TOOLS"
	echo "openroad-flow-scripts $OPENROAD_FLOW_SCRIPTS_REPO_URL $OPENROAD_FLOW_SCRIPTS_REPO_COMMIT (flow/platforms/nangate45, cell GDS and LEF changed, see README.md)"
	echo "freepdk45 $FREEPDK45_REPO_URL $FREEPDK45_REPO_COMMIT (Verilog, slow and fast Liberty, changed, see README.md)"
} > "$PDK_DIR/SOURCES"

chmod -R u+w,a+rX "$PDK_DIR"

# Every path of the flows must resolve, otherwise they fail late at the step
# that reads the missing file. -e follows the links.
echo "[INFO] Checking the installed views."
MISSING=0
for f in "$PDK_DIR"/{LICENSE,NOTICE,README.md} "$REF"/{cdl/$SCL.cdl,gds/$SCL.gds,lef/$SCL.lef,verilog/$SCL.v} "$REF/lib/${SCL}"_{typical,slow,fast}.lib.gz \
	"$TECH/techlef/$SCL.tech.lef" "$TECH/klayout"/{drc/nangate45.drc,lvs/nangate45.lvs} "$TECH/klayout/tech"/nangate45.{lyt,lyp,map} \
	"$TECH/librelane"/{config.tcl,tracks.info,$SCL/config.tcl} "$ORFS"/{config.mk,nangate45_orfs.drc,nangate45_orfs.lvs} "$ORFS"/*/* "$ORFS/rcx_patterns.rules"; do
	if [ ! -e "$f" ]; then
		echo "[ERROR] $f is missing."
		MISSING=1
	fi
done
if [ "$MISSING" -ne 0 ]; then
	exit 1
fi

rm -rf "$TARGET_DIR"
mv "$PDK_DIR" "$TARGET_DIR"

echo "[INFO] nangate45 PDK installed to $TARGET_DIR ($(du -sh "$TARGET_DIR" | cut -f1))."
