#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
set -o pipefail
export SCRIPT_DIR=$TOOLS/osic-multitool
PDK_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd /tmp || exit 1

if [ ! -d "$PDK_ROOT" ]; then
    mkdir -p "$PDK_ROOT"
fi

# Install the IHP PDKs
# SG13CMOS5L moved into the SG13G2 repository with IHP-Open-PDK#1124, so both
# PDKs are fetched here in one clone: one commit, one repo-level versions.txt,
# and both trees side by side under $PDK_ROOT. What follows below is the
# SG13G2 post-processing; the CMOS5L one lives in install_ihp_cmos5l.sh.
PDK="ihp-sg13g2"
PDK_CMOS5L="ihp-sg13cmos5l"
IHP_REPO_URL="https://github.com/iic-jku/IHP-Open-PDK.git"

# `ciel ls` creates the versions directory of a PDK family when it only lists it, which fails for users (Version.get_all_installed() in ciel/common.py of ciel 3.3.0).
# Drop this when a newer ciel lists a missing directory as empty.
mkdir -p "$PDK_ROOT/ciel/ihp-sg13/versions"

echo "[INFO] Installing the IHP PDKs."
# For now uses branch "dev" to get the latest releases
git clone --filter=blob:none --branch dev "$IHP_REPO_URL" ihp
cd ihp || exit 1
# IHP_PDK_COMMIT (see docker-bake.hcl) is the head of dev the build resolved.
# Checking it out keeps the layer and its cache key on the same commit.
if [ -n "$IHP_PDK_COMMIT" ]; then
	echo "[INFO] Checking out IHP-Open-PDK commit $IHP_PDK_COMMIT."
	git checkout "$IHP_PDK_COMMIT"
fi
git submodule update --init --recursive --filter=blob:none

# Store git hash of installed PDK version for reference. Both PDKs come from
# this one commit, so both get the same hash.
PDK_COMMIT=$(git rev-parse HEAD)

# Now move both PDKs to the proper location. They have to end up side by side:
# CMOS5L reaches into SG13G2 through relative symlinks (../../ihp-sg13g2/...)
# that resolve at $PDK_ROOT exactly as they do inside the repository, because
# a PDK directory sits one level below the repository root in both places.
for pdk in "$PDK" "$PDK_CMOS5L"; do
	if [ -d "$pdk" ]; then
		mv "$pdk" "$PDK_ROOT/$pdk"
		echo "$PDK_COMMIT" > "$PDK_ROOT/$pdk/COMMIT"
	else
		echo "[ERROR] PDK directory '$pdk' not found after clone!"
		exit 1
	fi
done

# Copy the repo-level `versions.txt` next to the PDKs (at $PDK_ROOT) so the KLayout DRC/LVS version check can find it.
# One file serves both PDKs: run_drc.py resolves it as <PDK_ROOT>/versions.txt (Path(__file__).parents[5]) for either.
# This is mandatory since commit: https://github.com/IHP-GmbH/IHP-Open-PDK/commit/d54e4a48a3d34c555a038b64a0869cd295134376
if [ -f "versions.txt" ]; then
	cp "versions.txt" "$PDK_ROOT/versions.txt"
else
	echo "[ERROR] versions.txt not found in PDK repo. KLayout DRC/LVS version check may fail."
	exit 1
fi

# Cleanup cloned repo to save space. ihp-common/ and the Makefiles that stay
# behind are the build infrastructure of the PDK repository, not part of a PDK.
cd /tmp || exit 1
rm -rf ihp

# Compile the additional Verilog-A models
echo "[INFO] Compiling Verilog-A models."
cd "$PDK_ROOT/$PDK/libs.tech/verilog-a" || exit 1
# ngspice
export PATH="$TOOLS/openvaf/bin:$PATH"
chmod +x openvaf-compile-va.sh
./openvaf-compile-va.sh --compile-model-generic
# Xyce
export PATH="$TOOLS/xyce/bin:$PATH"
chmod +x adms-compile-va.sh
./adms-compile-va.sh
if [ ! -f ../xyce/plugins/Xyce_Plugin_PSP103_VA.so ] || [ ! -f ../xyce/plugins/Xyce_Plugin_r3_cmc.so ]; then
    echo "[ERROR] ADMS model compilation for Xyce failed!"
    exit 1
