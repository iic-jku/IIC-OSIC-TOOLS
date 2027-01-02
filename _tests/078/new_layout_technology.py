# SPDX-FileCopyrightText: 2026-2027 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Run in the KLayout GUI (klayout -e -rm) with $OUT set. Creates a new layout
# as "File/New Layout" does, writes its technology name and the keys of the DRC
# and LVS menu entries of both IHP PDKs to $OUT, one line each, and exits.

import os

import pya

app = pya.Application.instance()


def create():
    timer.stop()
    cellview = app.main_window().create_layout(1)
    menu = app.main_window().menu()
    tech = cellview.technology
    paths = [f"{tech}_menu.macro_in_menu_{tech}_{entry}" for entry in ("drc", "drc_options", "lvs", "lvs_options")]
    keys = [menu.action(path).effective_shortcut() if menu.is_valid(path) else "" for path in paths]
    with open(os.environ["OUT"], "w", encoding="utf-8") as f:
        f.write(tech + "\n" + " ".join(key or "none" for key in keys) + "\n")
    app.exit(0)


# Wait for the event loop, so that every autorun macro has run.
timer = pya.QTimer()
timer.interval = 2000
timer.timeout = create
timer.start()
