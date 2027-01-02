# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Setup individual build images
#######################################################################
ARG BASE_IMAGE=registry.iic.jku.at:5000/iic-osic-tools:base

ARG TOOL_IMAGE_CHECKRTL_YOSYS_PLUGIN="registry.iic.jku.at:5000/iic-osic-tools:tool-checkrtl-yosys-plugin-latest"
ARG TOOL_IMAGE_COVERED="registry.iic.jku.at:5000/iic-osic-tools:tool-covered-latest"
ARG TOOL_IMAGE_CVC_RV="registry.iic.jku.at:5000/iic-osic-tools:tool-cvc_rv-latest"
ARG TOOL_IMAGE_DAVINCI="registry.iic.jku.at:5000/iic-osic-tools:tool-davinci-latest"
ARG TOOL_IMAGE_DOOR="registry.iic.jku.at:5000/iic-osic-tools:tool-door-latest"
ARG TOOL_IMAGE_FPGA="registry.iic.jku.at:5000/iic-osic-tools:tool-fpga-latest"
ARG TOOL_IMAGE_GAW3_XSCHEM="registry.iic.jku.at:5000/iic-osic-tools:tool-gaw3-xschem-latest"
ARG TOOL_IMAGE_GDS3D="registry.iic.jku.at:5000/iic-osic-tools:tool-gds3d-latest"
ARG TOOL_IMAGE_GHDL="registry.iic.jku.at:5000/iic-osic-tools:tool-ghdl-latest"
ARG TOOL_IMAGE_GHDL_YOSYS_PLUGIN="registry.iic.jku.at:5000/iic-osic-tools:tool-ghdl-yosys-plugin-latest"
ARG TOOL_IMAGE_GTKWAVE="registry.iic.jku.at:5000/iic-osic-tools:tool-gtkwave-latest"
ARG TOOL_IMAGE_IRSIM="registry.iic.jku.at:5000/iic-osic-tools:tool-irsim-latest"
ARG TOOL_IMAGE_IVERILOG="registry.iic.jku.at:5000/iic-osic-tools:tool-iverilog-latest"
ARG TOOL_IMAGE_KACTUS2="registry.iic.jku.at:5000/iic-osic-tools:tool-kactus2-latest"
ARG TOOL_IMAGE_KEPLER_FORMAL="registry.iic.jku.at:5000/iic-osic-tools:tool-kepler-formal-latest"
ARG TOOL_IMAGE_KLAYOUT="registry.iic.jku.at:5000/iic-osic-tools:tool-klayout-latest"
ARG TOOL_IMAGE_KQCIRCUITS="registry.iic.jku.at:5000/iic-osic-tools:tool-kqcircuits-latest"
ARG TOOL_IMAGE_MAGIC="registry.iic.jku.at:5000/iic-osic-tools:tool-magic-latest"
ARG TOOL_IMAGE_MOM25D="registry.iic.jku.at:5000/iic-osic-tools:tool-mom25d-latest"
ARG TOOL_IMAGE_NETGEN="registry.iic.jku.at:5000/iic-osic-tools:tool-netgen-latest"
ARG TOOL_IMAGE_NETLISTSVG="registry.iic.jku.at:5000/iic-osic-tools:tool-netlistsvg-latest"
ARG TOOL_IMAGE_NGSPICE="registry.iic.jku.at:5000/iic-osic-tools:tool-ngspice-latest"
ARG TOOL_IMAGE_NGSPYCE="registry.iic.jku.at:5000/iic-osic-tools:tool-ngspyce-latest"
ARG TOOL_IMAGE_NVC="registry.iic.jku.at:5000/iic-osic-tools:tool-nvc-latest"
ARG TOOL_IMAGE_OPENCDC="registry.iic.jku.at:5000/iic-osic-tools:tool-opencdc-latest"
ARG TOOL_IMAGE_OPENEMS="registry.iic.jku.at:5000/iic-osic-tools:tool-openems-latest"
ARG TOOL_IMAGE_OPEN_PDKS="registry.iic.jku.at:5000/iic-osic-tools:tool-open_pdks-latest"
ARG TOOL_IMAGE_OPENROAD="registry.iic.jku.at:5000/iic-osic-tools:tool-openroad-latest"
ARG TOOL_IMAGE_OPENROAD_LIBRELANE="registry.iic.jku.at:5000/iic-osic-tools:tool-openroad-librelane-latest"
ARG TOOL_IMAGE_OPENVAF="registry.iic.jku.at:5000/iic-osic-tools:tool-openvaf-latest"
ARG TOOL_IMAGE_OSIC_MULTITOOL="registry.iic.jku.at:5000/iic-osic-tools:tool-osic-multitool-latest"
ARG TOOL_IMAGE_PADRING="registry.iic.jku.at:5000/iic-osic-tools:tool-padring-latest"
ARG TOOL_IMAGE_PALACE="registry.iic.jku.at:5000/iic-osic-tools:tool-palace-latest"
ARG TOOL_IMAGE_PULP_TOOLS="registry.iic.jku.at:5000/iic-osic-tools:tool-pulp-tools-latest"
ARG TOOL_IMAGE_QFLOW="registry.iic.jku.at:5000/iic-osic-tools:tool-qflow-latest"
ARG TOOL_IMAGE_QUCS_S="registry.iic.jku.at:5000/iic-osic-tools:tool-qucs-s-latest"
ARG TOOL_IMAGE_RFTOOLKIT="registry.iic.jku.at:5000/iic-osic-tools:tool-rftoolkit-latest"
ARG TOOL_IMAGE_RISCV_GNU_TOOLCHAIN="registry.iic.jku.at:5000/iic-osic-tools:tool-riscv-gnu-toolchain-latest"
ARG TOOL_IMAGE_SBY_SOLVERS="registry.iic.jku.at:5000/iic-osic-tools:tool-sby-solvers-latest"
ARG TOOL_IMAGE_SLANG="registry.iic.jku.at:5000/iic-osic-tools:tool-slang-latest"
ARG TOOL_IMAGE_SLANG_YOSYS_PLUGIN="registry.iic.jku.at:5000/iic-osic-tools:tool-slang-yosys-plugin-latest"
ARG TOOL_IMAGE_SPICEBIND="registry.iic.jku.at:5000/iic-osic-tools:tool-spicebind-latest"
ARG TOOL_IMAGE_SPIKE="registry.iic.jku.at:5000/iic-osic-tools:tool-spike-latest"
ARG TOOL_IMAGE_SURELOG="registry.iic.jku.at:5000/iic-osic-tools:tool-surelog-latest"
ARG TOOL_IMAGE_SURFER="registry.iic.jku.at:5000/iic-osic-tools:tool-surfer-latest"
ARG TOOL_IMAGE_SVCK="registry.iic.jku.at:5000/iic-osic-tools:tool-svck-latest"
ARG TOOL_IMAGE_UV="registry.iic.jku.at:5000/iic-osic-tools:tool-uv-latest"
ARG TOOL_IMAGE_VACASK="registry.iic.jku.at:5000/iic-osic-tools:tool-vacask-latest"
ARG TOOL_IMAGE_VERIBLE="registry.iic.jku.at:5000/iic-osic-tools:tool-verible-latest"
ARG TOOL_IMAGE_VERILATOR="registry.iic.jku.at:5000/iic-osic-tools:tool-verilator-latest"
ARG TOOL_IMAGE_VERYL="registry.iic.jku.at:5000/iic-osic-tools:tool-veryl-latest"
ARG TOOL_IMAGE_XCIRCUIT="registry.iic.jku.at:5000/iic-osic-tools:tool-xcircuit-latest"
ARG TOOL_IMAGE_XEZIM="registry.iic.jku.at:5000/iic-osic-tools:tool-xezim-latest"
ARG TOOL_IMAGE_XSCHEM="registry.iic.jku.at:5000/iic-osic-tools:tool-xschem-latest"
ARG TOOL_IMAGE_XYCE="registry.iic.jku.at:5000/iic-osic-tools:tool-xyce-latest"
ARG TOOL_IMAGE_YOSYS="registry.iic.jku.at:5000/iic-osic-tools:tool-yosys-latest"

