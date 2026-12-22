#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

git clone --filter=blob:none --no-checkout "${DAVINCI_REPO_URL}" "${DAVINCI_NAME}"
git -C "${DAVINCI_NAME}" checkout "${DAVINCI_REPO_COMMIT}"
git clone --filter=blob:none --no-checkout "${DAVINCI_IHP_REPO_URL}" "${DAVINCI_IHP_NAME}"
git -C "${DAVINCI_IHP_NAME}" checkout "${DAVINCI_IHP_REPO_COMMIT}"

# The default is -march=native, which would tie the image to the CPU of the build host
export DAVINCI_MARCH=generic

# numpy, the only dependency, is part of the base image
PIP_FLAGS="--no-build-isolation --no-deps --no-cache-dir --break-system-packages --prefix=${TOOLS}/${DAVINCI_NAME}"
# shellcheck disable=SC2086
pip3 install $PIP_FLAGS "./${DAVINCI_NAME}/python"
# shellcheck disable=SC2086
pip3 install $PIP_FLAGS "./${DAVINCI_IHP_NAME}"

# pip puts the commands into local/bin, but install_links.sh only links bin
mkdir -p "${TOOLS}/${DAVINCI_NAME}/bin"
for f in davinci-drc-ihp davinci-lyrdb2layout; do
	ln -s "../local/bin/$f" "${TOOLS}/${DAVINCI_NAME}/bin/$f"
done

{
	echo "${DAVINCI_NAME} ${DAVINCI_REPO_COMMIT}"
	echo "${DAVINCI_IHP_NAME} ${DAVINCI_IHP_REPO_COMMIT}"
} > "${TOOLS}/${DAVINCI_NAME}/SOURCES"
