#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

git clone --filter=blob:none --no-checkout "${GHDL_REPO_URL}" "${GHDL_NAME}"
cd "${GHDL_NAME}" || exit 1
git checkout "${GHDL_REPO_COMMIT}"

# LLVM backend, built against the llvm-config of base-dev. clang-18 picks the
# newest GCC installation, and the libstdc++ headers of GCC 16 (which reached
# the image through gfortran before base requested gfortran explicitly) fail to
# parse. --gcc-install-dir pins it to the default g++.
GCC_INSTALL_DIR=$(dirname "$(gcc -print-libgcc-file-name)")
CXX="clang++ --gcc-install-dir=${GCC_INSTALL_DIR}" ./configure  --with-llvm-config --prefix="${TOOLS}/${GHDL_NAME}"
make -j"$(nproc)"
make install

# Drop the debug and local symbols, the dynamic ones stay for plugins
find "${TOOLS}/${GHDL_NAME}" -type f \( -executable -o -name "*.so*" \) -exec strip --strip-unneeded {} \;
# ghdl-yosys-plugin links the shared libghdl (lib/ghdl/libgrt.a stays, ghdl
# links it into every elaborated design)
rm -f "${TOOLS}/${GHDL_NAME}/lib/libghdl.a" "${TOOLS}/${GHDL_NAME}/lib/libghdl.link"

echo "${GHDL_NAME} ${GHDL_REPO_COMMIT}" > "${TOOLS}/${GHDL_NAME}/SOURCES"
