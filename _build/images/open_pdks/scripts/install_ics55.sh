#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Install the ICsprout 55 nm open PDK (ICS55 v2, 55LLULP 1P6M, 1.2 V core and
# 2.5 V IO) as a digital-only PDK at $PDK_ROOT/ics55 (issue 464).
#
# Sources, each pinned (ICS55_* build arguments in the Dockerfile):
# - openecos-projects/icsprout55-pdk, branch main (ICS55 v2): the 9-track
#   standard cells ICsprout55_SC9T_BASIC_{SVT,HVT,LVT}, the GPIO library, the
#   tech LEF and the layer map. The Liberty and GDS views are release assets of
#   tag ICS55_PDK_ASSET_TAG, checked against the SHA-256 lists of the pinned
#   commit. ICsprout accepts only v2 layouts from the shuttle after 2026-11, so
#   the v1 branch ics55-v1 (7 tracks, 3.3 V IO) is not installed.
# - ckdur/icsprout55-openpdk: the DEF to GDS layer map, the KLayout layer
#   properties and the KLayout DRC and antenna decks, which are translated from
#   the vendor Calibre decks (unofficial, not foundry sign-off). Also the
#   OpenRCX rules, field solutions of the interconnect stack (ITF) that
#   ICsprout publishes in techfile/ of icsprout55-pdk. The decks replace
#   the community deck of Ayoubbelguellaoui/ics55_klayout_drc, whose repository
#   was removed from GitHub (issue 475).
#
# The LibreLane configuration, the OpenROAD-flow-scripts platform, the KLayout
# technology and the digital LVS deck are kept in this repository
# (images/open_pdks/ics55).
#
# Not shipped: the vendor docs (CC BY-NC-SA 4.0), the Calibre runsets, the CCS
# Liberty views (5.3 GB compressed) and the HSPICE and Spectre models
# (with encrypted MOS models that ngspice cannot read).

set -e
set -o pipefail

PDK="ics55"
PDK_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PDK_FILES_DIR="$(cd "$PDK_SCRIPT_DIR/../ics55" && pwd)"
PDK_DIR="$PDK_ROOT/$PDK"

ICS55_PDK_REPO_URL="${ICS55_PDK_REPO_URL:-https://github.com/openecos-projects/icsprout55-pdk.git}"
ICS55_PDK_REPO_COMMIT="${ICS55_PDK_REPO_COMMIT:-525ac37736bc43223259d853e20314f5bf60fe33}"
ICS55_PDK_ASSET_TAG="${ICS55_PDK_ASSET_TAG:-v2-2026.10.28}"
ICS55_OPENPDK_REPO_URL="${ICS55_OPENPDK_REPO_URL:-https://github.com/ckdur/icsprout55-openpdk.git}"
ICS55_OPENPDK_REPO_COMMIT="${ICS55_OPENPDK_REPO_COMMIT:-dcc274b944bbfef7066f7980a82a2875f9c8e03b}"

VTS="SVT HVT LVT"
IO_LIB="ICsprout_55LLULP1225_IO_0901"
# The 1.2 V corners (nominal, -10 %, +10 %). The 0.9 V to 1.1 V corners of the
# vendor are left out to keep the image smaller.
CORNERS="tt_v1p2_25c tt_v1p2_85c ss_v1p08_-40c ss_v1p08_85c ss_v1p08_125c ff_v1p32_-40c ff_v1p32_85c ff_v1p32_125c"
# Corners that keep their power tables. About 75 % of each vendor Liberty file
# are internal and leakage power tables, the other corners drop them (5.5 MB
# instead of 14 MB per file, compressed). Timing is complete in every corner.
POWER_CORNERS="tt_v1p2_25c tt_v1p2_85c"

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

