#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

echo "[INFO] Installing mom25d"
git clone --filter=blob:none --no-checkout "${MOM25D_REPO_URL}" "${MOM25D_NAME}"
cd "${MOM25D_NAME}" || exit 1
git checkout "${MOM25D_REPO_COMMIT}"

# The package (Engine/) with its tests and docs, and the example models
# (Models/). install_eda.sh registers Engine/ with pip in the final image.
mkdir -p "${TOOLS}/${MOM25D_NAME}"
git -c tar.umask=0022 archive --format=tar HEAD | tar -x -C "${TOOLS}/${MOM25D_NAME}"
# Some example scripts save into the results folder of their model without creating it (no upstream issue yet).
for model in "${TOOLS}/${MOM25D_NAME}"/Models/*/; do
    mkdir -p "${model}results"
done
echo "${MOM25D_NAME} ${MOM25D_REPO_COMMIT}" > "${TOOLS}/${MOM25D_NAME}/SOURCES"

cd /tmp || exit 1
rm -rf "${MOM25D_NAME}"
