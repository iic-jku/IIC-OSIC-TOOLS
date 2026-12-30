# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Pad ring of the ICS55 v2 GPIO library ICsprout_55LLULP1225_IO_0901 for the
# LibreLane Chip flow. Sites, corner and fillers are taken from the vendor LEF
# IC055L_GPIO3P3V_CDG_6M.lef. See the README of the PDK for what a design has to set.

set ::env(PAD_SITE_NAME) "IOSite"
set ::env(PAD_CORNER_SITE_NAME) "CornerSite"
set ::env(PAD_CORNER) "PCORNER"
set ::env(PAD_FILLERS) [list PFILL10 PFILL5 PFILL2 PFILL1 PFILL01 PFILL001 PFILL0005 PFILL0001]

# The bond pads are separate cells (IC055L_PAD_1P6M_5IM_T4M2.lef). This one has
# the outline of an IO cell and covers its pad pin, the opening is 42 um wide, so
# the pads need a pitch of 50 um. The bond pads are the terminals of the chip.
set ::env(PAD_BONDPAD_NAME) "PAD_P50_DUP_LINE_B"
set ::env(PAD_BONDPAD_WIDTH) 30
set ::env(PAD_BONDPAD_HEIGHT) 119.5
set ::env(PAD_BONDPAD_OFFSETS) [dict create {^P(DBSDU|DISDU|VDD|VSS|ANA)} "0 0"]

set ::env(PAD_EDGE_SPACING) 0

# The bond pads have no supply pins
set ::env(IGNORE_DISCONNECTED_MODULES) [list PAD_P50_DUP_LINE_B]