clone_pinned() {
	# $1 URL, $2 commit, $3 target directory, further arguments: sparse paths
	local url="$1" commit="$2" dir="$3"
	shift 3
	git clone --filter=blob:none --no-checkout "$url" "$dir"
	if [ $# -gt 0 ]; then
		git -C "$dir" sparse-checkout set --no-cone "$@"
	fi
	git -C "$dir" checkout --quiet "$commit"
}

echo "[INFO] Fetching the ICS55 PDK sources."
# The submodules (PLL, DDR PHY) are not needed, so they are not initialized.
clone_pinned "$ICS55_PDK_REPO_URL" "$ICS55_PDK_REPO_COMMIT" "$WORK_DIR/icsprout55-pdk" \
	"/IP/" "/prtech/" "/techfile/" "/LICENSE" "/VERSION" "/sha256/release-assets.sha256" "/sha256/release-files.sha256" "!*.pdf"
clone_pinned "$ICS55_OPENPDK_REPO_URL" "$ICS55_OPENPDK_REPO_COMMIT" "$WORK_DIR/icsprout55-openpdk" \
	"/LICENSE" "/icsprout55/libs.tech/klayout/tech/ics55.map" "/icsprout55/libs.tech/klayout/tech/ics55.lyp" \
	"/icsprout55/libs.tech/klayout/tech/ics55.drc" "/icsprout55/libs.tech/klayout/tech/ics55_antenna.drc" \
	"/icsprout55/libs.tech/librelane/rcx/*.rules"

SRC="$WORK_DIR/icsprout55-pdk"
if [ "$(cat "$SRC/VERSION")" != "ics55-v2" ]; then
	echo "[ERROR] $ICS55_PDK_REPO_COMMIT is not ICS55 v2 (VERSION: $(cat "$SRC/VERSION"))."
	exit 1
fi

# Only the NLDM Liberty and the GDS archives. The checksums come from the
# pinned commit, so a re-published asset fails the build here.
echo "[INFO] Downloading the ICS55 release assets of $ICS55_PDK_ASSET_TAG."
ASSET_URL="https://github.com/openecos-projects/icsprout55-pdk/releases/download/$ICS55_PDK_ASSET_TAG"
mkdir -p "$WORK_DIR/assets"
grep -E '_(liberty_nldm|gds)\.tar\.bz2$' "$SRC/sha256/release-assets.sha256" > "$WORK_DIR/assets/SHA256SUMS"
awk '{ print $2 }' "$WORK_DIR/assets/SHA256SUMS" | while read -r asset; do
	wget --no-verbose --tries=3 --timeout=60 -O "$WORK_DIR/assets/$asset" "$ASSET_URL/$asset"
done
(cd "$WORK_DIR/assets" && sha256sum -c SHA256SUMS)

# The archives hold liberty/ or gds/ of one library directory of the vendor
# repository. sha256/release-files.sha256 lists the extracted files.
echo "[INFO] Extracting the release assets."
for vt in $VTS; do
	lib="ICsprout55_SC9T_BASIC_$vt"
	tar --no-same-owner -xjf "$WORK_DIR/assets/${lib}_liberty_nldm.tar.bz2" -C "$SRC/IP/STD_cell/$lib"
	tar --no-same-owner -xjf "$WORK_DIR/assets/${lib}_gds.tar.bz2" -C "$SRC/IP/STD_cell/$lib"
done
tar --no-same-owner -xjf "$WORK_DIR/assets/${IO_LIB}_gds.tar.bz2" -C "$SRC/IP/IO"
(cd "$SRC" && grep -E '/(gds/[^/]+\.gds|liberty/[^/]+_nldm\.lib)$' sha256/release-files.sha256 | sha256sum -c --quiet -)

# Drops the internal_power and leakage_power groups of a Liberty file. The
# cell_leakage_power attribute and all timing groups stay.
cat > "$WORK_DIR/strip_power.py" <<'EOF'
import re, sys
start = re.compile(r"^\s*(internal_power|leakage_power)\s*\(.*\)\s*\{")
depth = 0
with open(sys.argv[1]) as fi, open(sys.argv[2], "w") as fo:
    for line in fi:
        if depth == 0 and start.match(line):
            depth = line.count("{") - line.count("}")
            continue
        if depth > 0:
            depth += line.count("{") - line.count("}")
            continue
        fo.write(line)
if depth != 0:
    sys.exit("[ERROR] Unbalanced braces in " + sys.argv[1])
EOF

rm -rf "$PDK_DIR"
mkdir -p "$PDK_DIR/libs.ref" "$PDK_DIR/libs.tech"

# Standard cells: the vendor views, with "liberty" renamed to "lib" as in the
# other PDKs of the image. The doc directories only point to the manuals.
for vt in $VTS; do
	lib="ICsprout55_SC9T_BASIC_$vt"
	echo "[INFO] Installing $lib."
	src="$SRC/IP/STD_cell/$lib"
	dst="$PDK_DIR/libs.ref/$lib"
	mkdir -p "$dst/lib"
	for view in cdl cell_list gds lef verilog; do
		cp -r "$src/$view" "$dst/"
	done
	for corner in $CORNERS; do
		f="ICsprout55_9T${vt}_${corner}_basic_nldm.lib"
		case " $POWER_CORNERS " in
			*" $corner "*) cp "$src/liberty/$f" "$dst/lib/" ;;
			*) python3 "$WORK_DIR/strip_power.py" "$src/liberty/$f" "$dst/lib/$f" ;;
		esac
	done
	# The vendor LEF has the antenna diode as CLASS CORE. OpenROAD only finds a
	# diode by its class when repair_antennas gets no cell name, as in ORFS.
	sed -i "/^MACRO ANTENNAX1_9T$vt\$/,/^END ANTENNAX1_9T$vt\$/s/^  CLASS CORE ;/  CLASS CORE ANTENNACELL ;/" \
		"$dst/lef/ICsprout55_9T${vt}_basic.lef"
	if ! grep -q "CLASS CORE ANTENNACELL ;" "$dst/lef/ICsprout55_9T${vt}_basic.lef"; then
		echo "[ERROR] The antenna diode of $lib has no antenna cell class."
		exit 1
	fi
	# Filler and tap cells are CLASS CORE as well. OpenROAD then counts them as
	# logic, reports a utilization of 100 % once the fillers are placed and
	# writes them into the netlist.
	sed -i -E -e "/^MACRO G?FILL(CAP)?[0-9]+_9T$vt\$/,/^END /s/^  CLASS CORE ;/  CLASS CORE SPACER ;/" \
		-e "/^MACRO TAP(VNPW)?X1_9T$vt\$/,/^END /s/^  CLASS CORE ;/  CLASS CORE WELLTAP ;/" \
		"$dst/lef/ICsprout55_9T${vt}_basic.lef"
	if ! awk '$1 == "MACRO" { class = "" }
		$1 == "CLASS" { class = class $2 $3 $4 }
		$1 == "END" && $2 ~ /^G?FILL/ { fill++; bad += class != "CORESPACER;" }
		$1 == "END" && $2 ~ /^TAP/ { tap++; bad += class != "COREWELLTAP;" }
		END { exit bad || !fill || !tap }' "$dst/lef/ICsprout55_9T${vt}_basic.lef"; then
		echo "[ERROR] The filler and tap cells of $lib have no cell class of their own."
		exit 1
	fi
	# In the vendor LEF, the pins M1 and M2 of the Booth encoders BENCX* have the
	# names MET1 and MET2, unlike in all other views.
	sed -i -E "/^MACRO BENCX/,/^END BENCX/s/^(  (PIN|END)) MET([12])\$/\1 M\3/" "$dst/lef/ICsprout55_9T${vt}_basic.lef"
	if [ "$(grep -c -E "^  PIN M[12]\$" "$dst/lef/ICsprout55_9T${vt}_basic.lef")" -lt 8 ] || grep -q "^  PIN MET" "$dst/lef/ICsprout55_9T${vt}_basic.lef"; then
		echo "[ERROR] The LEF pins of the BENCX cells of $lib are not as expected."
		exit 1
	fi
	# Dense line ends inside the cells, which the router cannot see (MET1_S_5)
	python3 "$PDK_SCRIPT_DIR/ics55_line_ends.py" "$dst/lef/ICsprout55_9T${vt}_basic.lef"
