#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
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

# Post-processing of the CMOS5L PDK. install_ihp.sh installs both IHP PDK
# trees from the single IHP-Open-PDK repository (IHP-Open-PDK#1124) and writes
# their COMMIT files, so this script only prepares the CMOS5L one. It has to
# run after install_ihp.sh: CMOS5L reaches into SG13G2 through relative
# symlinks (pycell code, xschem libraries, the SRAM Liberty files, the
# thick-oxide standard cells), and its Verilog-A sources for psp103, r3_cmc
# and mosvar are symlinks into SG13G2 as well.
PDK="ihp-sg13cmos5l"

if [ ! -d "$PDK_ROOT/$PDK" ]; then
    echo "[ERROR] IHP SG13CMOS5L PDK not found at $PDK_ROOT/$PDK."
    echo "[ERROR] Please run install_ihp.sh first, it installs both IHP PDKs."
    exit 1
fi
if [ ! -d "$PDK_ROOT/ihp-sg13g2" ]; then
    echo "[ERROR] IHP SG13G2 PDK not found at $PDK_ROOT/ihp-sg13g2."
    echo "[ERROR] CMOS5L symlinks into it, so both have to be installed."
    exit 1
fi

echo "[INFO] Preparing the IHP SG13CMOS5L PDK."

# Add custom bindkeys for Magic
echo "# Custom bindkeys for ICD" 		        >> "$PDK_ROOT/$PDK/libs.tech/magic/$PDK.magicrc"
echo "source $SCRIPT_DIR/iic-magic-bindkeys" 	>> "$PDK_ROOT/$PDK/libs.tech/magic/$PDK.magicrc"

# Fix KLayout netlist import templates (make m= optional, accept nf= for ng=).
# CMOS5L ships its own copy of ihp130_pcell_templates.py rather than a symlink
# into SG13G2, so install_ihp.sh's patch does not reach it and it has to be
# applied here too. Shared helper, same fix for both PDKs.
echo "[INFO] Fixing KLayout netlist import templates."
TEMPLATES_FILE="$PDK_ROOT/$PDK/libs.tech/klayout/python/import_netlist/ihp130_pcell_templates.py"
if [ -f "$TEMPLATES_FILE" ]; then
	python3 "$PDK_SCRIPT_DIR/fix_netlist_templates.py" "$TEMPLATES_FILE"
else
	echo "[WARN] KLayout netlist import templates not found at $TEMPLATES_FILE"
fi

# Anchor the KLayout GUI DRC/LVS run directory to the layout file, and add the
# %top_cell% placeholder. CMOS5L ships its own copies of the DRC and LVS menu
# macros and their options dialogs rather than symlinks into SG13G2, so
# install_ihp.sh's patch does not reach them. Shared helper, same fix for both
# PDKs, see install_ihp.sh for what it does and why.
echo "[INFO] Fixing the KLayout GUI DRC/LVS run directory."
python3 "$PDK_SCRIPT_DIR/fix_klayout_run_dir.py" "$PDK_ROOT/$PDK/libs.tech/klayout/tech/macros"

# Remove testing folders to save space
echo "[INFO] Removing unnecessary files to save space."
cd "$PDK_ROOT/$PDK"
find . -name "testing" -print0 | xargs -0 rm -rf

# Remove *.orig files created during PDK preparation
find "$PDK_ROOT/$PDK/libs.tech/xschem" -name "*.orig" -delete

# Rebuild the Verilog-A models for ngspice, the same way install_ihp.sh does
# for SG13G2: in-image and with --compile-model-generic, so the resulting OSDI
# runs on any host CPU. Until 2026-10 the PDK repo shipped cap_cmomi and
# cap_cmomf prebuilt, from whoever committed them (unknown OpenVAF version and
# target CPU), so prebuilt objects are not trustworthy for the image.
# The PDK's own openvaf-compile-va.sh builds every object CMOS5L needs -- its
# own cap_cmomi and cap_cmomf, plus psp103, psp103_nqs, r3_cmc and mosvar from
# the SG13G2 sources the symlinks in libs.tech/verilog-a point at. There are no
# OSDI symlinks into SG13G2 any more, so nothing here can rely on
# install_ihp.sh having produced them.
# NOTE: this is the ngspice copy in libs.tech/ngspice/osdi. The VACASK copies in
# libs.tech/vacask/osdi are built separately further down.
echo "[INFO] Compiling Verilog-A models."
export PATH="$TOOLS/openvaf/bin:$PATH"
VA_DIR="$PDK_ROOT/$PDK/libs.tech/verilog-a"
NGSPICE_OSDI_DIR="$PDK_ROOT/$PDK/libs.tech/ngspice/osdi"

