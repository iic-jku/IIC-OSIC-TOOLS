#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

git clone --filter=blob:none --no-checkout "${GDS3D_REPO_URL}" "${GDS3D_NAME}"
cd "${GDS3D_NAME}" || exit 1
git checkout "${GDS3D_REPO_COMMIT}"
# force C++11; newer g++ (e.g. 13) defaults to gnu++17, which breaks the build
# see https://github.com/trilomix/GDS3D/pull/9 (unmerged upstream)
sed -i -e '/CFLAGS=/ s/$/ -std=c++11/' linux/Makefile

make -C linux -j"$(nproc)"

mkdir -p "${TOOLS}/${GDS3D_NAME}/bin"
cp linux/GDS3D "${TOOLS}/${GDS3D_NAME}/bin"

# The final image copies the techfile into the PDK, where sak/gds3d.sh expects it
mkdir -p "${TOOLS}/${GDS3D_NAME}/share"
cp techfiles/sky130.txt "${TOOLS}/${GDS3D_NAME}/share"

echo "${GDS3D_NAME} ${GDS3D_REPO_COMMIT}" > "${TOOLS}/${GDS3D_NAME}/SOURCES"
