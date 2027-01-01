# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Compile solvers for sby (bitwuzla, z3, rIC3) and btorsim
# (yices is built in the yosys image)
#######################################################################
ARG BASE_IMAGE_BUILD=registry.iic.jku.at:5000/iic-osic-tools:base-dev
FROM ${BASE_IMAGE_BUILD} AS sby-solvers
ARG SBY_SOLVERS_NAME="sby-solvers"
ARG BITWUZLA_REPO_URL="https://github.com/bitwuzla/bitwuzla.git"
ARG BITWUZLA_REPO_COMMIT="0.11.1"
ARG Z3_REPO_URL="https://github.com/Z3Prover/z3.git"
ARG Z3_REPO_COMMIT="z3-5.5.0"
ARG BTOR2TOOLS_REPO_URL="https://github.com/hwmcc/btor2tools.git"
ARG BTOR2TOOLS_REPO_COMMIT="1.0.4"
# sby calls rIC3 with the command line of this version. Run test 089 after a bump.
ARG RIC3_REPO_URL="https://github.com/gipsyh/rIC3.git"
ARG RIC3_REPO_COMMIT="v1.5.2"
# rIC3 needs unstable Rust features, so the nightly compiler is pinned as well.
ARG RIC3_RUST_TOOLCHAIN="nightly-2026-01-01"
RUN --mount=type=bind,source=images/sby-solvers,target=/images/sby-solvers \
    bash /images/sby-solvers/scripts/install.sh
