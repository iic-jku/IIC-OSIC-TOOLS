# SPDX-FileCopyrightText: 2026 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
tapcell \
  -distance 15 \
  -tapcell_master "$::env(TAP_CELL_NAME)" \
  -endcap_master "$::env(ENDCAP_CELL_NAME)"
