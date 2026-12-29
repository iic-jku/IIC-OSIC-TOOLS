#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Install the core of OpenROAD-flow-scripts (ORFS) at $TOOLS/openroad/orfs: the
# Makefile, the scripts and the Nangate45 platform, about 12 MB. The whole
# repository has about 900 MB, nearly all of it are the other platforms and the
# designs (issue 107). The ics55 platform comes with its PDK and is linked.

set -e

OPENROAD_DIR="${TOOLS}/${OPENROAD_NAME}"
ORFS_DIR="$OPENROAD_DIR/orfs"

rm -rf "$ORFS_DIR"
git clone --filter=blob:none --no-checkout "$OPENROAD_FLOW_SCRIPTS_REPO_URL" "$ORFS_DIR"
git -C "$ORFS_DIR" sparse-checkout set --no-cone \
	"/LICENSE*" "/flow/Makefile" "/flow/*.mk" "/flow/scripts/" "/flow/util/" \
	"/flow/platforms/common/" "/flow/platforms/nangate45/"
git -C "$ORFS_DIR" checkout --quiet "$OPENROAD_FLOW_SCRIPTS_REPO_COMMIT"
rm -rf "$ORFS_DIR/.git"

# A sparse checkout skips a path that does not exist (any more).
for f in LICENSE_BUILD_RUN_SCRIPTS flow/Makefile flow/scripts/variables.mk flow/util/genMetrics.py \
	flow/platforms/nangate45/config.mk flow/platforms/nangate45/LICENSE; do
	if [ ! -f "$ORFS_DIR/$f" ]; then
		echo "[ERROR] $ORFS_DIR/$f is missing."
		exit 1
	fi
done

# The scripts are BSD-3-Clause and the platform is Apache-2.0, but its DRC deck
# is derived from a GPLv3 deck and comes without the license text.
cp /usr/share/common-licenses/GPL-3 "$ORFS_DIR/flow/platforms/nangate45/drc/LICENSE"

# ORFS looks for the tools here when OPENROAD_EXE, OPENSTA_EXE and YOSYS_EXE are
# not set. The targets of yosys and ics55 are in other parts of the image.
mkdir -p "$ORFS_DIR/tools/install/OpenROAD"
ln -s ../../../../bin "$ORFS_DIR/tools/install/OpenROAD/bin"
ln -s "$TOOLS/yosys" "$ORFS_DIR/tools/install/yosys"
ln -s "$PDK_ROOT/ics55/libs.tech/orfs/ics55" "$ORFS_DIR/flow/platforms/ics55"

chmod -R a+rX "$ORFS_DIR"

# For a clone of the whole repository, see KNOWN_ISSUES.md
echo "$OPENROAD_FLOW_SCRIPTS_REPO_COMMIT" > "$OPENROAD_DIR/ORFS_COMMIT"
echo "openroad-flow-scripts $OPENROAD_FLOW_SCRIPTS_REPO_COMMIT" >> "$OPENROAD_DIR/SOURCES"

echo "[INFO] ORFS core installed to $ORFS_DIR ($(du -sh "$ORFS_DIR" | cut -f1))."
