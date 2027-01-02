#!/bin/bash
# SPDX-FileCopyrightText: 2024-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if the smoke test of LibreLane runs successfully with sky130A and a VHDL design. If this works, many SW packages have to work properly, so this is a test with good coverage.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_NAME="LibreLane smoke-test using VHDL with sky130A"
# shellcheck source=../common/librelane_counter.sh
source "$DIR/../common/librelane_counter.sh" || exit 1

run_counter "$DIR" sky130A sky130_fd_sc_hd --flow VHDLClassic
finish ""