# Drop the prebuilt objects first: openvaf-compile-va.sh does not set -e, so
# without this the check below would happily pass on the stale shipped files.
# Only real files, so a symlink into SG13G2 -- should the PDK ever go back to
# borrowing an object -- is left for the check below to judge.
# The PDK stopped shipping the directory (IHP-Open-PDK dev, 2026-10), and
# openvaf-compile-va.sh creates it, so it may be absent here.
if [ -d "$NGSPICE_OSDI_DIR" ]; then
	find "$NGSPICE_OSDI_DIR" -maxdepth 1 -type f -name '*.osdi' -delete
fi
cd "$VA_DIR" || exit 1
chmod +x openvaf-compile-va.sh
./openvaf-compile-va.sh --compile-model-generic

# Verify every OSDI object the PDK's own .spiceinit loads is there. Since the
# compile script and .spiceinit are both PDK-side, this is the completeness
# gate: it follows the PDK when it gains a device instead of naming the models
# here (cap_cmomf arrived that way in 2026-08). -f follows symlinks, so a
# dangling one is caught too. A missing object makes every ngspice run using
# that device fail at load time, which is worth failing the build for rather
# than shipping.
SPICEINIT="$PDK_ROOT/$PDK/libs.tech/ngspice/.spiceinit"
OSDI_MISSING=0
if [ -f "$SPICEINIT" ]; then
	for osdi_name in $(grep -o '[A-Za-z0-9_]*\.osdi' "$SPICEINIT" | sort -u); do
		if [ ! -f "$NGSPICE_OSDI_DIR/$osdi_name" ]; then
			echo "[ERROR] $osdi_name is loaded by .spiceinit but missing in $NGSPICE_OSDI_DIR!"
			OSDI_MISSING=1
		fi
	done
else
	echo "[ERROR] $SPICEINIT not found, cannot verify the OSDI objects ngspice loads."
	OSDI_MISSING=1
fi
if [ "$OSDI_MISSING" -ne 0 ]; then
	exit 1
fi

# Perform required preparation of IHP CMOS5L PDK for use with VACASK.
# Upstream's sg13cmos5ltovc.py does all of it (requested as
# https://codeberg.org/arpadbuermen/VACASK/issues/94): it converts the ngspice
# models, compiles cap_cmomi.va to OSDI, symlinks in the SG13G2 OSDI objects,
# writes .vacaskrc.toml and patches the xschem symbols and xschemrc.
# Needs VACASK >= b9ca96e, which keeps the conversion of the models CMOS5L
# symlinks from SG13G2 inside the CMOS5L tree and makes cap_cmomi's feed
# default a literal, so it stays overridable (regression test 029).
#
# The converter names the devices it handles in two hardcoded lists, while the
# PDK is installed unpinned and grows devices between VACASK releases, so the
# lists are completed from the PDK before it runs (see the helper for what that
# costs when it is not done -- it broke the whole CMOS5L VACASK capacitor path
# when cap_cmomf arrived).
echo "[INFO] Preparing IHP CMOS5L PDK for VACASK."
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

# Reconcile the converter's lists with the PDK before running it. The
# MOS capacitor's model files set SWSOA globally like the MOS transistors' do,
# but upstream only patches that out of the latter, which leaves every
# cornerMOSCAP.lib section failing with "Parameter redefinition." (shared helper,
# see install_ihp.sh).
echo "[INFO] Checking the VACASK converter against the installed PDK."
python3 "$PDK_SCRIPT_DIR/fix_cmos5l_vacask_converter.py" \
	"/tmp/${VACASK_NAME}/python/src/vacask/sg13cmos5ltovc.py" "$PDK_ROOT/$PDK"
