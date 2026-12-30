# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Compile DaVinci and install its rule deck for the IHP PDKs
#######################################################################
ARG BASE_IMAGE_BUILD=registry.iic.jku.at:5000/iic-osic-tools:base-dev
FROM ${BASE_IMAGE_BUILD} AS davinci
ARG DAVINCI_REPO_URL="https://github.com/IHP-GmbH/davinci.git"
ARG DAVINCI_REPO_COMMIT="44d3522aa81fe6e58f5b80a3d3f7ee58cb10bd7c"
ARG DAVINCI_NAME="davinci"
# The fork adds ihp-sg13cmos5l, back to IHP-GmbH once https://github.com/IHP-GmbH/davinci_IHP_PDK/pull/1 is merged
ARG DAVINCI_IHP_REPO_URL="https://github.com/iic-jku/davinci_IHP_PDK.git"
ARG DAVINCI_IHP_REPO_COMMIT="63207c4100f76b71801135dc40f866d0d0778246"
ARG DAVINCI_IHP_NAME="davinci-ihp"
RUN --mount=type=bind,source=images/davinci,target=/images/davinci \
    bash /images/davinci/scripts/install.sh
