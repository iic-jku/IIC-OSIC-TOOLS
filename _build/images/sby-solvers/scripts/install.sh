#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
PREFIX="${TOOLS}/${SBY_SOLVERS_NAME}"
mkdir -p "${PREFIX}/bin"

# Install bitwuzla (SMT solver)
# -----------------------------
cd /tmp || exit 1
echo "[INFO] Installing bitwuzla"
git clone --depth 1 --branch "${BITWUZLA_REPO_COMMIT}" "${BITWUZLA_REPO_URL}" bitwuzla
cd bitwuzla || exit 1
./configure.py release
ninja -C build -j"$(nproc)"
install -s -m 755 "$(find build/src -name bitwuzla -type f -perm -u+x)" "${PREFIX}/bin/bitwuzla"

# Install z3 (SMT solver)
# -----------------------
# Only the executable, with libz3 linked in. The libz3 of the base image is the
# older one of Ubuntu.
cd /tmp || exit 1
echo "[INFO] Installing z3"
git clone --depth 1 --branch "${Z3_REPO_COMMIT}" "${Z3_REPO_URL}" z3
cd z3 || exit 1
cmake -B build -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DZ3_BUILD_LIBZ3_SHARED=OFF \
    -DZ3_BUILD_TEST_EXECUTABLES=OFF
ninja -C build -j"$(nproc)" shell
install -s -m 755 build/z3 "${PREFIX}/bin/z3"

# Install btorsim (btor2tools)
# ----------------------------
# The btor engine of sby calls it to write the VCD trace of a counterexample.
cd /tmp || exit 1
echo "[INFO] Installing btorsim"
git clone --depth 1 --branch "${BTOR2TOOLS_REPO_COMMIT}" "${BTOR2TOOLS_REPO_URL}" btor2tools
cd btor2tools || exit 1
cmake -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF
cmake --build build --parallel "$(nproc)"
install -s -m 755 build/bin/btorsim "${PREFIX}/bin/btorsim"

# Install rIC3 (hardware model checker for the aiger and btor engines)
# --------------------------------------------------------------------
export RUSTUP_HOME=/tmp/rustup
export CARGO_HOME=/tmp/cargo
export PATH=$CARGO_HOME/bin:$PATH
rustup default "${RIC3_RUST_TOOLCHAIN}"
cd /tmp || exit 1
echo "[INFO] Installing rIC3"
git clone --depth 1 --branch "${RIC3_REPO_COMMIT}" "${RIC3_REPO_URL}" ric3
cd ric3 || exit 1
git submodule update --init --recursive --filter=blob:none
# The bindings of bitwuzla declare C strings as i8, which does not compile on
# arm64, where char is unsigned. Fixed upstream after v1.5.2, remove with the next bump of rIC3.
sed -i 's/\*const i8/*const std::ffi::c_char/g' deps/bitwuzla-rs/src/lib.rs
cargo build --release --locked -j"$(nproc)"
install -m 755 target/release/rIC3 "${PREFIX}/bin/rIC3"

{
    echo "bitwuzla ${BITWUZLA_REPO_COMMIT}"
    echo "z3 ${Z3_REPO_COMMIT}"
    echo "btor2tools ${BTOR2TOOLS_REPO_COMMIT}"
    echo "ric3 ${RIC3_REPO_COMMIT}"
} > "${PREFIX}/SOURCES"

# The build tree would stay in the image layer (several hundred MB or more)
cd / && rm -rf /tmp/*
