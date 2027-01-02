#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

#apt-get install -y clang-18 \
#        clang-tools-18 \
#        libclang-common-18-dev \
#        libpolly-18-dev \
#        lld-18 \
#        llvm-18 \
#        llvm-18-dev

#cd /usr/lib/llvm-18/bin
#for f in *; do rm -f /usr/bin/"$f"; \
#    ln -s ../lib/llvm-18/bin/"$f" /usr/bin/"$f"
#done

cd /tmp || exit 1
export RUSTUP_HOME=/tmp/rustup
export CARGO_HOME=/tmp/cargo
export PATH=$CARGO_HOME/bin:$PATH
rustup default stable

git clone --filter=blob:none --no-checkout "${OPENVAF_REPO_URL}" "${OPENVAF_NAME}"
cd "${OPENVAF_NAME}" || exit 1
git checkout "${OPENVAF_REPO_COMMIT}"

cargo update
cargo build --release --features llvm18 --bin openvaf-r -j$(nproc)

mkdir -p  "${TOOLS}/${OPENVAF_NAME}/bin"
strip target/release/openvaf-r
cp target/release/openvaf-r "${TOOLS}/${OPENVAF_NAME}/bin"
ln -s "${TOOLS}/${OPENVAF_NAME}/bin/openvaf-r" "${TOOLS}/${OPENVAF_NAME}/bin/openvaf"

echo "${OPENVAF_NAME} ${OPENVAF_REPO_COMMIT}" > "${TOOLS}/${OPENVAF_NAME}/SOURCES"

# The build tree would stay in the image layer (several hundred MB or more)
cd / && rm -rf /tmp/*
