# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

DESIGN_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))

export DESIGN_NAME = mac
export PLATFORM = ics55

export VERILOG_FILES = $(DESIGN_DIR)mac.v
export VERILOG_DEFINES = -D OPENROAD_CLKGATE
export SDC_FILE = $(DESIGN_DIR)constraint.sdc

export CORE_UTILIZATION = 45
