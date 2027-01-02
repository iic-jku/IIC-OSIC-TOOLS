#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

# This is our fork of nturley/netlistsvg, whose last commit is of January 2024. Branch
# iic-jku has the corrected drawings, the options, and the SPICE and Spectre netlists.
#
# The node_modules tree has about 20 MB in 2500 files. Bundled with esbuild, the
# program is one file of 2 MB that needs only the Node.js of the image.

# npm runs only here, the image has none. 10.x is the last series for Node.js 18.
NPM_VERSION="10.9.4"
NPM_SHA256="4bfba8a0c823024d1926ec9d97a37a00eb60fd2adf44b3d34a686fc32e8f51e4"

cd /tmp || exit 1
echo "[INFO] Installing netlistsvg"
git clone --filter=blob:none --no-checkout "${NETLISTSVG_REPO_URL}" "${NETLISTSVG_NAME}"
cd "${NETLISTSVG_NAME}" || exit 1
git checkout "${NETLISTSVG_REPO_COMMIT}"

wget --no-verbose --tries=5 -O /tmp/npm.tgz "https://registry.npmjs.org/npm/-/npm-${NPM_VERSION}.tgz"
echo "${NPM_SHA256}  /tmp/npm.tgz" | sha256sum -c -
mkdir -p /tmp/npm
tar xzf /tmp/npm.tgz -C /tmp/npm --strip-components=1 --no-same-owner

node /tmp/npm/bin/npm-cli.js ci --ignore-scripts --no-audit --no-fund

PREFIX="${TOOLS}/${NETLISTSVG_NAME}"
mkdir -p "${PREFIX}/bin" "${PREFIX}/lib" "${PREFIX}/licenses"
# esbuild reads the TypeScript source, so that built/ is not needed
sed -i "s#'../built/cli.js'#'../lib/cli.ts'#" bin/netlistsvg.js
# esbuild would apply the "use strict" of the start file to the whole bundle, but elkjs
# assigns undeclared variables, which strict mode refuses
sed -i "/^'use strict';\$/d" bin/netlistsvg.js
# elkjs loads web-worker only when asked for a worker, which netlistsvg does not do
node_modules/.bin/esbuild bin/netlistsvg.js --bundle --minify --platform=node --target=node18 \
	--external:web-worker --metafile=meta.json --outfile="${PREFIX}/bin/netlistsvg"
chmod 755 "${PREFIX}/bin/netlistsvg"
# The program reads the skin and the schema from ../lib
cp lib/default.svg lib/analog.svg lib/yosys.schema.json5 "${PREFIX}/lib/"

# Draw a digital and an analog inverter, since a wrong bundle fails only at run time
echo '{"modules":{"t":{"ports":{"a":{"direction":"input","bits":[2]},"y":{"direction":"output","bits":[3]}},"cells":{"i":{"type":"$_NOT_","port_directions":{"A":"input","Y":"output"},"connections":{"A":[2],"Y":[3]}}}}}}' > test.json
"${PREFIX}/bin/netlistsvg" test.json -o test.svg
grep -q "<svg" test.svg
printf '* inverter\n.subckt inv a y vdd vss\nM1 y a vss vss nmos w=1u l=1u\nM2 y a vdd vdd pmos w=1u l=1u\n.ends\n' > test.sp
"${PREFIX}/bin/netlistsvg" test.sp -o test_sp.svg
grep -q "<svg" test_sp.svg

# License texts of netlistsvg and of every package in the bundle
cp LICENSE "${PREFIX}/licenses/netlistsvg"
node - meta.json "${PREFIX}/licenses" << 'EOF'
const fs = require('fs'), path = require('path');
const [meta, out] = process.argv.slice(2);
const packages = new Set();
for (const file of Object.keys(JSON.parse(fs.readFileSync(meta)).inputs)) {
    const match = file.match(/^(.*node_modules\/((?:@[^/]+\/)?[^/]+))\//);
    if (match) packages.add(match[1]);
}
for (const dir of packages) {
    const info = JSON.parse(fs.readFileSync(path.join(dir, 'package.json')));
    const file = fs.readdirSync(dir).find((f) => /^licen[cs]e/i.test(f));
    const text = file ? fs.readFileSync(path.join(dir, file), 'utf8') : '';
    if (!text && !info.license) throw new Error(`${dir} names no license`);
    fs.writeFileSync(path.join(out, `${info.name.replace('/', '_')}-${info.version}`),
        `${info.name} ${info.version}, license ${info.license}, https://www.npmjs.com/package/${info.name}\n\n${text}`);
}
EOF

echo "${NETLISTSVG_NAME} ${NETLISTSVG_REPO_COMMIT}" > "${PREFIX}/SOURCES"
