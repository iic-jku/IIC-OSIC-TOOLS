#!/usr/bin/python3
# ========================================================================
# LVS (Layout-vs-Schematic) for Open-Source IC Design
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
# sak-lvs.py --help lists the options. The code is in sak_lvs.py, which other Python programs can import.
# ========================================================================

"""LVS with Magic+Netgen and KLayout, the command."""

import os
import sys

# also with PYTHONSAFEPATH set, and before another copy of the modules in PYTHONPATH
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))

try:
    import sak_lvs
except Exception as exc:  # pylint: disable=broad-except
    # Python itself would exit with 1, the code for findings
    print(f"[ERROR] The modules of sak-lvs cannot be loaded with {sys.executable}: {type(exc).__name__}: {exc}", file=sys.stderr)
    if "--json" in sys.argv:
        print('{"schema": 1, "tool": "sak-lvs", "status": "error", "error": "the modules of sak-lvs cannot be loaded", "exit_code": 5, "input": []}')
    sys.exit(5)

if __name__ == "__main__":
    sak_lvs.main()