python3 "$PDK_SCRIPT_DIR/fix_vacask_swsoa.py" \
	"/tmp/${VACASK_NAME}/python/src/vacask/sg13cmos5ltovc.py" "$PDK_ROOT/$PDK"
python3 "$PDK_SCRIPT_DIR/fix_vacask_netlists.py" \
	"/tmp/${VACASK_NAME}/python/src/vacask/sg13cmos5ltovc.py"

OPENVAF_DIR=${TOOLS}/openvaf/bin PYTHONPATH=/tmp/${VACASK_NAME}/python/src \
    PDK_ROOT="$PDK_ROOT" PDK="$PDK" \
    python3 -m vacask.sg13cmos5ltovc --openvaf-options --target_cpu generic

# Every file the converted models include has to exist, or a deck pulling in
# that file dies on the include even when it uses none of the devices behind it
# -- which is exactly how the missing cap_cmomf conversion broke the whole
# CMOS5L capacitor path via cornerCAP.lib. Checked here rather than trusted,
# because the unpinned PDK and the pinned converter drift independently.
# ng2vclib writes includes as 'include "<file>"[ section=<sec>]' (see
# ng2vclib/m_output.py), with paths relative to the including file.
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

# Add the diode, PNP and MOSCAP corners to the "Add VACASK models symbol" menu
# entry. The corner list upstream ships covers MOSlv, MOShv, RES and CAP only,
# so a design using one of these devices gets no corner section for it and has
# to add the include by hand, although CMOS5L converts their corner files. A
# local addition, not a fix (shared helper, see there).
echo "[INFO] Adding the diode, PNP and MOSCAP corners to the xschem VACASK menu."
python3 "$PDK_SCRIPT_DIR/fix_xschem_vacask_menu.py" "$PDK_ROOT/$PDK" \
	cornerDIO.lib=dio_tt cornerPNP.lib=typ cornerMOSCAP.lib=moscap_tt

# Drop the backups the converter leaves behind: xschemrc.orig from its own
# xschemrc patcher and *.sym.orig from xschem2vc's symbol patcher.
find "$PDK_ROOT/$PDK/libs.tech/xschem" -name "*.orig" -delete
if [ -d "$PDK_ROOT/$PDK/libs.ref/sg13cmos5l_stdcell/sym" ]; then
	find "$PDK_ROOT/$PDK/libs.ref/sg13cmos5l_stdcell/sym" -name "*.orig" -delete
fi

rm -rf "/tmp/${VACASK_NAME}"

# LibreLane PAD_LIBS covers the 1.2 V core corners only, add the 1.5 V ones (see
# install_ihp.sh). Remove once iic-jku/IHP-Open-PDK registers them in
# libs.tech/librelane/sg13cmos5l_io/config.tcl.
python3 "$PDK_SCRIPT_DIR/fix_librelane_pad_libs.py" "$PDK_ROOT/$PDK" sg13cmos5l_io

# gzip Liberty (.lib) files. The SRAM and thick-oxide standard-cell Liberty
# files are symlinks into the SG13G2 PDK and are already compressed by
# install_ihp.sh. gzip_liberty.sh replaces each of those .lib links with a .lib.gz
# link and rewrites the references to them.
bash "$PDK_SCRIPT_DIR/gzip_liberty.sh" "$PDK_ROOT/$PDK"

# CMOS5L is largely symlinks into SG13G2, so a rename on the SG13G2 side silently
# leaves a broken link behind. Report them instead of failing the build, 
# since a dangling link is a PDK-side fix and not every one of them blocks the tools.
echo "[INFO] Checking for broken symlinks into SG13G2."
BROKEN_LINKS=$(find "$PDK_ROOT/$PDK" -xtype l || true)
if [ -n "$BROKEN_LINKS" ]; then
	echo "[WARN] Broken symlinks found in $PDK:"
	echo "$BROKEN_LINKS" | sed 's/^/[WARN]   /'
else
	echo "[INFO] No broken symlinks found."
fi

echo "[INFO] IHP SG13CMOS5L PDK installation complete."
