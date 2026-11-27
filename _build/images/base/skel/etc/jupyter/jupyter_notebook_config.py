# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
c = get_config()

# Serve on all interfaces, work in /foss/designs, no auth token
c.NotebookApp.ip = '0.0.0.0'
c.NotebookApp.notebook_dir = '/foss/designs'
c.NotebookApp.password = ''
c.NotebookApp.token = ''