fi

# Add custom bindkeys for Magic
echo "# Custom bindkeys for ICD" 		        >> "$PDK_ROOT/$PDK/libs.tech/magic/$PDK.magicrc"
echo "source $SCRIPT_DIR/iic-magic-bindkeys" 	>> "$PDK_ROOT/$PDK/libs.tech/magic/$PDK.magicrc"

# Fix KLayout netlist import templates: make m= optional for all devices
# (xschem omits m=1 when multiplicity equals the default value of 1)
# Also accept nf= as alternative to ng= for MOSFET finger count.
# CMOS5L ships its own copy of this file, so the fix lives in a shared helper
# that install_ihp_cmos5l.sh runs as well.
echo "[INFO] Fixing KLayout netlist import templates."
TEMPLATES_FILE="$PDK_ROOT/$PDK/libs.tech/klayout/python/import_netlist/ihp130_pcell_templates.py"
if [ -f "$TEMPLATES_FILE" ]; then
    python3 "$PDK_SCRIPT_DIR/fix_netlist_templates.py" "$TEMPLATES_FILE"
else
    echo "[WARN] KLayout netlist import templates not found at $TEMPLATES_FILE"
fi

# Anchor the KLayout GUI DRC/LVS run directory to the layout file. The IHP menu
# macros expand a relative run_dir against the working directory of the KLayout
# process, so the same layout writes its reports to a different place depending
# on how KLayout was started, and by default next to the GDS. The helper also
# adds a %top_cell% placeholder, so one setting such as
# ../verification/drc/%top_cell%.klayout.drc serves every cell of a project.
# CMOS5L ships its own copies of these four macros rather than symlinks, so the
# fix lives in a shared helper that install_ihp_cmos5l.sh runs as well.
echo "[INFO] Fixing the KLayout GUI DRC/LVS run directory."
python3 "$PDK_SCRIPT_DIR/fix_klayout_run_dir.py" "$PDK_ROOT/$PDK/libs.tech/klayout/tech/macros"

# The IHP PDK renamed the IO netlist to libs.ref/sg13g2_io/spice/sg13g2_io.spice,
# but libs.tech/xschem/sg13g2_tests/sg13g2_IOPad_tb.sch still includes the old
# name sg13g2_io.spi. Provide it via a symlink until the PDK is consistent again.
IO_SPICE_DIR="$PDK_ROOT/$PDK/libs.ref/sg13g2_io/spice"
if [ ! -e "$IO_SPICE_DIR/sg13g2_io.spi" ] && [ -e "$IO_SPICE_DIR/sg13g2_io.spice" ]; then
	echo "[INFO] Adding sg13g2_io.spi -> sg13g2_io.spice compatibility symlink."
	ln -s sg13g2_io.spice "$IO_SPICE_DIR/sg13g2_io.spi"
fi

# The sealring PCell stamps the PDK version into a label and obtains it by
# shelling out to `git rev-parse` inside the PDK tree. There is no .git there
# (both PDKs are moved out of the clone above), so git prints
# "fatal: not a git repository" to stderr on every sealring instantiation and the
# label ends up as "Unknown (Not a Git repo or Git not installed)". Use
# the COMMIT file both IHP installers write next to the PDK instead, keep git as
# the fallback with its stderr muted, and catch more than CalledProcessError --
# a missing git binary raises an uncaught FileNotFoundError today. CMOS5L
# symlinks this file into SG13G2, so patching it here covers both PDKs.
echo "[INFO] Fixing the sealring PDK version lookup."
UTILITY_FUNCTIONS="$PDK_ROOT/$PDK/libs.tech/klayout/python/sg13g2_pycell_lib/ihp/utility_functions.py"
if [ -f "$UTILITY_FUNCTIONS" ]; then
    python3 - "$UTILITY_FUNCTIONS" << 'PYEOF'
import re
import sys

fname = sys.argv[1]
with open(fname, 'r') as f:
    content = f.read()

if 'commit_file' in content:
    print("[INFO] Sealring PDK version lookup already patched in %s" % fname)
    sys.exit(0)