FROM ${TOOL_IMAGE_CHECKRTL_YOSYS_PLUGIN} AS checkrtl-yosys-plugin
FROM ${TOOL_IMAGE_COVERED} AS covered
FROM ${TOOL_IMAGE_CVC_RV} AS cvc_rv
FROM ${TOOL_IMAGE_DAVINCI} AS davinci
FROM ${TOOL_IMAGE_DOOR} AS door
FROM ${TOOL_IMAGE_FPGA} AS fpga
FROM ${TOOL_IMAGE_GAW3_XSCHEM} AS gaw3-xschem
FROM ${TOOL_IMAGE_GDS3D} AS gds3d
FROM ${TOOL_IMAGE_GHDL} AS ghdl
FROM ${TOOL_IMAGE_GHDL_YOSYS_PLUGIN} AS ghdl-yosys-plugin
FROM ${TOOL_IMAGE_GTKWAVE} AS gtkwave
FROM ${TOOL_IMAGE_IRSIM} AS irsim
FROM ${TOOL_IMAGE_IVERILOG} AS iverilog
FROM ${TOOL_IMAGE_KACTUS2} AS kactus2
FROM ${TOOL_IMAGE_KEPLER_FORMAL} AS kepler-formal
FROM ${TOOL_IMAGE_KLAYOUT} AS klayout
FROM ${TOOL_IMAGE_KQCIRCUITS} AS kqcircuits
FROM ${TOOL_IMAGE_MAGIC} AS magic
FROM ${TOOL_IMAGE_MOM25D} AS mom25d
FROM ${TOOL_IMAGE_NETGEN} AS netgen
FROM ${TOOL_IMAGE_NETLISTSVG} AS netlistsvg
FROM ${TOOL_IMAGE_NGSPICE} AS ngspice
FROM ${TOOL_IMAGE_NGSPYCE} AS ngspyce
FROM ${TOOL_IMAGE_NVC} AS nvc
FROM ${TOOL_IMAGE_OPENCDC} AS opencdc
FROM ${TOOL_IMAGE_OPENEMS} AS openems
FROM ${TOOL_IMAGE_OPEN_PDKS} AS open_pdks
FROM ${TOOL_IMAGE_OPENROAD} AS openroad
FROM ${TOOL_IMAGE_OPENROAD_LIBRELANE} AS openroad-librelane
FROM ${TOOL_IMAGE_OPENVAF} AS openvaf
FROM ${TOOL_IMAGE_OSIC_MULTITOOL} AS osic-multitool
FROM ${TOOL_IMAGE_PADRING} AS padring
FROM ${TOOL_IMAGE_PALACE} AS palace
FROM ${TOOL_IMAGE_PULP_TOOLS} AS pulp-tools
FROM ${TOOL_IMAGE_QFLOW} AS qflow
FROM ${TOOL_IMAGE_QUCS_S} AS qucs-s
FROM ${TOOL_IMAGE_RFTOOLKIT} AS rftoolkit
FROM ${TOOL_IMAGE_RISCV_GNU_TOOLCHAIN} AS riscv-gnu-toolchain
FROM ${TOOL_IMAGE_SBY_SOLVERS} AS sby-solvers
FROM ${TOOL_IMAGE_SLANG} AS slang
FROM ${TOOL_IMAGE_SLANG_YOSYS_PLUGIN} AS slang-yosys-plugin
FROM ${TOOL_IMAGE_SPICEBIND} AS spicebind
FROM ${TOOL_IMAGE_SPIKE} AS spike
FROM ${TOOL_IMAGE_SURELOG} AS surelog
FROM ${TOOL_IMAGE_SURFER} AS surfer
FROM ${TOOL_IMAGE_SVCK} AS svck
FROM ${TOOL_IMAGE_UV} AS uv
FROM ${TOOL_IMAGE_VACASK} AS vacask
FROM ${TOOL_IMAGE_VERIBLE} AS verible
FROM ${TOOL_IMAGE_VERILATOR} AS verilator
FROM ${TOOL_IMAGE_VERYL} AS veryl
FROM ${TOOL_IMAGE_XCIRCUIT} AS xcircuit
FROM ${TOOL_IMAGE_XEZIM} AS xezim
FROM ${TOOL_IMAGE_XSCHEM} AS xschem
FROM ${TOOL_IMAGE_XYCE} AS xyce
FROM ${TOOL_IMAGE_YOSYS} AS yosys

