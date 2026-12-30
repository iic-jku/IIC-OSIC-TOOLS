# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Compile xezim
#######################################################################
ARG BASE_IMAGE_BUILD=registry.iic.jku.at:5000/iic-osic-tools:base-dev
FROM ${BASE_IMAGE_BUILD} AS xezim
ARG XEZIM_REPO_URL="https://github.com/aionhw/xezim.git"
ARG XEZIM_REPO_COMMIT="af9a821ac911d9297a325de38216b8ee729f7984"
ARG XEZIM_NAME="xezim"
RUN --mount=type=bind,source=images/xezim,target=/images/xezim \
    bash /images/xezim/scripts/install.sh
