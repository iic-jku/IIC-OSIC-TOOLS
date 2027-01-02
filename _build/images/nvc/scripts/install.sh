#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

git clone --filter=blob:none --no-checkout "${NVC_REPO_URL}" "${NVC_NAME}"
cd "${NVC_NAME}" || exit 1
git checkout "${NVC_REPO_COMMIT}"
./autogen.sh
mkdir build && cd build
../configure --prefix="${TOOLS}/${NVC_NAME}"
make -j"$(nproc)"
make install

# Drop the debug and local symbols, the dynamic ones stay for plugins
find "${TOOLS}/${NVC_NAME}" -type f \( -executable -o -name "*.so*" \) -exec strip --strip-unneeded {} \;

echo "${NVC_NAME} ${NVC_REPO_COMMIT}" > "${TOOLS}/${NVC_NAME}/SOURCES"
