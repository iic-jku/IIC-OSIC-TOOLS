# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Bundle netlistsvg into a single file for Node.js
#######################################################################
ARG BASE_IMAGE_BUILD=registry.iic.jku.at:5000/iic-osic-tools:base-dev
FROM ${BASE_IMAGE_BUILD} AS netlistsvg
ARG NETLISTSVG_REPO_URL="https://github.com/iic-jku/netlistsvg.git"
ARG NETLISTSVG_REPO_COMMIT="99b4579713540164fd54271f4eb423f762210ee9"
ARG NETLISTSVG_NAME="netlistsvg"
RUN --mount=type=bind,source=images/netlistsvg,target=/images/netlistsvg \
    bash /images/netlistsvg/scripts/install.sh
