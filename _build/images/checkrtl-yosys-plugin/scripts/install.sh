#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

export PATH="$PATH:$TOOLS/yosys/bin"
echo "[INFO] PATH=$PATH"

# Only the checkrtl plugin of uhdm2rtlil is built. It needs nothing but the
# yosys headers, so the Surelog and yosys submodules are not fetched.
git clone --filter=blob:none --no-checkout "${CHECKRTL_YOSYS_PLUGIN_REPO_URL}" "${CHECKRTL_YOSYS_PLUGIN_NAME}"
cd "${CHECKRTL_YOSYS_PLUGIN_NAME}" || exit 1
git checkout "${CHECKRTL_YOSYS_PLUGIN_REPO_COMMIT}"

# Same steps as target checkrtl in the upstream CMakeLists.txt: embed the
# black-box models, then build with yosys-config (-O2 as upstream, without
# -Werror so a newer compiler warning does not stop the image build).
SRC_DIR=src/plugins/checkrtl
mkdir -p build/checkrtl_gen
cmake -DSRC="${SRC_DIR}/models" -DOUT=build/checkrtl_gen/models_builtin.inc -P "${SRC_DIR}/models_embed.cmake"
yosys-config --build build/checkrtl.so "${SRC_DIR}"/*.cc "${SRC_DIR}"/checks/*.cc -Wall -O2 -Ibuild/checkrtl_gen

mkdir -p "${TOOLS}/${CHECKRTL_YOSYS_PLUGIN_NAME}"
cp build/checkrtl.so "${TOOLS}/${CHECKRTL_YOSYS_PLUGIN_NAME}"
cp -R "${SRC_DIR}/models" "${TOOLS}/${CHECKRTL_YOSYS_PLUGIN_NAME}/checkrtl_models"
cp LICENSE "${SRC_DIR}/LICENSE.models" "${TOOLS}/${CHECKRTL_YOSYS_PLUGIN_NAME}"
echo "${CHECKRTL_YOSYS_PLUGIN_NAME} ${CHECKRTL_YOSYS_PLUGIN_REPO_COMMIT}" > "${TOOLS}/${CHECKRTL_YOSYS_PLUGIN_NAME}/SOURCES"