# 1. Prefer the COMMIT file written by the installer. Walk up from the module
#    towards the PDK root rather than hardcoding a depth, so this keeps working
#    for the CMOS5L symlink and if the tree is ever rearranged.
anchor = "        script_dir = os.path.dirname(script_path)\n"
lookup = anchor + """
        # The PDK is installed without its .git, so prefer the COMMIT file the
        # installer writes next to it (see install_ihp.sh).
        probe = script_dir
        for _ in range(8):
            probe = os.path.dirname(probe)
            commit_file = os.path.join(probe, "COMMIT")
            if os.path.isfile(commit_file):
                with open(commit_file) as f:
                    return f.read().strip()
"""
n_lookup = content.count(anchor)
content = content.replace(anchor, lookup)

# 2. Keep git as the fallback, but do not let it write to the console.
content, n_stderr = re.subn(
    r"(\['git', '-C', \w+, 'rev-parse', [^\]]+\])\n(\s*)\)",
    r"\1, stderr=subprocess.DEVNULL\n\2)",
    content,
)

# 3. A missing git binary raises FileNotFoundError, which is not caught today.
content, n_except = re.subn(
    r'except subprocess\.CalledProcessError:',
    'except Exception:',
    content,
)

if n_lookup and n_stderr == 2 and n_except:
    with open(fname, 'w') as f:
        f.write(content)
    print("[INFO] Fixed the sealring PDK version lookup in %s" % fname)
else:
    print("[WARN] Sealring PDK version lookup not patched in %s "
          "(already fixed upstream?)" % fname)
PYEOF
else
    echo "[WARN] KLayout PCell utility functions not found at $UTILITY_FUNCTIONS"
fi

# isolbox defaults its length and width to techparams['isolbox_defLW'] = 3u,
# while its own callback clamps both to 3.6u for the default wellwidth of 1.05u
# (callbacks/isolbox_cb.tcl). Every instantiation with default parameters
# therefore prints "WARNING: wrong width/length: using minimum ... 3.6u!!". The
# neighbouring defaults in isolbox_code.py already assume 3.6u (defA = 12.96p =
# 3.6 x 3.6, defP = 14.4u = 2 x (3.6 + 3.6)), so the tech parameter is simply
# stale. SG13G2 only: CMOS5L ships no isolbox.
echo "[INFO] Fixing the isolbox default length/width."
for tech_json in sg13g2_tech.json sg13g2_tech_mod.json; do
    TECH_JSON="$PDK_ROOT/$PDK/libs.tech/klayout/python/sg13g2_pycell_lib/$tech_json"
    if [ ! -f "$TECH_JSON" ]; then
        echo "[WARN] KLayout PCell tech parameters not found at $TECH_JSON"
    elif grep -q '"isolbox_defLW": *"3u"' "$TECH_JSON"; then
        sed -i 's/"isolbox_defLW": *"3u"/"isolbox_defLW": "3.6u"/' "$TECH_JSON"
        echo "[INFO] Set isolbox_defLW to 3.6u in $TECH_JSON"
    else
        echo "[WARN] isolbox_defLW not patched in $TECH_JSON (already fixed upstream?)"
    fi
done

# The CNI foreground booleans (dbLayerXor and friends, see ihp/geometry.py)
# consume their operands, and several PCells destroy those operands again right
# afterwards. The second destroy() is a no-op on correct geometry, but it logs a
# warning, and the ~35 lines of "Box.destroy: already destroyed!" per run bury
# the messages that matter. Demote them from Logger.warn to Logger.log, the only
# one of the three that is verbosity-gated (Logger.info still prints at the
# default verbosity of 0), so the message stays available with `klayout -d`.
# Dropping the redundant destroy() calls scattered over the PCell sources is
# upstream's to make.
# CMOS5L symlinks the whole pycell4klayout-api tree, so this covers both PDKs.
echo "[INFO] Demoting the CNI double-destroy warnings."
CNI_DIR="$PDK_ROOT/$PDK/libs.tech/klayout/python/pycell4klayout-api/source/python/cni"
if [ -d "$CNI_DIR" ]; then
    for cni_file in box ellipse path polygon text; do
        CNI_FILE="$CNI_DIR/$cni_file.py"
        if [ -f "$CNI_FILE" ] && grep -q 'pya.Logger.warn(f".*already destroyed!")' "$CNI_FILE"; then
            sed -i 's/pya\.Logger\.warn(\(f".*already destroyed!"\))/pya.Logger.log(\1)/' "$CNI_FILE"
            echo "[INFO] Demoted the double-destroy warning in $CNI_FILE"
        fi
    done
