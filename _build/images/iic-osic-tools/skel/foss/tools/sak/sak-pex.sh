#!/bin/sh
# ========================================================================
# PEX (Parasitic Extraction) Script for Open-Source IC Design
#
# SPDX-FileCopyrightText: 2021-2027 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# SPDX-License-Identifier: Apache-2.0
#
# Runs sak-pex.py from the same directory. This is the name that users, scripts and the alias iic-pex.sh call.
# ========================================================================

# The Python of the image, not the first one in PATH: PYTHONPATH holds its standard library, so in a virtual environment with another version even "import re" fails.
PYTHON=/usr/bin/python3
if [ ! -x "$PYTHON" ]; then
	echo "[ERROR] $PYTHON could not be found!"
	exit 5
fi

# the name for the usage text
export SAK_PROG="$0"
exec "$PYTHON" "$(dirname "$(realpath "$0")")/sak-pex.py" "$@"
