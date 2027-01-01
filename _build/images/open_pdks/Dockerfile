# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Create open_pdks
#######################################################################
ARG TOOL_IMAGE_OSIC_MULTITOOL="registry.iic.jku.at:5000/iic-osic-tools:tool-osic-multitool-latest"
ARG TOOL_IMAGE_OPENVAF="registry.iic.jku.at:5000/iic-osic-tools:tool-openvaf-latest"
ARG TOOL_IMAGE_XYCE="registry.iic.jku.at:5000/iic-osic-tools:tool-xyce-latest"

FROM ${TOOL_IMAGE_OPENVAF} AS openvaf
FROM ${TOOL_IMAGE_XYCE} AS xyce

FROM ${TOOL_IMAGE_OSIC_MULTITOOL} AS open_pdks
ARG VACASK_REPO_URL="https://codeberg.org/arpadbuermen/VACASK.git"
ARG VACASK_REPO_COMMIT="d43049e0ad7a63cfd1833f10a99ac9f3b484d8bb"
ARG VACASK_NAME="vacask"
ARG EZ130_URL="https://iis-people.ee.ethz.ch/~iisdatasets/iip/ezlib/ihp130_8t/v1p1/ez130_8t_v1p1.zip"
ARG EZ130_MIRROR_URL="https://github.com/osic-tools/ez130-mirror/releases/download/v1p1/ez130_8t_v1p1.zip"
ARG EZ130_SHA256="4c072bae2089f13d258f7c8a9b2bdb4e74002791cc30be89f6d2beac3069d517"
ARG OPEN_PDKS_REPO_URL="https://github.com/fossi-foundation/open-pdks.git"
ARG OPEN_PDKS_REPO_COMMIT="18519922fbe66f4bb44388c662ab9bb1daa19f53"
ARG OPEN_PDKS_NAME="open_pdks"
COPY --from=openvaf ${TOOLS}/ ${TOOLS}/
COPY --from=xyce ${TOOLS}/ ${TOOLS}/
RUN --mount=type=bind,source=images/open_pdks,target=/images/open_pdks \
    bash /images/open_pdks/scripts/install_ciel.sh
# Declared here so a bump of these rebuilds only the ICS55 and later layers
ARG ICS55_PDK_REPO_URL="https://github.com/openecos-projects/icsprout55-pdk.git"
ARG ICS55_PDK_REPO_COMMIT="525ac37736bc43223259d853e20314f5bf60fe33"
ARG ICS55_OPENPDK_REPO_URL="https://github.com/ckdur/icsprout55-openpdk.git"
ARG ICS55_OPENPDK_REPO_COMMIT="dcc274b944bbfef7066f7980a82a2875f9c8e03b"
RUN --mount=type=bind,source=images/open_pdks,target=/images/open_pdks \
    bash /images/open_pdks/scripts/install_ics55.sh
ARG TR1UM_PDK_REPO_URL="https://github.com/OpenSUSI/TR-1um.git"
ARG TR1UM_PDK_REPO_COMMIT="79d27a16af76cb7105583babac93e848db430d0b"
RUN --mount=type=bind,source=images/open_pdks,target=/images/open_pdks \
    bash /images/open_pdks/scripts/install_tr1um.sh
# Set by docker-bake.hcl, declared here so a new value rebuilds only the IHP layers
ARG IHP_PDK_COMMIT=""
RUN --mount=type=bind,source=images/open_pdks,target=/images/open_pdks \
    bash /images/open_pdks/scripts/install_ihp.sh
RUN --mount=type=bind,source=images/open_pdks,target=/images/open_pdks \
    bash /images/open_pdks/scripts/install_ihp_cmos5l.sh
ARG ASAP7_PDK_R1P7_REPO_URL="https://github.com/The-OpenROAD-Project/asap7_pdk_r1p7.git"
ARG ASAP7_PDK_R1P7_REPO_COMMIT="58d72c9d291e186a77468586ab0c43d8a21eda6a"
ARG ASAP7SC7P5T_28_REPO_URL="https://github.com/The-OpenROAD-Project/asap7sc7p5t_28.git"
ARG ASAP7SC7P5T_28_REPO_COMMIT="97f13d43256d3c43e76688d90e6d4f708669351c"
ARG OPENROAD_FLOW_SCRIPTS_REPO_URL="https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git"
ARG OPENROAD_FLOW_SCRIPTS_REPO_COMMIT="81d3e8f335dfeac866a6e60726a3b3be13dd0e12"
ARG ASAP7_FOR_KLAYOUT_REPO_URL="https://github.com/laurentc2/ASAP7_for_KLayout.git"
ARG ASAP7_FOR_KLAYOUT_REPO_COMMIT="ef77f080381cab3993428492a3dcb41044c3f518"
ARG CMC_JL_REPO_URL="https://github.com/CedarEDA/CMC.jl.git"
ARG CMC_JL_REPO_COMMIT="548cc7aec3fabcc6765b38eaa8ecef1b2630607a"
RUN --mount=type=bind,source=images/open_pdks,target=/images/open_pdks \
    bash /images/open_pdks/scripts/install_asap7.sh
# nangate45 also needs the platform of the ORFS version above
ARG FREEPDK45_REPO_URL="https://foss-eda-tools.googlesource.com/third_party/freepdk45"
ARG FREEPDK45_REPO_COMMIT="356e90646f5ef26ea09b1ed8ce4796871403a0c7"
RUN --mount=type=bind,source=images/open_pdks,target=/images/open_pdks \
    bash /images/open_pdks/scripts/install_nangate45.sh