#######################################################################
# Collect the small tools (below 5 MB compressed each)
#######################################################################
# They reach the final image as one layer instead of one each. A change in one
# of them costs users a download of about 40 MB. A larger tool gets its own COPY
# in the final stage, so that it is downloaded only when it changes.
FROM scratch AS small-tools
ARG TOOLS=/foss/tools
COPY --link --from=checkrtl-yosys-plugin        ${TOOLS}/checkrtl-yosys-plugin   ${TOOLS}/checkrtl-yosys-plugin/
COPY --link --from=covered                      ${TOOLS}/covered                 ${TOOLS}/covered/
COPY --link --from=cvc_rv                       ${TOOLS}/cvc_rv                  ${TOOLS}/cvc_rv/
COPY --link --from=gaw3-xschem                  ${TOOLS}/gaw3-xschem             ${TOOLS}/gaw3-xschem/
COPY --link --from=gds3d                        ${TOOLS}/gds3d                   ${TOOLS}/gds3d/
COPY --link --from=ghdl-yosys-plugin            ${TOOLS}/ghdl-yosys-plugin       ${TOOLS}/ghdl-yosys-plugin/
COPY --link --from=gtkwave                      ${TOOLS}/gtkwave                 ${TOOLS}/gtkwave/
COPY --link --from=irsim                        ${TOOLS}/irsim                   ${TOOLS}/irsim/
COPY --link --from=kqcircuits                   ${TOOLS}/kqcircuits              ${TOOLS}/kqcircuits/
COPY --link --from=magic                        ${TOOLS}/magic                   ${TOOLS}/magic/
COPY --link --from=mom25d                       ${TOOLS}/mom25d                  ${TOOLS}/mom25d/
COPY --link --from=netgen                       ${TOOLS}/netgen                  ${TOOLS}/netgen/
COPY --link --from=netlistsvg                   ${TOOLS}/netlistsvg              ${TOOLS}/netlistsvg/
COPY --link --from=ngspyce                      ${TOOLS}/ngspyce                 ${TOOLS}/ngspyce/
COPY --link --from=opencdc                      ${TOOLS}/opencdc                 ${TOOLS}/opencdc/
COPY --link --from=openvaf                      ${TOOLS}/openvaf                 ${TOOLS}/openvaf/
COPY --link --from=osic-multitool               ${TOOLS}/osic-multitool          ${TOOLS}/osic-multitool/
COPY --link --from=padring                      ${TOOLS}/padring                 ${TOOLS}/padring/
COPY --link --from=qflow                        ${TOOLS}/qflow                   ${TOOLS}/qflow/
COPY --link --from=rftoolkit                    ${TOOLS}/rftoolkit               ${TOOLS}/rftoolkit/
COPY --link --from=slang-yosys-plugin           ${TOOLS}/slang-yosys-plugin      ${TOOLS}/slang-yosys-plugin/
COPY --link --from=spicebind                    ${TOOLS}/spicebind               ${TOOLS}/spicebind/
COPY --link --from=svck                         ${TOOLS}/svck                    ${TOOLS}/svck/
COPY --link --from=veryl                        ${TOOLS}/veryl                   ${TOOLS}/veryl/
COPY --link --from=xcircuit                     ${TOOLS}/xcircuit                ${TOOLS}/xcircuit/

