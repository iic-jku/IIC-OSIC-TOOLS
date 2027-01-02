#!/bin/bash
# ========================================================================
# Switch PDKs (for IIC-OSIC-TOOLS)
#
# SPDX-FileCopyrightText: 2023-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
#
# Licensed under the Apache License, Version 2.0 (the "License");
# You may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# SPDX-License-Identifier: Apache-2.0
#
# Usage: sak-pdk <pdk> [<stdcell-lib>]
#
# ========================================================================

# Keep temporary variables local when sourced by sak-pdk.
_sak_select_pdk() {
	local root="${PDK_ROOT:-/foss/pdks}" scl=""

	if [ "$#" -eq 0 ]; then
		echo "Usage: sak-pdk <pdk> [<stdcell-lib>]"
		echo
		if [ -d "$root" ]; then
			echo "Available PDKs:"
			# shellcheck disable=SC2010
			ls "$root" | grep -v ciel || true
			echo
		fi
		return 0
	fi

	if [ "$#" -gt 2 ] || [ -z "$1" ]; then
		echo "Usage: sak-pdk <pdk> [<stdcell-lib>]" >&2
		return 1
	fi
	if [ ! -d "$root/$1" ]; then
		echo "[ERROR] PDK directory $root/$1 not found!" >&2
		return 1
	fi

	if [ "$#" -eq 2 ]; then
		scl="$2"
	else
		# Same mapping as the container profile script
		# (/etc/profile.d/iic-osic-tools-setup.sh), which applies it to the PDK
		# selected at container start; keep the two in sync.
		case "$1" in
			sky130A|sky130B)
				scl="sky130_fd_sc_hd"
				;;
			ihp-sg13g2)
				scl="sg13g2_stdcell"
				;;
			ihp-sg13cmos5l)
				scl="sg13cmos5l_stdcell"
				;;
			gf180mcuC|gf180mcuD)
				scl="gf180mcu_fd_sc_mcu7t5v0"
				;;
			ics55)
				scl="ICsprout55_SC9T_BASIC_SVT"
				;;
			asap7)
				scl="asap7sc7p5t"
				;;
			TR-1um)
				scl="tr1um_os_sc_11t"
				;;
			nangate45)
				scl="NangateOpenCellLibrary"
				;;
		esac
	fi
	if [ -z "$scl" ]; then
		echo "[ERROR] No standard cell library known for PDK '$1', name one as second argument!" >&2
		return 1
	fi

	export PDK_ROOT="$root"
	export PDK="$1"
	export PDKPATH="$root/$PDK"
	export STD_CELL_LIBRARY="$scl"
	export SPICE_USERINIT_DIR="$PDKPATH/libs.tech/ngspice"
	export KLAYOUT_PATH="/headless/.klayout:$PDKPATH/libs.tech/klayout"
	unset GF_PDK_OPTION
	case "$PDK" in
		gf180mcuC) export GF_PDK_OPTION="C" ;;
		gf180mcuD) export GF_PDK_OPTION="D" ;;
		# digital-only PDKs without SPICE models
		ics55|nangate45) unset SPICE_USERINIT_DIR ;;
	esac

	echo "PDK_ROOT=$PDK_ROOT"
	echo "PDK=$PDK"
	echo "PDKPATH=$PDKPATH"
	echo "STD_CELL_LIBRARY=$STD_CELL_LIBRARY"
	if [ -n "${SPICE_USERINIT_DIR:-}" ]; then echo "SPICE_USERINIT_DIR=$SPICE_USERINIT_DIR"; fi
	echo "KLAYOUT_PATH=$KLAYOUT_PATH"
	if [ -n "${KLAYOUT_PYTHONPATH:-}" ]; then echo "KLAYOUT_PYTHONPATH=$KLAYOUT_PYTHONPATH"; fi
	if [ -n "${GF_PDK_OPTION:-}" ]; then echo "GF_PDK_OPTION=$GF_PDK_OPTION"; fi
	return 0
}

if _sak_select_pdk "$@"; then
	unset -f _sak_select_pdk
else
	unset -f _sak_select_pdk
	# Return to the calling shell when sourced, exit when executed.
	return 1 2>/dev/null || exit 1
fi
