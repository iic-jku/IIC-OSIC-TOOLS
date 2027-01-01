#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Run the LibreLane smoke test of test 004 with the 3.3V standard cells gf180mcu_as_sc_mcu7t3v3 of gf180mcuD.
# ciel installs them only on request (see install_ciel.sh).

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_NAME="LibreLane smoke-test with gf180mcuD and gf180mcu_as_sc_mcu7t3v3"
# shellcheck source=../common/librelane_counter.sh
source "$DIR/../common/librelane_counter.sh" || exit 1

run_counter "$DIR" gf180mcuD gf180mcu_as_sc_mcu7t3v3
finish ""
