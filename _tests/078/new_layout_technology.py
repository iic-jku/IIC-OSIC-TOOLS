# SPDX-FileCopyrightText: 2026-2027 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Run in the KLayout GUI (klayout -e -rm) with $OUT set. Creates a new layout
# as "File/New Layout" does, writes its technology name to $OUT and exits.

import os

import pya

app = pya.Application.instance()


def create():
    timer.stop()
    cellview = app.main_window().create_layout(1)
    with open(os.environ["OUT"], "w", encoding="utf-8") as f:
        f.write(cellview.technology + "\n")
    app.exit(0)


# Wait for the event loop, so that every autorun macro has run.
timer = pya.QTimer()
timer.interval = 2000
timer.timeout = create
timer.start()
