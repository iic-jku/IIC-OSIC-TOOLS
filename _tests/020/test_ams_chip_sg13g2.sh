#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Smoke test for the IHP-SG13G2 AMS chip template
# (https://github.com/iic-jku/ihp-sg13g2-ams-chip-template)

# shellcheck source=../common/chip_regression.sh
source "$(dirname "${BASH_SOURCE[0]}")/../common/chip_regression.sh" || exit 1

run_chip_regression 020 "AMS chip template with ihp-sg13g2" ihp-sg13g2-ams-chip-template . ihp-sg13g2 sg13g2_stdcell
