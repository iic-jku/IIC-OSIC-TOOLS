#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Regression test based on the TinyWhisper multi-mode short-wave transmitter
# of <https://github.com/iic-jku/TinyWhisper>.
#
# It clones the repository (incl. submodules) and runs the `make regression`
# target of the ihp130 design variant, exercising the digital and analog
# design flow of the chip (LibreLane, DRC/LVS verification, and xschem/
# ngspice and cocotb simulations) with the IHP SG13G2 PDK.

# shellcheck source=../common/chip_regression.sh
source "$(dirname "${BASH_SOURCE[0]}")/../common/chip_regression.sh" || exit 1

run_chip_regression 028 "TinyWhisper with ihp-sg13g2" TinyWhisper ihp130 ihp-sg13g2
