#!/usr/bin/env python3
# ========================================================================
# DRC (Design Rule Check) for Open-Source IC Design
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
# sak-drc.py --help lists the options. The code is in sak_drc.py, which other Python programs can import.
# ========================================================================

"""DRC with Magic, KLayout, gdscheck and DaVinci, the command."""

import sak_drc

if __name__ == "__main__":
    sak_drc.main()
