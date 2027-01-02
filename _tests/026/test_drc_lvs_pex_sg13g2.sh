#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Regression test for the open-pdks regression-test suite with ihp-sg13g2
# (https://github.com/iic-jku/open-pdks-regression-tests)

# shellcheck source=../common/pdk_regression.sh
source "$(dirname "${BASH_SOURCE[0]}")/../common/pdk_regression.sh" || exit 1

run_pdk_regression 026 ihp-sg13g2 sg13g2_stdcell