#######################################################################
# Final output container
#######################################################################
FROM ${BASE_IMAGE} AS iic-osic-tools
ARG CONTAINER_TAG=unknown
ENV IIC_OSIC_TOOLS_VERSION=${CONTAINER_TAG}

# Copy all layers into the final container
COPY --link --from=small-tools                  ${TOOLS}/                       ${TOOLS}/
COPY --link --from=davinci                      ${TOOLS}/davinci                ${TOOLS}/davinci/
COPY --link --from=door                         ${TOOLS}/door                   ${TOOLS}/door/
COPY --link --from=fpga                         ${TOOLS}/fpga                   ${TOOLS}/fpga/
COPY --link --from=ghdl                         ${TOOLS}/ghdl                   ${TOOLS}/ghdl/
COPY --link --from=iverilog                     ${TOOLS}/iverilog               ${TOOLS}/iverilog/
COPY --link --from=kactus2                      ${TOOLS}/kactus2                ${TOOLS}/kactus2/
COPY --link --from=kepler-formal                ${TOOLS}/kepler-formal          ${TOOLS}/kepler-formal/
COPY --link --from=klayout                      ${TOOLS}/klayout                ${TOOLS}/klayout/
COPY --link --from=ngspice                      ${TOOLS}/ngspice                ${TOOLS}/ngspice/
COPY --link --from=nvc                          ${TOOLS}/nvc                    ${TOOLS}/nvc/
COPY --link --from=openems                      ${TOOLS}/openems               ${TOOLS}/openems/
COPY --link --from=open_pdks                    ${PDK_ROOT}/                    ${PDK_ROOT}/
COPY --link --from=openroad                     ${TOOLS}/openroad               ${TOOLS}/openroad/
COPY --link --from=openroad-librelane           ${TOOLS}/openroad-librelane     ${TOOLS}/openroad-librelane/
COPY --link --from=palace                       ${TOOLS}/palace                 ${TOOLS}/palace/
COPY --link --from=pulp-tools                   ${TOOLS}/pulp                   ${TOOLS}/pulp/
COPY --link --from=qucs-s                       ${TOOLS}/qucs-s                 ${TOOLS}/qucs-s/
COPY --link --from=riscv-gnu-toolchain          ${TOOLS}/riscv-gnu-toolchain    ${TOOLS}/riscv-gnu-toolchain/
COPY --link --from=sby-solvers                  ${TOOLS}/sby-solvers            ${TOOLS}/sby-solvers/
COPY --link --from=slang                        ${TOOLS}/slang                  ${TOOLS}/slang/
COPY --link --from=spike                        ${TOOLS}/spike                  ${TOOLS}/spike/
COPY --link --from=surelog                      ${TOOLS}/surelog                ${TOOLS}/surelog/
COPY --link --from=surfer                       ${TOOLS}/surfer                 ${TOOLS}/surfer/
COPY --link --from=uv                           ${TOOLS}/uv                     ${TOOLS}/uv/
COPY --link --from=vacask                       ${TOOLS}/vacask                 ${TOOLS}/vacask/
COPY --link --from=verible                      ${TOOLS}/verible                ${TOOLS}/verible/
COPY --link --from=verilator                    ${TOOLS}/verilator              ${TOOLS}/verilator/
COPY --link --from=xezim                        ${TOOLS}/xezim                  ${TOOLS}/xezim/
COPY --link --from=xschem                       ${TOOLS}/xschem                 ${TOOLS}/xschem/
COPY --link --from=xyce                         ${TOOLS}/xyce                   ${TOOLS}/xyce/
COPY --link --from=yosys                        ${TOOLS}/yosys                  ${TOOLS}/yosys/

