#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1

git clone --filter=blob:none --no-checkout "${NGSPICE_REPO_URL}" "${NGSPICE_NAME}"
cd "${NGSPICE_NAME}" || exit 1
git checkout "${NGSPICE_REPO_COMMIT}"

# Backport of upstream commit 3e8a21ae6 (on pre-master-48, not in ngspice-47), issue 546.
# Without it, BSIM4 mulu0 scales the size-dependent mobility and drops the STI stress and WPE adjustments.
# A release that contains the fix makes git apply fail here: drop the patch with that bump.
git apply /images/ngspice/patches/bsim4-mulu0-stress.patch

./autogen.sh
# 2nd run of autogen needed
./autogen.sh

# define common compile options
NGSPICE_COMPILE_OPTS=("--disable-debug" "--enable-openmp" "--with-x" "--with-readline=yes" "--enable-pss" "--enable-xspice" "--with-fftw3=yes" "--enable-osdi" "--enable-klu")

# Build the shared library (libngspice) first, then the executable.
./configure "${NGSPICE_COMPILE_OPTS[@]}" --with-ngshared --prefix="${TOOLS}/${NGSPICE_NAME}"
make -j"$(nproc)"
make install

# cleanup between builds to prevent strange missing symbols in libngspice
make distclean

# now compile the ngspice executable
./configure "${NGSPICE_COMPILE_OPTS[@]}" --prefix="${TOOLS}/${NGSPICE_NAME}"
make -j"$(nproc)"
make install

# enable OSDI for IHP PDK
_add_model() {
    if [ -f "$PDK_ROOT/ihp-sg13g2/libs.tech/ngspice/osdi/$1" ]; then
        cp "$PDK_ROOT/ihp-sg13g2/libs.tech/ngspice/osdi/$1" "${TOOLS}/${NGSPICE_NAME}/lib/ngspice/$1"
        echo "osdi ${TOOLS}/${NGSPICE_NAME}/lib/ngspice/$1" >> "$2"
    fi
}
FNAME="${TOOLS}/${NGSPICE_NAME}/share/ngspice/scripts/spinit"

# enable OSDI for IHP PDK
_add_model psp103_nqs.osdi "$FNAME"
_add_model r3_cmc.osdi "$FNAME"

# add BSIMCMG model, required for ASAP7
git clone --depth=1 https://github.com/dwarning/VA-Models.git vamodels
MODEL=bsimcmg
cd vamodels/code/$MODEL/vacode || exit 1
"$TOOLS/openvaf/bin/openvaf" --target_cpu generic "$MODEL.va"
cp "$MODEL.osdi" "${TOOLS}/${NGSPICE_NAME}/lib/ngspice/$MODEL.osdi"
echo "osdi ${TOOLS}/${NGSPICE_NAME}/lib/ngspice/$MODEL.osdi" >> "$FNAME"

echo "${NGSPICE_NAME} ${NGSPICE_REPO_COMMIT}" > "${TOOLS}/${NGSPICE_NAME}/SOURCES"
