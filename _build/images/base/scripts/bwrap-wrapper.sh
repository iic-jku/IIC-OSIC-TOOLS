#!/bin/sh
# SPDX-FileCopyrightText: 2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Installed as /usr/bin/bwrap, the real binary is diverted to bwrap.distrib.
#
# gdk-pixbuf on Ubuntu 26.04 decodes images through glycin, which runs each
# loader in a bwrap sandbox. glycin first probes bwrap (the probe runs
# /usr/bin/true) and falls back to unsandboxed loaders only if the probe fails
# with SIGSYS or one of a few known namespace errors. In rootless Podman bwrap
# fails with "Can't mount devpts on /newroot/dev/pts", which is not on that
# list, so glycin keeps using bwrap and every image load fails (the XFCE session
# then aborts in libwnck). Report any failed probe with a message glycin knows.
# Real sandbox runs pass through unchanged, so hosts where bwrap works keep the
# sandbox. Drop once glycin treats every failed probe as blocked (checked
# against glycin main, 2026-12: still the fixed list in check_bwrap_syscalls_blocked).

BWRAP=/usr/bin/bwrap.distrib

for last; do :; done
if [ "${last:-}" = "/usr/bin/true" ]; then
	"$BWRAP" "$@" && exit 0
	echo "bwrap: Creating new namespace failed (probe failed, reported for glycin)" >&2
	exit 1
fi
exec "$BWRAP" "$@"
