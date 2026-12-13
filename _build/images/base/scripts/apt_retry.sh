#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

# Sourced by the APT steps of the base and base-dev images, not run on its own.
#
# apt_retry runs an apt-get command up to 3 times, with a fresh "apt-get update"
# before each new attempt. The servers behind security.ubuntu.com do not sync at
# the same time: on 2026-12-09, 2 of 9 returned 404 for the libheif
# 1.17.6-1ubuntu4.11 packages for hours while the index already listed them
# (issue #517). A new attempt opens a new connection, which can reach another
# server. Not a workaround with an upstream fix to wait for: mirror lag can
# happen at any security update.

apt_retry() {
	local attempt
	for attempt in 1 2 3; do
		if "$@"; then
			return 0
		fi
		if [ "$attempt" -lt 3 ]; then
			echo "[WARNING] '$*' failed (attempt $attempt of 3), retrying in 60 s."
			sleep 60
			apt-get -y update || true
		fi
	done
	echo "[ERROR] '$*' failed after 3 attempts."
	return 1
}
