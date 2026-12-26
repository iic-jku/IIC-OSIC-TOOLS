# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Compile FPGA tools (icestorm, prjtrellis, prjpeppercorn, apicula, nextpnr)
# prepared for Lattice iCE40, Lattice ECP5, Cologne Chip GateMate and Gowin
#######################################################################
ARG BASE_IMAGE_BUILD=registry.iic.jku.at:5000/iic-osic-tools:base-dev
FROM ${BASE_IMAGE_BUILD} AS fpga-tools
ARG FPGA_NAME="fpga"
ARG ICESTORM_REPO_URL="https://github.com/YosysHQ/icestorm.git"
ARG ICESTORM_REPO_COMMIT="3e2956fe3bb7d216d3e796a3ad5e8e122b7ae1a7"
ARG PRJTRELLIS_REPO_URL="https://github.com/YosysHQ/prjtrellis.git"
ARG PRJTRELLIS_REPO_COMMIT="8e1feb3a8f8740962c409f85dc2e90bc2b178306"
ARG PRJPEPPERCORN_REPO_URL="https://github.com/YosysHQ/prjpeppercorn.git"
ARG PRJPEPPERCORN_REPO_COMMIT="94b7d3f8b92e49ff820b752d6cb90ad8e426ccc5"
# Installed from PyPI (package apycula), the git repo lacks the chip databases
ARG APICULA_REPO_COMMIT="0.36"
ARG NEXTPNR_REPO_URL="https://github.com/YosysHQ/nextpnr.git"
ARG NEXTPNR_REPO_COMMIT="8ea7f13337bd69bb345a7d8b73f26404a466015c"
RUN --mount=type=bind,source=images/fpga-tools,target=/images/fpga-tools \
    bash /images/fpga-tools/scripts/install.sh