# Copy the tool version file and the EDA skeleton into the image. The skeleton carries the MIME types and desktop entries
# for the EDA formats, so both databases are rebuilt in the RUN below -- the
# base image compiled them before this skeleton existed, which left the EDA
# globs out of mime.cache entirely (a .sch resolved as text/plain).
# COPY keeps the modes of the build context. With a umask of 027 on the build host
# /usr/share/pixmaps was closed to users, with the icons of all packages in it, so the
# RUN below opens it again.
COPY tool_metadata.yml images/iic-osic-tools/skel /

# Install EDA packages from Python, NPM, and GEM; install examples; install KLayout add-ons;
# put the GDS3D techfile into the PDK (sky130A is a symlink, so a COPY --link cannot);
# write the versions of the installed Python packages next to the tool version file (in a
# login shell, since some packages are found only through the PYTHONPATH of the profile script);
# fill ccache for the first Verilator build (before the chmod of /headless, which opens it to users);
# compile the Python files of the PDKs and the SAK, as users cannot write bytecode there (a file
# of a PDK that does not compile gives only a warning)
#RUN git clone --depth=1 https://github.com/iic-jku/SKY130_SAR-ADC1.git ${EXAMPLES}/SKY130_SAR-ADC1 && \
#    git clone --depth=1 https://github.com/iic-jku/SKY130_PLL1.git ${EXAMPLES}/SKY130_PLL1 && \
#    git clone --depth=1 https://github.com/mabrains/Analog_blocks.git ${EXAMPLES}/SKY130_ANALOG-BLOCKS
RUN bash /headless/scripts/install_eda.sh && \
    git clone --depth=1 https://github.com/mole99/ota-5t.git ${EXAMPLES}/cace/ota-5t && \
    git clone --depth=1 https://github.com/iic-jku/analog-circuit-design ${EXAMPLES}/analog-course && \
    find ${EXAMPLES} -type d -name .git -prune -exec rm -rf {} + && \
    install -D -m 644 ${TOOLS}/gds3d/share/sky130.txt ${PDK_ROOT}/sky130A/libs.tech/gds3d/gds3d_tech.txt && \
    bash /headless/scripts/install_klayout.sh && \
    bash /headless/scripts/install_links.sh && \
    IIC_OSIC_TOOLS_QUIET=1 bash -l /headless/scripts/warm_ccache.sh && \
    IIC_OSIC_TOOLS_QUIET=1 bash -lc 'python3 -m pip list --format=freeze --disable-pip-version-check' > /tool_metadata_python.txt && \
    chmod 644 /tool_metadata.yml /tool_metadata_python.txt && \
    chmod -R 777 /headless && \
    find /headless -type f -not -name "*.sh" -exec chmod 666 {} \; && \
    chmod -R 777 /headless/.local/share/veryl && \
    find /usr/share -type f -name "*.desktop" -exec chmod 644 {} \; && \
    find /usr/share -type f -name "iic*" -exec chmod 644 {} \; && \
    chmod 644 /usr/share/applications/mimeapps.list && \
    chmod -R a+rX /usr/share/pixmaps && \
    update-mime-database /usr/share/mime && \
    update-desktop-database /usr/share/applications && \
    chmod -R 755 /foss/examples && \
    find /foss/examples -type f -not -name "*.sh" -exec chmod 644 {} \; && \
    { python3 -m compileall -q -j 0 ${PDK_ROOT} ${TOOLS}/sak || echo "[WARNING] Some Python files of the PDKs or the SAK do not compile."; } && \
    chmod -R 755 /foss/tools/sak

