# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Compile checkrtl Yosys plugin
#######################################################################
ARG BASE_IMAGE_BUILD="registry.iic.jku.at:5000/iic-osic-tools:base-dev"
ARG TOOL_IMAGE_YOSYS="registry.iic.jku.at:5000/iic-osic-tools:tool-yosys-latest"

FROM ${TOOL_IMAGE_YOSYS} AS yosys
FROM ${BASE_IMAGE_BUILD} AS checkrtl-yosys-plugin

ARG CHECKRTL_YOSYS_PLUGIN_REPO_URL="https://github.com/chipsalliance/uhdm2rtlil.git"
ARG CHECKRTL_YOSYS_PLUGIN_REPO_COMMIT="d2d72dad714c34ef74c91c45d9703ac5f7ae059a"
ARG CHECKRTL_YOSYS_PLUGIN_NAME="checkrtl-yosys-plugin"

COPY --from=yosys	${TOOLS}    ${TOOLS}

RUN --mount=type=bind,source=images/checkrtl-yosys-plugin,target=/images/checkrtl-yosys-plugin \
    bash /images/checkrtl-yosys-plugin/scripts/install.sh
