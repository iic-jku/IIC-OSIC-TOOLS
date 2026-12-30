# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Compile OpenROAD
#######################################################################
ARG BASE_IMAGE_BUILD="registry.iic.jku.at:5000/iic-osic-tools:base-dev"
FROM ${BASE_IMAGE_BUILD} AS openroad
ARG OPENROAD_REPO_URL="https://github.com/The-OpenROAD-Project/OpenROAD.git"
ARG OPENROAD_REPO_COMMIT="5ee6b841f8a19f10ddd6dd68e45bb66ac39a108b"
ARG OPENROAD_NAME="openroad"
# The Bazel disk cache lives in a cache mount, outside the image layers, so a
# rebuild after a bump only compiles what changed. The nightly workflow carries
# the mount from one run to the next (tools/bazel_disk_cache.sh).
RUN --mount=type=bind,source=images/openroad/scripts/install.sh,target=/images/openroad/scripts/install.sh \
    --mount=type=cache,id=bazel-disk-cache-openroad,target=/bazel-disk-cache,sharing=shared \
    bash /images/openroad/scripts/install.sh
# After the build of OpenROAD, so a bump of the flow scripts does not repeat it
ARG OPENROAD_FLOW_SCRIPTS_REPO_URL="https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git"
ARG OPENROAD_FLOW_SCRIPTS_REPO_COMMIT="e6d1da77a540ea5a06ab35155dd2dccda34c57bf"
RUN --mount=type=bind,source=images/openroad/scripts/install_orfs.sh,target=/images/openroad/scripts/install_orfs.sh \
    bash /images/openroad/scripts/install_orfs.sh
