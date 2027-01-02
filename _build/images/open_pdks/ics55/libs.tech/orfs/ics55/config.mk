# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# OpenROAD-flow-scripts (ORFS) platform of ICS55 v2 (digital-only). ORFS finds
# it with PLATFORM_HOME=$PDK_ROOT/ics55/libs.tech/orfs and PLATFORM=ics55.
# The cell choices follow the LibreLane configuration (../../librelane).
#
# ICS55_VT selects the standard-cell library: SVT (default), HVT or LVT.

export PROCESS = 55

ICS55_VT ?= SVT
ifeq ($(filter $(ICS55_VT),SVT HVT LVT),)
  $(error ICS55_VT is '$(ICS55_VT)', expected SVT, HVT or LVT)
endif

ICS55_PDK_DIR := $(abspath $(realpath $(PLATFORM_DIR))/../../..)
ICS55_SCL_DIR := $(ICS55_PDK_DIR)/libs.ref/ICsprout55_SC9T_BASIC_$(ICS55_VT)
ICS55_SCL := ICsprout55_9T$(ICS55_VT)
ICS55_SFX := _9T$(ICS55_VT)

#-----------------------------------------------------
# Tech/Libs
# ----------------------------------------------------
export TECH_LEF ?= $(ICS55_PDK_DIR)/libs.tech/techlef/N551P6M_ecos.lef
export SC_LEF ?= $(ICS55_SCL_DIR)/lef/$(ICS55_SCL)_basic.lef

# Only the tt files carry power tables, the installed ss and ff files have
# timing only.
export TYP_LIB_FILES ?= $(ICS55_SCL_DIR)/lib/$(ICS55_SCL)_tt_v1p2_25c_basic_nldm.lib.gz \
                        $(ADDITIONAL_TYP_LIBS)
export SLOW_LIB_FILES ?= $(ICS55_SCL_DIR)/lib/$(ICS55_SCL)_ss_v1p08_125c_basic_nldm.lib.gz \
                         $(ADDITIONAL_SLOW_LIBS)
export FAST_LIB_FILES ?= $(ICS55_SCL_DIR)/lib/$(ICS55_SCL)_ff_v1p32_-40c_basic_nldm.lib.gz \
                         $(ADDITIONAL_FAST_LIBS)
export LIB_FILES ?= $(TYP_LIB_FILES) \
                    $(filter-out $(TYP_LIB_FILES),$(ADDITIONAL_LIBS))

export GDS_FILES ?= $(ICS55_SCL_DIR)/gds/$(ICS55_SCL)_basic.gds \
                    $(ADDITIONAL_GDS)

# The G* spare cells (ECO gate array), the bus holder, and XNOR4X2, whose pin D
# has no access point for the router (DRT-0073)
export DONT_USE_CELLS += G*$(ICS55_SFX) BHDX1$(ICS55_SFX) XNOR4X2$(ICS55_SFX)

# No FILLCAP*: next to other cells their internal node connects to the
# neighbour and LVS fails.
export FILL_CELLS ?= FILL32$(ICS55_SFX) FILL16$(ICS55_SFX) FILL8$(ICS55_SFX) \
                     FILL4$(ICS55_SFX) FILL2$(ICS55_SFX) FILL1$(ICS55_SFX)

# -----------------------------------------------------
#  Yosys
#  ----------------------------------------------------
export TIEHI_CELL_AND_PORT = TIEHIX1$(ICS55_SFX) Y
export TIELO_CELL_AND_PORT = TIELOX1$(ICS55_SFX) Y
export MIN_BUF_CELL_AND_PORTS = BUFX1$(ICS55_SFX) A Y

export LATCH_MAP_FILE = $(ICS55_PDK_DIR)/libs.tech/librelane/ICsprout55_SC9T_BASIC_$(ICS55_VT)/latch_map.v
export CLKGATE_MAP_FILE = $(PLATFORM_DIR)/cells_clkgate_$(ICS55_VT).v
# Without it, the adders of multipliers are built from single gates
export ADDER_MAP_FILE ?= $(PLATFORM_DIR)/cells_adders_$(ICS55_VT).v

# The load is four times the input capacitance of INVX1
export ABC_DRIVER_CELL = BUFX4$(ICS55_SFX)
export ABC_LOAD_IN_FF = 5.6

#--------------------------------------------------------
# Floorplan
# -------------------------------------------------------
export PLACE_SITE = SC9T_site

export IO_PLACER_H ?= MET3
export IO_PLACER_V ?= MET2

export GLOBAL_CONNECT_TCL ?= $(PLATFORM_DIR)/global_connect.tcl
# Core grid only. A design with macros has to bring its own PDN_TCL.
export PDN_TCL ?= $(PLATFORM_DIR)/pdn.tcl

# The library has no endcap cells, a one-site filler closes the implant and
# well layers at the row ends instead.
export TAP_CELL_NAME = TAPX1$(ICS55_SFX)
export ENDCAP_CELL_NAME = FILL1$(ICS55_SFX)
export TAPCELL_TCL ?= $(PLATFORM_DIR)/tapcell.tcl

#---------------------------------------------------------
# Place and CTS
# --------------------------------------------------------
export PLACE_DENSITY ?= 0.60

export CTS_BUF_LIST ?= CLKBUFX4$(ICS55_SFX) CLKBUFX8$(ICS55_SFX) CLKBUFX16$(ICS55_SFX)

# ---------------------------------------------------------
#  Route
# ---------------------------------------------------------
export MIN_ROUTING_LAYER ?= MET2
export MAX_ROUTING_LAYER ?= MET5

# ---------------------------------------------------------
#  Extraction and IR drop
# ---------------------------------------------------------
# Typical corner. ../../openrcx also has cbest, cworst, rcbest and rcworst, all
# with the wire resistance at 25 C.
export RCX_RULES ?= $(ICS55_PDK_DIR)/libs.tech/openrcx/ics55_typ.rules

export PWR_NETS_VOLTAGES ?= VDD 1.2
export GND_NETS_VOLTAGES ?= VSS 0.0
export IR_DROP_LAYER ?= MET1

# ---------------------------------------------------------
#  KLayout: stream out, DRC and LVS
# ---------------------------------------------------------
export KLAYOUT_TECH_FILE = $(ICS55_PDK_DIR)/libs.tech/klayout/tech/ics55.lyt
export GDS_LAYER_MAP = $(ICS55_PDK_DIR)/libs.tech/klayout/tech/ics55.map

export CDL_FILE ?= $(ICS55_SCL_DIR)/cdl/$(ICS55_SCL)_basic.cdl
# With the real path, as both include their deck by a relative path and ics55.drc
# starts itself again for parallel processes. PLATFORM_DIR can be a link.
export KLAYOUT_DRC_FILE ?= $(realpath $(PLATFORM_DIR))/ics55_orfs.drc
export KLAYOUT_LVS_FILE ?= $(realpath $(PLATFORM_DIR))/ics55_orfs.lvs
