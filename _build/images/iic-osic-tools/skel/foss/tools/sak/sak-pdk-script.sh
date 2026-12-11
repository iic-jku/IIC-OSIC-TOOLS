#!/bin/bash
# ========================================================================
# Switch PDKs (for IIC-OSIC-TOOLS)
#
# SPDX-FileCopyrightText: 2023-2026 Harald Pretl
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

ERROR=0

# Print out usage
# ---------------

if [ $# = 0 ]; then
	# present help
	echo "Usage: sak-pdk <pdk> [<stdcell-lib>]"
	echo
	if [ -d "$PDK_ROOT" ]; then
		echo "Available PDKs:"
		# shellcheck disable=SC2010
		ls "$PDK_ROOT" | grep -v ciel
		echo
	fi
else
	# check if PDK_ROOT is set, if not, set it to the default location 
	if [ -z "$PDK_ROOT" ]; then
		if [ -d /foss/pdks ]; then
			export PDK_ROOT="/foss/pdks"
		else
			echo "[ERROR] Variable PDK_ROOT is not set, and default location (/foss/pdks) not found!"
			ERROR=1
		fi
	fi

	# set PDK variables
	if [ -d "$PDK_ROOT/$1" ]; then
		export PDK="$1"
		export PDKPATH="$PDK_ROOT/$PDK"
		export SPICE_USERINIT_DIR="$PDK_ROOT/$PDK/libs.tech/ngspice"
		export KLAYOUT_PATH="/headless/.klayout:$PDKPATH/libs.tech/klayout"
		# gf180mcu needs GF_PDK_OPTION set, otherwise KLayout warns and assumes D
		case "$PDK" in
			gf180mcuC) export GF_PDK_OPTION="C" ;;
			gf180mcuD) export GF_PDK_OPTION="D" ;;
			# digital-only PDK without SPICE models
			ics55) unset SPICE_USERINIT_DIR ;;
			# no ngspice init file, the models are in libs.tech/spice/models
			TR-1um) unset SPICE_USERINIT_DIR ;;
		esac
	else
		echo "[ERROR] PDK directory $PDK_ROOT/$1 not found!"
		ERROR=1
	fi

	if [ $# = 2 ]; then
		export STD_CELL_LIBRARY="$2"
	else
		# Same mapping as the container profile script
		# (/etc/profile.d/iic-osic-tools-setup.sh), which applies it to the PDK
		# selected at container start; keep the two in sync.
		case "$1" in
			sky130A|sky130B)
				export STD_CELL_LIBRARY="sky130_fd_sc_hd"
				;;
			ihp-sg13g2)
				export STD_CELL_LIBRARY="sg13g2_stdcell"
				;;
			ihp-sg13cmos5l)
				export STD_CELL_LIBRARY="sg13cmos5l_stdcell"
				;;
			gf180mcuC|gf180mcuD)
				export STD_CELL_LIBRARY="gf180mcu_fd_sc_mcu7t5v0"
				;;
			ics55)
				export STD_CELL_LIBRARY="ICsprout55_SC9T_BASIC_SVT"
				;;
			asap7)
				export STD_CELL_LIBRARY="asap7sc7p5t"
				;;
			TR-1um)
				export STD_CELL_LIBRARY="tr1um_os_sc_11t"
				;;
			*)
				echo "[ERROR] No valid standard cell library selected!"
				export STD_CELL_LIBRARY=""
				;;
		esac
	fi

	if [ $ERROR = 0 ]; then
		echo "PDK_ROOT=$PDK_ROOT"
		echo "PDK=$PDK"
		echo "PDKPATH=$PDKPATH"
		echo "STD_CELL_LIBRARY=$STD_CELL_LIBRARY"	
		[ -n "$SPICE_USERINIT_DIR" ] && echo "SPICE_USERINIT_DIR=$SPICE_USERINIT_DIR"
		echo "KLAYOUT_PATH=$KLAYOUT_PATH"
		[ -n "$KLAYOUT_PYTHONPATH" ] && echo "KLAYOUT_PYTHONPATH=$KLAYOUT_PYTHONPATH"
		[ -n "$GF_PDK_OPTION" ] && echo "GF_PDK_OPTION=$GF_PDK_OPTION"
	fi
fi
