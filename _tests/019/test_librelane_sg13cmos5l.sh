#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test LibreLane for ihp-sg13cmos5l.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_NAME="LibreLane smoke-test with ihp-sg13cmos5l"
# shellcheck source=../common/librelane_counter.sh
source "$DIR/../common/librelane_counter.sh" || exit 1

run_counter "$DIR" ihp-sg13cmos5l sg13cmos5l_stdcell --manual-pdk
finish ""
