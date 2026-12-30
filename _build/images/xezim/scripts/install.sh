#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1
export RUSTUP_HOME=/tmp/rustup
export CARGO_HOME=/tmp/cargo
export PATH=$CARGO_HOME/bin:$PATH
rustup default stable

# The build script reads the tag and commit with git describe for "xezim -V",
# so the clone keeps the history.
git clone --filter=blob:none --no-checkout "${XEZIM_REPO_URL}" "${XEZIM_NAME}"
cd "${XEZIM_NAME}" || exit 1
git checkout "${XEZIM_REPO_COMMIT}"

# Any value stops the build script from cloning a UVM tree that only the
# upstream test suite uses.
export XEZIM_UVM_DIR=/nonexistent
# Upstream tracks no Cargo.lock, so --locked is not possible. The xezim-core
# git dependency is pinned by revision in Cargo.toml.
cargo build --release --bin xezim -j"$(nproc)"
strip target/release/xezim

mkdir -p "${TOOLS}/${XEZIM_NAME}/bin" "${TOOLS}/${XEZIM_NAME}/share/cocotb"
cp target/release/xezim "${TOOLS}/${XEZIM_NAME}/bin"
# DPI and VPI headers and the UVM DPI driver (uvm_dpi_xezim.cc)
cp -r include "${TOOLS}/${XEZIM_NAME}/include"
# cocotb runner backend, put on PYTHONPATH by iic-osic-tools-setup.sh
cp contrib/cocotb/xezim_runner.py "${TOOLS}/${XEZIM_NAME}/share/cocotb"

echo "${XEZIM_NAME} ${XEZIM_REPO_COMMIT}" > "${TOOLS}/${XEZIM_NAME}/SOURCES"

# The build tree would stay in the image layer (several hundred MB or more)
cd / && rm -rf /tmp/*
