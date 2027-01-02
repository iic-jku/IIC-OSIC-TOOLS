#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail
cd /tmp || exit 1

# On x86_64, restrict to x86-64-v2 to avoid AVX-512 instructions that are not
# available on most consumer CPUs (build machines may support AVX-512).
if [ "$(uname -m)" = "x86_64" ]; then
    MARCH_FLAGS="-march=x86-64-v2"
else
    MARCH_FLAGS=""
fi
OPENVAF_OPTIONS="--target_cpu generic"

# Build our own static Boost: the distro's Boost is new enough since Ubuntu 26.04,
# but it is compiled without the macro below, and the macro must match on both sides.
#
# BOOST_PROCESS_V2_DISABLE_PIDFD_OPEN: Boost.Process v2 picks its process handle
# at compile time, from whether the *build* host's headers define SYS_pidfd_open
# (they always do on Ubuntu). It then constructs an asio descriptor from
# syscall(SYS_pidfd_open, ...) with no runtime fallback, so on a host kernel
# older than 5.3 -- RHEL/Rocky/Alma 8 ship 4.18 -- the syscall returns ENOSYS and
# assign(-1) throws "assign: Bad file descriptor" out of a constructor, which
# aborts the process. VACASK spawns Python through boost::process (runProcess()
# in lib/processutils.cpp), so every deck with a postprocess(PYTHON, ...) died on
# such hosts; regression test 029 is the one that catches it. The macro selects
# the signal-based process handle instead, which needs no pidfd. It has to be set
# for the Boost build *and* for the VACASK compile, since it changes a type both
# sides share.
BOOST_VERSION="1.88.0"
BOOST_DIR="boost_${BOOST_VERSION//./_}"
BOOST_ARCHIVE="${BOOST_DIR}.tar.gz"

wget -q "https://archives.boost.io/release/${BOOST_VERSION}/source/${BOOST_ARCHIVE}"
tar xf "${BOOST_ARCHIVE}"
cd "${BOOST_DIR}/tools/build"
./bootstrap.sh gcc
cd ../..
tools/build/b2 -j "$(nproc)" --with-filesystem --with-process --with-asio link=static toolset=gcc \
    define=BOOST_PROCESS_V2_DISABLE_PIDFD_OPEN \
    cxxflags="${MARCH_FLAGS}" cflags="${MARCH_FLAGS}"
cd ..

clone_vacask () {
	rm -rf "${VACASK_NAME}"
	if [ -z "${VACASK_REPO_COMMIT:-}" ]; then
		# No specific ref -> shallow clone the default branch for speed
		git clone --filter=blob:none --depth 1 "${VACASK_REPO_URL}" "${VACASK_NAME}"
		return
	fi
	# When a specific ref (branch, tag, or commit) is given try a shallow fetch of that ref.
	# Use --no-checkout so we can fetch a single ref shallowly without downloading history.
	git clone --filter=blob:none --no-checkout "${VACASK_REPO_URL}" "${VACASK_NAME}" || return 1

	# Try to fetch the exact ref shallowly. This usually works for branches and tags and
	# for commit SHAs on servers that allow fetching by SHA with depth.
	if git -C "${VACASK_NAME}" fetch --depth 1 origin "${VACASK_REPO_COMMIT}" >/dev/null 2>&1; then
		git -C "${VACASK_NAME}" checkout FETCH_HEAD
	else
		# Fallback: fetch all refs and tags, then checkout the requested ref (slower but reliable)
		git -C "${VACASK_NAME}" fetch --all --tags --prune &&
			git -C "${VACASK_NAME}" checkout "${VACASK_REPO_COMMIT}"
	fi
}

# Codeberg answers with HTTP 504 at times, so retry the clone and the checkout.
CLONE_ATTEMPTS=5
for attempt in $(seq 1 "${CLONE_ATTEMPTS}"); do
	if clone_vacask; then
		break
	fi
	if [ "${attempt}" -eq "${CLONE_ATTEMPTS}" ]; then
		echo "[ERROR] Could not clone ${VACASK_REPO_URL}"
		exit 1
	fi
	echo "[WARNING] Cloning ${VACASK_REPO_URL} failed (attempt ${attempt} of ${CLONE_ATTEMPTS}), retrying in $((attempt * 30)) s"
	sleep $((attempt * 30))
done
cd "${VACASK_NAME}" || exit 1

# VACASK's README asks for the OpenMP build of OpenBLAS. The system default is
# the pthreads build, which starts one thread per logical CPU (up to 64) when it
# loads, before vacask applies its -b 1. The RUNPATH loads the OpenMP build
# (libopenblas0-openmp in base) for vacask alone.
OPENBLAS_OPENMP_DIR="/usr/lib/$(gcc -print-multiarch)/openblas-openmp"

mkdir -p build && cd build
cmake -G Ninja -S .. -B . \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_RPATH="${OPENBLAS_OPENMP_DIR}" \
    -DCMAKE_CXX_FLAGS="${MARCH_FLAGS} -DBOOST_PROCESS_V2_DISABLE_PIDFD_OPEN" \
    -DCMAKE_C_FLAGS="${MARCH_FLAGS}" \
    -DOPENVAF_OPTIONS="${OPENVAF_OPTIONS}" \
    -DOPENVAF_DIR="${TOOLS}/openvaf/bin" \
    -DBoost_ROOT="/tmp/${BOOST_DIR}" \
    -DBoost_DIR="/tmp/${BOOST_DIR}/stage/lib/cmake/Boost-${BOOST_VERSION}"
cmake --build . -j "$(nproc)"
cmake --install . --prefix "${TOOLS}/${VACASK_NAME}" --strip

# Replace the installed openvaf-r copy with a link to the openvaf image's
# binary. vacask looks for openvaf-r next to its own executable before PATH,
# so .va loads work even when $TOOLS/bin is not on PATH (non-login shells,
# see https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/375).
rm -f "${TOOLS}/${VACASK_NAME}/bin/openvaf-r"
ln -s ../../openvaf/bin/openvaf-r "${TOOLS}/${VACASK_NAME}/bin/openvaf-r"

# Keep `from rawfile import rawread` working. VACASK 999861d moved rawfile.py
# into the package vacask, which broke every postprocess script written for the
# old layout (e.g. the SG13CMOS_SPARX plot scripts of test 022). The alias makes
# rawfile the very module vacask.rawfile.
cat > "${TOOLS}/${VACASK_NAME}/lib/vacask/python/rawfile.py" <<'EOF'
# Compatibility alias added by IIC-OSIC-TOOLS: rawfile is vacask.rawfile.
import sys
import vacask.rawfile
sys.modules[__name__] = vacask.rawfile
EOF

echo "${VACASK_NAME} ${VACASK_REPO_COMMIT:-HEAD}" > "${TOOLS}/${VACASK_NAME}/SOURCES"

# Cleanup build artifacts
cd /tmp && rm -rf "${BOOST_DIR}" "${BOOST_ARCHIVE}" "${VACASK_NAME}"