else
    echo "[WARN] CNI shape classes not found at $CNI_DIR"
fi

# Remove testing folders to save space
echo "[INFO] Removing unnecessary files to save space."
cd "$PDK_ROOT/$PDK"
find . -name "testing" -print0 | xargs -0 rm -rf

# Remove mdm files from doc folder to save space
cd "$PDK_ROOT/$PDK/libs.doc"
find . -name "*.mdm" -print0 | xargs -0 rm -rf

# Remove measurement folder to save space
rm -rf "$PDK_ROOT/$PDK/libs.doc/meas"

# Add ETH Zurich's EZ130 8T standard-cell library as libs.ref/ez130_8t, in
# SG13CMOS5L as links into SG13G2 plus its own technology LEF. This runs before
# the Liberty compression below, which then covers it as well.
bash "$PDK_SCRIPT_DIR/install_ez130.sh"

# LibreLane PAD_LIBS covers the 1.2 V core corners only, add the 1.5 V ones the
# IO library ships too. Remove once iic-jku/IHP-Open-PDK registers them in
# libs.tech/librelane/sg13g2_io/config.tcl. Runs before the compression below,
# which rewrites the added paths to .lib.gz.
python3 "$PDK_SCRIPT_DIR/fix_librelane_pad_libs.py" "$PDK_ROOT/$PDK" sg13g2_io

# gzip Liberty (.lib) files
bash "$PDK_SCRIPT_DIR/gzip_liberty.sh" "$PDK_ROOT/$PDK"

# Perform required preparation of IHP PDK for use with VACASK
echo "[INFO] Preparing IHP PDK for VACASK."
cd /tmp || exit 1

clone_vacask () {
	rm -rf "${VACASK_NAME}"
	if [ -z "${VACASK_REPO_COMMIT:-}" ]; then
		# No specific ref -> shallow clone the default branch for speed
		git clone --filter=blob:none --depth 1 "${VACASK_REPO_URL}" "${VACASK_NAME}"
		return
	fi
	# When a specific ref (branch, tag, or commit) is given try a shallow fetch of that ref.
	# Use --no-checkout so we can fetch a single ref shallowly without downloading history.
	git clone --filter=blob:none --no-checkout "${VACASK_REPO_URL}" "${VACASK_NAME}" || return 1

	# Try to fetch the exact ref shallowly. This usually works for branches and tags and
	# for commit SHAs on servers that allow fetching by SHA with depth.
	if git -C "${VACASK_NAME}" fetch --depth 1 origin "${VACASK_REPO_COMMIT}" >/dev/null 2>&1; then
		git -C "${VACASK_NAME}" checkout FETCH_HEAD
	else
		# Fallback: fetch all refs and tags, then checkout the requested ref (slower but reliable)
		git -C "${VACASK_NAME}" fetch --all --tags --prune &&
			git -C "${VACASK_NAME}" checkout "${VACASK_REPO_COMMIT}"
	fi
}

# Codeberg answers with HTTP 504 at times, so retry the clone and the checkout.
CLONE_ATTEMPTS=5
for attempt in $(seq 1 "${CLONE_ATTEMPTS}"); do
	if clone_vacask; then
		break
	fi
	if [ "${attempt}" -eq "${CLONE_ATTEMPTS}" ]; then
		echo "[ERROR] Could not clone ${VACASK_REPO_URL}"
		exit 1
	fi
	echo "[WARNING] Cloning ${VACASK_REPO_URL} failed (attempt ${attempt} of ${CLONE_ATTEMPTS}), retrying in $((attempt * 30)) s"
	sleep $((attempt * 30))
done
cd "${VACASK_NAME}" || exit 1

