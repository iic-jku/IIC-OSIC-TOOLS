#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
mkdir -p "${TOOLS}/${FPGA_NAME}/bin"

# Install icestorm (Lattice iCE40)
# --------------------------------
cd /tmp || exit 1
echo "[INFO] Installing icestorm"
git clone --filter=blob:none --no-checkout "${ICESTORM_REPO_URL}" icestorm
cd icestorm || exit 1
git checkout "${ICESTORM_REPO_COMMIT}"
PREFIX="${TOOLS}/${FPGA_NAME}" make -j"$(nproc)"
PREFIX="${TOOLS}/${FPGA_NAME}" make install

# Install prjtrellis (Lattice ECP5)
# ---------------------------------
# Provides ecppack and the ECP5 database. It must be installed before nextpnr's
# cmake runs, because nextpnr-ecp5 builds its chipdb from this install
# (FindTrellis looks for pytrellis in lib/trellis, where libtrellis installs it).
cd /tmp || exit 1
echo "[INFO] Installing prjtrellis"
git clone --filter=blob:none --no-checkout "${PRJTRELLIS_REPO_URL}" prjtrellis
cd prjtrellis || exit 1
git checkout "${PRJTRELLIS_REPO_COMMIT}"
git submodule update --init --recursive --filter=blob:none
cd libtrellis || exit 1
cmake -DCMAKE_INSTALL_PREFIX="${TOOLS}/${FPGA_NAME}" .
make -j"$(nproc)"
make install

# Only the ECP5 family of the database is usable here (nextpnr is built without
# machxo2, and ecppack is ECP5-only), so drop the MachXO* families,
# 26 of the 86 MB. The ECP5 part has to stay in the image: ecppack loads the
# database at run time to map the place-and-route result onto bitstream frames.
rm -rf "${TOOLS}/${FPGA_NAME}"/share/trellis/database/MachXO*

# Install prjpeppercorn (Cologne Chip GateMate)
# ---------------------------------------------
# Provides gmpack. The checkout stays in /tmp, nextpnr builds its GateMate
# chipdb from it.
cd /tmp || exit 1
echo "[INFO] Installing prjpeppercorn"
git clone --filter=blob:none --no-checkout "${PRJPEPPERCORN_REPO_URL}" prjpeppercorn
cd prjpeppercorn || exit 1
git checkout "${PRJPEPPERCORN_REPO_COMMIT}"
cd libgm || exit 1
cmake -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="${TOOLS}/${FPGA_NAME}" .
make -j"$(nproc)"
make install

# Install apicula (Gowin)
# -----------------------
# Provides gowin_pack and the database for the Gowin chipdb of nextpnr, so both
# come from the same version. pip puts the scripts into local/bin, but
# install_links.sh only links bin.
echo "[INFO] Installing apicula"
pip3 install "apycula==${APICULA_REPO_COMMIT}" --prefix="${TOOLS}/${FPGA_NAME}" --no-cache-dir --break-system-packages
for f in gowin_pack gowin_unpack gowin_pll; do
    ln -s "../local/bin/$f" "${TOOLS}/${FPGA_NAME}/bin/$f"
done
APYCULA_PATH=$(echo "${TOOLS}/${FPGA_NAME}"/local/lib/python3*/dist-packages)
export PYTHONPATH="${APYCULA_PATH}${PYTHONPATH:+:${PYTHONPATH}}"

# Install nextpnr (nextpnr-ice40, nextpnr-ecp5 and nextpnr-himbaechel for
# GateMate and Gowin)
# -----------------------------------------------------------------------
cd /tmp || exit 1
echo "[INFO] Installing nextpnr"
git clone --filter=blob:none --no-checkout "${NEXTPNR_REPO_URL}" nextpnr
cd nextpnr || exit 1
git checkout "${NEXTPNR_REPO_COMMIT}"
git submodule update --init --recursive --filter=blob:none
mkdir -p build && cd build || exit 1
cmake ..    -DARCH="ice40;ecp5;himbaechel" \
            -DHIMBAECHEL_UARCH="gatemate;gowin" \
            -DHIMBAECHEL_PEPPERCORN_PATH=/tmp/prjpeppercorn \
            -DUSE_OPENMP=yes \
            -DCMAKE_INSTALL_PREFIX="${TOOLS}/${FPGA_NAME}" \
            -DICESTORM_INSTALL_PREFIX="${TOOLS}/${FPGA_NAME}" \
            -DTRELLIS_INSTALL_PREFIX="${TOOLS}/${FPGA_NAME}"
make -j"$(nproc)"
make install
strip "${TOOLS}/${FPGA_NAME}"/bin/nextpnr-ice40 "${TOOLS}/${FPGA_NAME}"/bin/nextpnr-ecp5 "${TOOLS}/${FPGA_NAME}"/bin/nextpnr-himbaechel

# Compress large icestorm files
# -----------------------------
gzip -f "${TOOLS}/${FPGA_NAME}"/share/icebox/*

echo "icestorm ${ICESTORM_REPO_COMMIT}" > "${TOOLS}/${FPGA_NAME}/SOURCES"
echo "prjtrellis ${PRJTRELLIS_REPO_COMMIT}" >> "${TOOLS}/${FPGA_NAME}/SOURCES"
echo "prjpeppercorn ${PRJPEPPERCORN_REPO_COMMIT}" >> "${TOOLS}/${FPGA_NAME}/SOURCES"
echo "apicula ${APICULA_REPO_COMMIT}" >> "${TOOLS}/${FPGA_NAME}/SOURCES"
echo "nextpnr ${NEXTPNR_REPO_COMMIT}" >> "${TOOLS}/${FPGA_NAME}/SOURCES"

# The build tree would stay in the image layer (several hundred MB or more)
cd / && rm -rf /tmp/*
