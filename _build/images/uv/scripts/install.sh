#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

if [ "$(uname -m)" = "aarch64" ]; then
    ARCH="aarch64"
else
    ARCH="x86_64"
fi

EXTRACTED_DIR="uv-${ARCH}-unknown-linux-gnu"
FILE="${EXTRACTED_DIR}.tar.gz"
URL="${UV_REPO_URL}/releases/download/${UV_REPO_COMMIT}/${FILE}"

wget --no-verbose "${URL}" || { echo "[ERROR] Failed to download uv ${UV_REPO_COMMIT}"; exit 1; }
tar xfz "${FILE}"
rm -f "${FILE}"

mkdir -p "${TOOLS}/${UV_NAME}/bin"
cp "${EXTRACTED_DIR}/uv" "${TOOLS}/${UV_NAME}/bin/"
cp "${EXTRACTED_DIR}/uvx" "${TOOLS}/${UV_NAME}/bin/"

echo "${UV_NAME} ${UV_REPO_COMMIT}" > "${TOOLS}/${UV_NAME}/SOURCES"
