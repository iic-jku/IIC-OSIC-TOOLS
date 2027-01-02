#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

# Build yosys
# -----------
# As of v0.67 yosys uses a CMake build system (replacing the old Makefile flow).
# Requires CMake >= 3.28, GCC >= 13 / Clang >= 16, and Python >= 3.11.
cd /tmp || exit 1
git clone --filter=blob:none --no-checkout "${YOSYS_REPO_URL}" "${YOSYS_NAME}"
cd "${YOSYS_NAME}" || exit 1
git checkout "${YOSYS_REPO_COMMIT}"
git submodule update --init --filter=blob:none
cmake -B build . --fresh \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="${TOOLS}/${YOSYS_NAME}" \
    -DYOSYS_WITH_PYTHON=ON \
    -DYOSYS_INSTALL_PYTHON=ON
cmake --build build --config Release --parallel "$(nproc)"
cmake --install build

export PATH=$PATH:${TOOLS}/${YOSYS_NAME}/bin

# Build yosys eqy
# ---------------
cd /tmp || exit 1
git clone --filter=blob:none --no-checkout "${YOSYS_EQY_REPO_URL}" "${YOSYS_EQY_NAME}"
cd "${YOSYS_EQY_NAME}" || exit 1
git checkout "${YOSYS_EQY_REPO_COMMIT}"
sed -i "s#^PREFIX.*#PREFIX=${TOOLS}/${YOSYS_NAME}#g" Makefile
make install -j"$(nproc)"

# Build yosys sby
# ---------------
cd /tmp || exit 1
git clone --filter=blob:none --no-checkout "${YOSYS_SBY_REPO_URL}" "${YOSYS_SBY_NAME}"
cd "${YOSYS_SBY_NAME}" || exit 1
git checkout "${YOSYS_SBY_REPO_COMMIT}"
sed -i "s#^PREFIX.*#PREFIX=${TOOLS}/${YOSYS_NAME}#g" Makefile
make install -j"$(nproc)" 

# Install yosys mcy
# -----------------
cd /tmp || exit 1
git clone --filter=blob:none --no-checkout "${YOSYS_MCY_REPO_URL}" "${YOSYS_MCY_NAME}"
cd "${YOSYS_MCY_NAME}" || exit 1
git checkout "${YOSYS_MCY_REPO_COMMIT}"
sed -i "s#^PREFIX.*#PREFIX=${TOOLS}/${YOSYS_NAME}#g" Makefile
make install -j"$(nproc)"

# Install solver for sby
# ----------------------
cd /tmp || exit 1
git clone --filter=blob:none --no-checkout "${YICES2_REPO_URL}" "${YICES2_NAME}"
cd "${YICES2_NAME}" || exit 1
git checkout "${YICES2_REPO_COMMIT}"

autoconf
./configure --prefix="${TOOLS}/${YOSYS_NAME}"
make -j"$(nproc)"
make install

# Drop the debug and local symbols, the dynamic ones stay for plugins
find "${TOOLS}/${YOSYS_NAME}" -type f \( -executable -o -name "*.so*" \) -exec strip --strip-unneeded {} \;

echo "${YOSYS_NAME} ${YOSYS_REPO_COMMIT}" > "${TOOLS}/${YOSYS_NAME}/SOURCES"
echo "${YOSYS_EQY_NAME} ${YOSYS_EQY_REPO_COMMIT}" >> "${TOOLS}/${YOSYS_NAME}/SOURCES"
echo "${YOSYS_SBY_NAME} ${YOSYS_SBY_REPO_COMMIT}" >> "${TOOLS}/${YOSYS_NAME}/SOURCES"
echo "${YOSYS_MCY_NAME} ${YOSYS_MCY_REPO_COMMIT}" >> "${TOOLS}/${YOSYS_NAME}/SOURCES"
echo "${YICES2_NAME} ${YICES2_EFFECTIVE_REPO_COMMIT}" >> "${TOOLS}/${YOSYS_NAME}/SOURCES"

# The build tree would stay in the image layer (several hundred MB or more)
cd / && rm -rf /tmp/*
