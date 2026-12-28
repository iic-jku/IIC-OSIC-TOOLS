#!/usr/bin/python3
# ========================================================================
# PEX (Parasitic Extraction) for Open-Source IC Design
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
# sak-pex.py --help lists the options. The code is in sak_pex.py, which other Python programs can import.
# ========================================================================

"""PEX with Magic or the kpex 2.5D engine, the command."""

import os
import sys

# also with PYTHONSAFEPATH set, and before another copy of the modules in PYTHONPATH
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))

import sak_pex  # noqa: E402  pylint: disable=wrong-import-position

if __name__ == "__main__":
    sak_pex.main()
