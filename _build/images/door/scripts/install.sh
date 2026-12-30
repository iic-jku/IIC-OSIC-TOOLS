#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e
cd /tmp || exit 1 

git clone --filter=blob:none --no-checkout "${DOOR_REPO_URL}" "${DOOR_NAME}"
cd "${DOOR_NAME}" || exit 1
git checkout "${DOOR_REPO_COMMIT}"
mkdir -p build
cd build || exit 1
# CommonDB (CORE) is a private IHP repo we have no token for; build without it.
# Upstream renamed LibMan to DOOR, libman.pro is a deprecated shim for door.pro.
qmake6 CONFIG+=no_core ../door.pro
export CAPNP_SKIP_CHECK=1
make -j1 capnp_install
# This target clones the LStream schemas from codeberg.org, whose outages
# (HTTP 502 and 504) can outlast any retry window that is worth waiting for.
# The upstream script is idempotent, so retry it, and take the schemas from the
# KLayout repository on GitHub if Codeberg stays down: KLayout ships the same
# files in db_plugin/capnp_src. They go into a local git repository that
# replaces the Codeberg URL, so the upstream script runs unchanged.
LSTREAM_URL="https://codeberg.org/klayoutmatthias/lstream.git"
LSTREAM_MIRROR=/tmp/lstream-mirror
make_lstream_mirror() {
    git clone --filter=blob:none --no-checkout --depth 1 --branch "${KLAYOUT_REPO_COMMIT}" "${KLAYOUT_REPO_URL}" /tmp/klayout-lstream
    git -C /tmp/klayout-lstream sparse-checkout set --no-cone /src/plugins/streamers/lstream/db_plugin/capnp_src/
    git -C /tmp/klayout-lstream checkout --quiet
    git init --quiet --initial-branch=main "${LSTREAM_MIRROR}"
    cp -r /tmp/klayout-lstream/src/plugins/streamers/lstream/db_plugin/capnp_src "${LSTREAM_MIRROR}/capnp"
    git -C "${LSTREAM_MIRROR}" add capnp
    git -C "${LSTREAM_MIRROR}" -c user.name=build -c user.email=build@localhost commit --quiet -m "LStream schemas of KLayout ${KLAYOUT_REPO_COMMIT}"
    git config --global "url.file://${LSTREAM_MIRROR}.insteadOf" "${LSTREAM_URL}"
}
LSTREAM_ATTEMPTS=3
lstream_done=0
for attempt in $(seq 1 "${LSTREAM_ATTEMPTS}"); do
    if make -j1 lstream_schemas; then
        lstream_done=1
        break
    fi
    if [ "$attempt" -lt "${LSTREAM_ATTEMPTS}" ]; then
        delay=$((attempt * 30))
        echo "[WARNING] lstream_schemas failed (attempt ${attempt}/${LSTREAM_ATTEMPTS}), retrying in ${delay}s" >&2
        sleep "${delay}"
    fi
done
if [ "$lstream_done" -ne 1 ]; then
    echo "[WARNING] codeberg.org is not reachable, taking the LStream schemas from KLayout ${KLAYOUT_REPO_COMMIT}" >&2
    make_lstream_mirror
    make -j1 lstream_schemas
fi
unset CAPNP_SKIP_CHECK
make -j"$(nproc)"
mkdir -p "${TOOLS}/${DOOR_NAME}/bin"
binary=""
for p in door release/door; do
    if [ -f "$p" ]; then
        binary="$p"
        break
    fi
done
if [ -z "$binary" ]; then
    echo "[ERROR] door binary not found after build" >&2
    ls -la
    exit 1
fi
mv "$binary" "${TOOLS}/${DOOR_NAME}/bin/door"
# Keep the pre-rename command name (LibMan) working
ln -s door "${TOOLS}/${DOOR_NAME}/bin/libman"

# Copy the capnp shared libraries that door was linked against so the
# binary can find them at runtime (capnp is built from source into
# capnp-install/ and is NOT part of the base runtime image).
CAPNP_LIB_DIR="/tmp/${DOOR_NAME}/capnp-install/lib"
mkdir -p "${TOOLS}/${DOOR_NAME}/lib"
if [ -d "${CAPNP_LIB_DIR}" ]; then
    find "${CAPNP_LIB_DIR}" \( -name "*.so" -o -name "*.so.*" \) -exec cp -a {} "${TOOLS}/${DOOR_NAME}/lib/" \;
fi

# Fix the binary RPATH so it resolves the capnp libraries relative to its
# own location (works regardless of the value of LD_LIBRARY_PATH).
apt-get -y install --no-install-recommends patchelf
patchelf --set-rpath '$ORIGIN/../lib' "${TOOLS}/${DOOR_NAME}/bin/door"

# Drop the debug and local symbols, the dynamic ones stay for plugins
find "${TOOLS}/${DOOR_NAME}" -type f \( -executable -o -name "*.so*" \) -exec strip --strip-unneeded {} \;

echo "${DOOR_NAME} ${DOOR_REPO_COMMIT}" > "${TOOLS}/${DOOR_NAME}/SOURCES"

# The build tree would stay in the image layer (several hundred MB or more)
cd / && rm -rf /tmp/*