# Environment of a command started without a login shell (docker exec, a CI step,
# another entrypoint). These are the values that the profile script
# (images/base/skel/etc/profile.d/iic-osic-tools-setup.sh) sets for the default PDK,
# keep the two in sync (_tests/098 compares them). The order of PYTHONPATH matters:
# with the tools first, "import klayout" finds another module. Left out is what depends
# on the user, HOME or the architecture. This stays below the RUN steps, the build
# does not need it.
ENV PATH=${TOOLS}/bin:${TOOLS}/sak:${PATH}:${TOOLS}/kactus2:${TOOLS}/klayout:${TOOLS}/osic-multitool \
    LD_LIBRARY_PATH=${TOOLS}/klayout:${TOOLS}/ngspice/lib:${TOOLS}/iverilog/lib:${TOOLS}/openems/lib:${TOOLS}/kactus2:${TOOLS}/kepler-formal/lib:${TOOLS}/door/lib \
    PYTHONPATH=/usr/lib/python312.zip:/usr/lib/python3.12:/usr/lib/python3.12/lib-dynload:/usr/local/lib/python3.12/dist-packages:${TOOLS}/kqcircuits/site:/usr/lib/python3/dist-packages:${TOOLS}/davinci/local/lib/python3.12/dist-packages:${TOOLS}/fpga/local/lib/python3.12/dist-packages:${TOOLS}/ngspyce/local/lib/python3.12/dist-packages:${TOOLS}/openems/local/lib/python3.12/dist-packages:${TOOLS}/yosys/share/yosys/python3:${TOOLS}/klayout/pymod:${TOOLS}/vacask/lib/vacask/python:${TOOLS}/sak:${TOOLS}/xezim/share/cocotb \
    SAK=${TOOLS}/sak \
    UVM_HOME=${TOOLS}/verilator/share/uvm \
    _LLN_OVERRIDE_OPENROAD=${TOOLS}/openroad-librelane/bin/openroad \
    PDK=ihp-sg13g2 \
    PDKPATH=${PDK_ROOT}/ihp-sg13g2 \
    STD_CELL_LIBRARY=sg13g2_stdcell \
    SPICE_USERINIT_DIR=${PDK_ROOT}/ihp-sg13g2/libs.tech/ngspice \
    KLAYOUT_PATH=/headless/.klayout:${PDK_ROOT}/ihp-sg13g2/libs.tech/klayout:${PDK_ROOT}/ihp-sg13g2/libs.tech/klayout/tech

# Metadata labels
LABEL org.opencontainers.image.authors="Harald Pretl <harald.pretl@jku.at>; Georg Zachl <georg.zachl@jku.at>; Simon Dorrer <simon.dorrer@jku.at>" \
      org.opencontainers.image.url="https://github.com/iic-jku/iic-osic-tools" \
      org.opencontainers.image.documentation="https://github.com/iic-jku/IIC-OSIC-TOOLS/blob/main/README.md" \
      org.opencontainers.image.source="https://github.com/iic-jku/IIC-OSIC-TOOLS" \
      org.opencontainers.image.version="${CONTAINER_TAG}" \
      org.opencontainers.image.vendor="Department for Integrated Circuits" \
      org.opencontainers.image.licenses=" Apache-2.0" \
      org.opencontainers.image.ref.name="${CONTAINER_TAG}" \
      org.opencontainers.image.title="IIC Open Source Integrated Circuit Tools" \
      org.opencontainers.image.description="IIC-OSIC-TOOLS (Integrated Infrastructure for Collaborative Open Source IC Tools) is an all-in-one Docker container for open-source-based integrated circuit designs for analog and digital circuit flows."

USER 1000:1000