done

echo "[INFO] Installing $IO_LIB."
IO_DST="$PDK_DIR/libs.ref/$IO_LIB"
mkdir -p "$IO_DST/lib"
for view in cdl cell_list gds lef verilog; do
	cp -r "$SRC/IP/IO/$view" "$IO_DST/"
done
cp "$SRC"/IP/IO/liberty/*.lib "$IO_DST/lib/"
# The vendor pad models use switch primitives (rnmos), which the Verilator lint
# of LibreLane rejects, and have no supply pins. LibreLane gets a port-only copy
# with the supplies of the LEF instead.
python3 - "$IO_DST/verilog/IC055L_GPIO3P3V_CDG.v" "$IO_DST/lef/IC055L_GPIO3P3V_CDG_6M.lef" "$IO_DST/cdl/IC055L_GPIO3P3V_CDG.cdl" "$IO_DST/verilog/IC055L_GPIO3P3V_CDG_bb.v" <<'EOF'
import re, sys
src, lef, cdl = (open(name).read() for name in sys.argv[1:4])
cdl_ports = {line.split()[1]: line.split()[2:] for line in re.sub(r"\n\+", " ", cdl).splitlines() if line.upper().startswith(".SUBCKT")}
supplies = {}
for macro, body in re.findall(r"^\s*MACRO\s+(\S+)\s*$(.*?)^\s*END\s+\1\s*$", lef, re.M | re.S):
    pins = re.findall(r"^\s+PIN\s+(\S+)\s*$(.*?)^\s+END\s+\1\s*$", body, re.M | re.S)
    supplies[macro] = [pin for pin, text in pins if re.search(r"\bUSE\s+(POWER|GROUND)\b", text)]
out = ["// Port-only (blackbox) models of " + sys.argv[1].rsplit("/", 1)[-1] + ", written by install_ics55.sh\n"]
for m in re.finditer(r"^\s*module\s+(\w+)\s*(?:\(([^;]*)\))?\s*;(.*?)^\s*endmodule", src, re.M | re.S):
    ports = (m.group(2) or "").replace(",", " ").split()
    decls = re.findall(r"^\s*((?:input|output|inout)\b[^;]*;)", m.group(3), re.M)
    extra = [pin for pin in supplies[m.group(1)] if pin not in ports]
    if sorted(ports + extra) != sorted(cdl_ports[m.group(1)]):
        sys.exit(f"[ERROR] The ports of {m.group(1)} differ between Verilog with LEF ({ports + extra}) and CDL ({cdl_ports[m.group(1)]}).")
    # The comma belongs to the supplies, a supply cell can have no other port.
    out.append("(* blackbox *)\nmodule %s(\n  %s\n" % (m.group(1), ", ".join(ports)))
    out.append("`ifdef USE_POWER_PINS\n  %s %s\n`endif\n);\n" % ("," if ports else "", ", ".join(extra)) if extra else ");\n")
    out += ["  %s\n" % " ".join(d.split()) for d in decls]
    out.append("`ifdef USE_POWER_PINS\n  inout %s;\n`endif\n" % ", ".join(extra) if extra else "")
    out.append("endmodule\n\n")
open(sys.argv[4], "w").write("".join(out))
EOF

# place_bondpad of OpenROAD takes a cell of the class COVER with a pin. In the
# vendor LEF the bond pads are of the class PAD and have only obstructions. The
# metal becomes the pin PAD. The pads of the oscillator cells (two pads in one
# cell) stay as they are.
python3 - "$IO_DST/lef/IC055L_PAD_1P6M_5IM_T4M2.lef" <<'EOF'
import re, sys
lef = open(sys.argv[1]).read()
converted = []
def pin(match):
    if "_OSC_" in match.group(1):
        return match.group(0)
    head, shapes = re.fullmatch(r"(.*?)^  OBS\n(.*?)^  END\n", match.group(2), re.M | re.S).groups()
    head, changed = re.subn(r"\bCLASS\s+PAD\s*;", "CLASS COVER ;", head)
    if changed != 1:
        sys.exit(f"[ERROR] {match.group(1)} is not of the class PAD.")
    converted.append(match.group(1))
    port = "    PORT\n" + re.sub(r"^", "  ", shapes, flags=re.M).rstrip(" ") + "    END\n"
    return "MACRO %s\n%s  PIN PAD\n    DIRECTION INOUT ;\n    USE SIGNAL ;\n%s  END PAD\n" % (match.group(1), head, port)
lef = re.sub(r"^MACRO (\S+)\n(.*?)(?=^END \1\s*$)", pin, lef, flags=re.M | re.S)
# The configuration of LibreLane uses this one.
if converted.count("PAD_P50_DUP_LINE_B") != 1:
    sys.exit("[ERROR] The bond pad PAD_P50_DUP_LINE_B is not in the vendor LEF.")
open(sys.argv[1], "w").write(lef)
EOF

# Compress the Liberty files (about 0.6 GB uncompressed), -9 as in
# gzip_liberty.sh. Every tool in the image that reads Liberty takes .lib.gz.
echo "[INFO] Compressing the Liberty files."
find "$PDK_DIR/libs.ref" -name "*.lib" -type f -exec gzip -9 -f {} +

# Technology: tech LEF and layer map from the vendor, KLayout technology,
# LibreLane configuration, ORFS platform and digital LVS from this repository,
# DEF to GDS map, layer properties, DRC decks and OpenRCX rules from the port.
echo "[INFO] Installing the KLayout, LibreLane and OpenROAD collateral."
mkdir -p "$PDK_DIR/libs.tech/techlef" "$PDK_DIR/libs.tech/klayout/tech"
cp "$SRC"/prtech/techLEF/*.lef "$PDK_DIR/libs.tech/techlef/"
# The vendor tech LEF has one minimum spacing per layer. Without the rules of
# the DRC deck added here, the router and the power grid violate them:
# - V*_S_3 (0.13 between vias with parallel overlap) and V*_S_2 (0.13 in via
#   arrays)
# - MET1_S_5 (0.11) and M*_S_5 (0.12), dense line ends
# - MET1_S_2, M*_S_2 (0.15) and MET1_S_3, M*_S_3 (0.5), wide metal. The rules
#   apply from a width and a parallel run length of 0.42 and 1.5 on, a LEF
#   table applies above its values, so these are 1 nm (the grid) lower. The
#   table replaces the minimum spacing, LEF does not allow both.
python3 - "$PDK_DIR"/libs.tech/techlef/*.lef <<'EOF'
import re, sys

def rules(layer):
    if layer.startswith("VIA"):
        return "0.11", ["SPACING 0.11 ;", "SPACING 0.13 PARALLELOVERLAP ;", "SPACING 0.13 ADJACENTCUTS 3 WITHIN 0.14 ;"]
    s, e = ("0.09", "0.11") if layer == "MET1" else ("0.1", "0.12")
    return s, [f"SPACING {e} ENDOFLINE {e} WITHIN 0 PARALLELEDGE {e} WITHIN {e} ;",
               "SPACINGTABLE PARALLELRUNLENGTH 0 0.419 1.499",
               f"  WIDTH 0 {s} {s} {s}",
               f"  WIDTH 0.419 {s} 0.15 0.15",
               f"  WIDTH 1.499 {s} 0.15 0.5 ;"]

for name in sys.argv[1:]:
    text = open(name).read()
    for layer in ["VIA1", "VIA2", "VIA3", "VIA4", "MET1", "MET2", "MET3", "MET4", "MET5"]:
        spacing, new_rules = rules(layer)
        block = re.search(rf"^LAYER {layer}\n.*?^END {layer}$", text, re.S | re.M)
        line = f"  SPACING {spacing} ;\n"
        # Exactly the one rule, so a new vendor file with more rules stops here
        if not block or block.group().count("SPACING") != 1 or line not in block.group():
            sys.exit(f"[ERROR] {name}: LAYER {layer} does not have SPACING {spacing} as its only spacing rule.")
        new = block.group().replace(line, "".join(f"  {r}\n" for r in new_rules))
        text = text[:block.start()] + new + text[block.end():]
    open(name, "w").write(text)
EOF
cp "$SRC/techfile/icsprout55.layermap" "$PDK_DIR/libs.tech/"
cp -r "$PDK_FILES_DIR/libs.tech/." "$PDK_DIR/libs.tech/"
cp "$PDK_FILES_DIR/README.md" "$PDK_DIR/README.md"
PORT_TECH="$WORK_DIR/icsprout55-openpdk/icsprout55/libs.tech/klayout/tech"
cp "$PORT_TECH/ics55.map" "$PORT_TECH/ics55.lyp" "$PDK_DIR/libs.tech/klayout/tech/"
cp "$WORK_DIR/icsprout55-openpdk/LICENSE" "$PDK_DIR/libs.tech/klayout/tech/LICENSE.icsprout55-openpdk"
mkdir -p "$PDK_DIR/libs.tech/klayout/drc"
cp "$PORT_TECH/ics55.drc" "$PORT_TECH/ics55_antenna.drc" "$PDK_DIR/libs.tech/klayout/drc/"
# With jobs=<n>, the main deck merges the reports of its processes without the
# references of the cells, so KLayout cannot show the markers of a subcell in
# the top cell, and does not hand edge_merge to the processes. The antenna deck
# loses 10 of its 28 rules with jobs=<n>, so it ignores the option.
patch --fuzz=0 --no-backup-if-mismatch -d "$PDK_DIR/libs.tech/klayout/drc" -p1 < "$PDK_SCRIPT_DIR/../patches/ics55-drc-jobs.patch"
cp "$WORK_DIR/icsprout55-openpdk/LICENSE" "$PDK_DIR/libs.tech/klayout/drc/LICENSE"
mkdir -p "$PDK_DIR/libs.tech/openrcx"
cp "$WORK_DIR"/icsprout55-openpdk/icsprout55/libs.tech/librelane/rcx/*.rules "$PDK_DIR/libs.tech/openrcx/"
cp "$WORK_DIR/icsprout55-openpdk/LICENSE" "$PDK_DIR/libs.tech/openrcx/LICENSE"

# The synthesis maps and cell lists of this repository name the SVT cells. The
# HVT and LVT libraries have the same cells and pins, only the suffix differs.
LL="$PDK_DIR/libs.tech/librelane"
for vt in HVT LVT; do
	for f in "$LL"/ICsprout55_SC9T_BASIC_SVT/*.v "$LL"/ICsprout55_SC9T_BASIC_SVT/*.cells; do
		sed "s/_9TSVT\b/_9T$vt/g" "$f" > "$LL/ICsprout55_SC9T_BASIC_$vt/$(basename "$f")"
	done
	for f in "$PDK_DIR"/libs.tech/orfs/ics55/cells_*_SVT.v; do
		sed "s/_9TSVT\b/_9T$vt/g" "$f" > "${f%_SVT.v}_$vt.v"
	done
done

cp "$SRC/LICENSE" "$PDK_DIR/LICENSE"
{
	echo "ICS55 open PDK v2 (digital-only), installed by IIC-OSIC-TOOLS"
	echo "icsprout55-pdk $ICS55_PDK_REPO_URL $ICS55_PDK_REPO_COMMIT (release assets $ICS55_PDK_ASSET_TAG)"
	echo "icsprout55-openpdk $ICS55_OPENPDK_REPO_URL $ICS55_OPENPDK_REPO_COMMIT (KLayout DRC decks changed, see their headers)"
} > "$PDK_DIR/SOURCES"

chmod -R u+w,a+rX "$PDK_DIR"

# Every LibreLane and ORFS path must resolve, otherwise the flow fails late at
# the step that reads the missing file.
echo "[INFO] Checking the installed views."
MISSING=0
for vt in $VTS; do
	lib="ICsprout55_SC9T_BASIC_$vt"
	base="ICsprout55_9T${vt}_basic"
	files="libs.ref/$lib/lef/$base.lef libs.ref/$lib/gds/$base.gds libs.ref/$lib/cdl/$base.cdl"
	files="$files libs.ref/$lib/verilog/$base.v libs.tech/librelane/$lib/config.tcl"
	files="$files libs.tech/librelane/$lib/latch_map.v libs.tech/librelane/$lib/synth_exclude.cells"
	for corner in $CORNERS; do
		files="$files libs.ref/$lib/lib/ICsprout55_9T${vt}_${corner}_basic_nldm.lib.gz"
	done
	for f in $files; do
		if [ ! -f "$PDK_DIR/$f" ]; then
			echo "[ERROR] $PDK_DIR/$f is missing."
			MISSING=1
		fi
	done
done
for corner in typ cbest cworst rcbest rcworst; do
	if [ ! -f "$PDK_DIR/libs.tech/openrcx/ics55_$corner.rules" ]; then
		echo "[ERROR] $PDK_DIR/libs.tech/openrcx/ics55_$corner.rules is missing."
		MISSING=1
	fi
done
if [ "$MISSING" -ne 0 ]; then
	exit 1
fi

echo "[INFO] ICS55 PDK installed to $PDK_DIR ($(du -sh "$PDK_DIR" | cut -f1))."