# The converter names the model files it converts in a hardcoded list, while
# the PDK is installed unpinned and drifts away from it in both directions: it
# drops files the list still names (sg13g2_hbt_mod_mismatch.lib, folded into
# sg13g2_hbt_mod.lib in 2026-09) and its corner files include files the list
# does not name (sg13g2_dschottky_nbl1_stat.lib), up to a whole device
# (cornerMOSCAP.lib). The list is reconciled with the PDK before the converter
# runs, and every model file that sets SWSOA globally gets the patch upstream
# only gives the MOS transistor files (shared with install_ihp_cmos5l.sh).
# Verilog-A models the PDK ships but the converter does not compile (the MoM
# capacitors cap_cmomi and cap_cmomf) are added as well.
echo "[INFO] Checking the VACASK converter against the installed PDK."
python3 "$PDK_SCRIPT_DIR/fix_sg13g2_vacask_converter.py" \
	"/tmp/${VACASK_NAME}/python/src/vacask/sg13g2tovc.py" "$PDK_ROOT/$PDK"
python3 "$PDK_SCRIPT_DIR/fix_vacask_swsoa.py" \
	"/tmp/${VACASK_NAME}/python/src/vacask/sg13g2tovc.py" "$PDK_ROOT/$PDK"
python3 "$PDK_SCRIPT_DIR/fix_vacask_netlists.py" \
	"/tmp/${VACASK_NAME}/python/src/vacask/sg13g2tovc.py"
python3 "$PDK_SCRIPT_DIR/fix_sg13g2_vacask_va.py" \
	"/tmp/${VACASK_NAME}/python/src/vacask/sg13g2tovc.py" "$PDK_ROOT/$PDK"

OPENVAF_DIR=${TOOLS}/openvaf/bin PYTHONPATH=/tmp/${VACASK_NAME}/python/src \
    python3 -m vacask.sg13g2tovc --openvaf-options --target_cpu generic
cp /tmp/${VACASK_NAME}/demo/ihp-sg13g2/.vacaskrc.toml "$PDK_ROOT/$PDK/libs.tech/vacask/.vacaskrc.toml"

# VACASK cannot set a parameter whose default depends on another one, which
# the emitter length el of the HBTs has (el=le*1e6), and xschem writes el.
echo "[INFO] Making the emitter length of the HBTs settable in VACASK."
python3 "$PDK_SCRIPT_DIR/fix_vacask_hbt_el.py" \
	"$PDK_ROOT/$PDK/libs.tech/vacask/models/sg13g2_hbt_mod.lib"

# Every file the converted models include has to exist, or a deck pulling in
# that section dies on the include even when it uses none of the devices behind
# it. Same check as in install_ihp_cmos5l.sh, see there.
echo "[INFO] Verifying the converted VACASK model includes resolve."
VACASK_MODELS="$PDK_ROOT/$PDK/libs.tech/vacask/models"
INCLUDE_MISSING=0
for model in "$VACASK_MODELS"/*.lib; do
	[ -f "$model" ] || continue
	for inc in $(sed -n 's/^[[:space:]]*include[[:space:]]*"\([^"]*\)".*/\1/p' "$model" | sort -u); do
		if [ ! -f "$(dirname "$model")/$inc" ]; then
			echo "[ERROR] $(basename "$model") includes $inc, which was not converted!"
			INCLUDE_MISSING=1
		fi
	done
done
if [ "$INCLUDE_MISSING" -ne 0 ]; then
	echo "[ERROR] The VACASK model conversion is incomplete."
	exit 1
fi
python3 "$PDK_SCRIPT_DIR/fix_vacask_netlists.py" --check "$PDK_ROOT/$PDK"

# Add the diode and MOSCAP corners to the "Add VACASK models symbol" menu
# entry, which upstream limits to MOSlv, MOShv, HBT, RES and CAP. A local
# addition, not a fix (shared with install_ihp_cmos5l.sh).
echo "[INFO] Adding the diode and MOSCAP corners to the xschem VACASK menu."
python3 "$PDK_SCRIPT_DIR/fix_xschem_vacask_menu.py" "$PDK_ROOT/$PDK" \
	cornerDIO.lib=dio_tt cornerMOSCAP.lib=moscap_tt

cd /tmp || exit 1
rm -rf "${VACASK_NAME}"

# Remove *.orig files created during PDK preparation
find "$PDK_ROOT/$PDK/libs.tech/xschem" "$PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/sym" -name "*.orig" -delete

# Remove the reference results of the gnucap model tests (almost 100 MB), the
# image has no gnucap
rm -rf "$PDK_ROOT/$PDK/libs.tech/gnucap/tests"

echo "[INFO] IHP SG13G2 PDK installation complete."
