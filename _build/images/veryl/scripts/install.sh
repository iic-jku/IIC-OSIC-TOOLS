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

mkdir -p "${TOOLS}/${VERYL_NAME}/bin"
cargo install verylup --features no-self-update
mv "$CARGO_HOME/bin/verylup" "${TOOLS}/${VERYL_NAME}/bin"

echo "${VERYL_NAME} verylup" > "${TOOLS}/${VERYL_NAME}/SOURCES"

# The build tree would stay in the image layer (several hundred MB or more)
cd / && rm -rf /tmp/*
