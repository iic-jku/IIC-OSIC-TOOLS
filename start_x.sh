#!/bin/bash
# ========================================================================
# Start script for ICD@JKU docker images (X11)
#
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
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
# ========================================================================

SOCAT_PID=""
XHOST_DO_RESET=""
XHOST_MAC_DO_RESET=""
XAUTH_TMP=""

trap cleanup EXIT
cleanup() {
    if [ -n "${SOCAT_PID}" ]; then
        echo "Stopping socat..."
        kill "${SOCAT_PID}" 2>/dev/null || true
        wait "${SOCAT_PID}" 2>/dev/null || true
        echo "socat stopped."
    fi

    if [ -n "${XHOST_DO_RESET}" ]; then
        ${ECHO_IF_DRY_RUN} xhost - > /dev/null
    fi

    if [ -n "${XHOST_MAC_DO_RESET}" ]; then
        ${ECHO_IF_DRY_RUN} xhost -localhost > /dev/null 2>&1 || true
    fi

    if [ -n "${XAUTH_TMP}" ] && [ -f "${XAUTH_TMP}" ]; then
        rm -f "${XAUTH_TMP}"
    fi
}


if [ -n "${DRY_RUN}" ]; then
	echo "[INFO] This is a dry run, all commands will be printed to the shell (Commands printed but not executed are marked with $)!"
	# Print to a copy of stdout, since some commands send their output to /dev/null
	exec 3>&1
	print_command() { echo "$" "$@" >&3; }
	ECHO_IF_DRY_RUN="print_command"
fi

# --- BEGIN common startup helpers (keep identical in all start_*.sh) ---
# Settings persisted by install.sh. It uses ": ${VAR:=value}", so the environment wins.
IIC_OSIC_TOOLS_CONF="${IIC_OSIC_TOOLS_CONF:-${XDG_CONFIG_HOME:-$HOME/.config}/iic-osic-tools/env}"
if [ -r "${IIC_OSIC_TOOLS_CONF}" ]; then
	# shellcheck source=/dev/null
	. "${IIC_OSIC_TOOLS_CONF}"
	[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Loaded settings from ${IIC_OSIC_TOOLS_CONF}."
fi

# SELinux enabled in the host kernel? False on non-SELinux Linux, WSL and macOS.
host_selinux_enabled() {
	if command -v selinuxenabled > /dev/null 2>&1; then
		selinuxenabled
	else
		[ -f /sys/fs/selinux/enforce ]
	fi
}

# Watch a detached container for $1 seconds (default 2) and dump its log if it
# dies, which would otherwise pass unnoticed. Returns 1 if it stopped.
check_container_alive() {
	local timeout=${1:-2}
	local i
	if [ -n "${ECHO_IF_DRY_RUN}" ] || [ -n "${IIC_OSIC_TOOLS_NO_STARTUP_CHECK}" ]; then
		return 0
	fi
	[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Verifying that the container stays up (up to ${timeout}s) ..."
	for ((i=1; i<=timeout; i++)); do
		sleep 1
		if [ "$(${CONTAINER_ENGINE} inspect -f '{{.State.Running}}' "${CONTAINER_NAME}" 2>/dev/null)" != "true" ]; then
			echo "[ERROR] Container ${CONTAINER_NAME} stopped ${i}s after it was started."
			echo "[ERROR] Last lines of \"${CONTAINER_ENGINE} logs ${CONTAINER_NAME}\":"
			${CONTAINER_ENGINE} logs --tail 20 "${CONTAINER_NAME}" 2>&1 | sed -e 's/^/    /'
			return 1
		fi
	done
	return 0
}

# Errors logged during startup while the container itself stays up.
check_container_log_errors() {
	local errs
	if [ -n "${ECHO_IF_DRY_RUN}" ] || [ -n "${IIC_OSIC_TOOLS_NO_STARTUP_CHECK}" ]; then
		return 0
	fi
	errs=$(${CONTAINER_ENGINE} logs "${CONTAINER_NAME}" 2>&1 | grep -F "[ERROR]" | head -n 5)
	if [ -n "${errs}" ]; then
		echo "[WARNING] The container is running, but reported errors during startup:"
		echo "    ${errs//$'\n'/$'\n'    }"
		echo "[HINT] If the terminal window opened anyway, these can usually be ignored."
		selinux_failure_hint
	fi
}

# Hints for a failed startup on an SELinux host.
selinux_failure_hint() {
	[[ "$OSTYPE" == "linux"* ]] || return 0
	host_selinux_enabled || return 0
	if [ -n "${SELINUX_LABEL}" ]; then
		echo "[HINT] SELinux is enabled, and the container was created with \"--security-opt label=${SELINUX_LABEL}\"."
		echo "[HINT] Check for remaining denials with \"sudo ausearch -m avc -ts recent\", see README section 5.1.1."
	else
		echo "[HINT] SELinux is enabled, but the workaround is switched off via IIC_OSIC_TOOLS_SELINUX_LABEL."
		echo "[HINT] Without it the container cannot access the host X11/Wayland sockets and ${DESIGNS}, see README section 5.1.1."
	fi
}
# Rootless Podman cannot remap file ownership on the fly, so the first container
# with --userns=keep-id per image makes a chown'ed copy of every layer.
keep_id_copy_notice() {
	echo "${DOCKER_EXTRA_PARAMS}" | grep -qE -- "--userns[= ]keep-id" || return 0
	echo "[INFO] With --userns=keep-id, Podman makes an ID-mapped copy of the image on the first start of each image version."
	echo "[INFO] This can take several minutes without any progress output and needs about as much disk space as the image. Do not interrupt it."
	echo "[HINT] CONTAINER_USER=0 CONTAINER_GROUP=0 avoids the copy, see README section 5.1."
}
# --- END common startup helpers ---

# Select the container engine (Docker or Podman), can be overridden by
# setting CONTAINER_ENGINE.
if [ -z ${CONTAINER_ENGINE+z} ]; then
	if command -v docker > /dev/null 2>&1; then
		CONTAINER_ENGINE="docker"
	elif command -v podman > /dev/null 2>&1; then
		CONTAINER_ENGINE="podman"
	else
		echo "[ERROR] No container engine found, please install Docker or Podman!"
		exit 1
	fi
	[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Container engine auto-set to ${CONTAINER_ENGINE}."
fi

# Detect Podman, and Podman rootless mode on Linux (the docker CLI can also
# be the podman-docker alias, so check the version string).
if ${CONTAINER_ENGINE} --version 2>/dev/null | grep -qi "podman"; then
	ENGINE_IS_PODMAN=1
	if [[ "$OSTYPE" == "linux"* ]] && ${CONTAINER_ENGINE} info --format '{{.Host.Security.Rootless}}' 2>/dev/null | grep -qi "true"; then
		ENGINE_IS_ROOTLESS=1
		[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Podman rootless mode detected."
	fi
fi

if [ -z ${CONTAINER_NAME+z} ]; then
	CONTAINER_NAME="iic-osic-tools_xserver_uid_"$(id -u)
fi

# Check if the container exists and if it is running.
if [ "$(${CONTAINER_ENGINE} ps -q -f name="${CONTAINER_NAME}")" ]; then
	echo "[WARNING] Container is running!"
	echo "[HINT] It can also be stopped with \"${CONTAINER_ENGINE} stop ${CONTAINER_NAME}\" and removed with \"${CONTAINER_ENGINE} rm ${CONTAINER_NAME}\" if required."
	echo
	echo -n "Press \"s\" to stop, and \"r\" to stop & remove: "
	read -r -n 1 k </dev/tty
	echo
	if [[ $k = s ]] ; then
		${ECHO_IF_DRY_RUN} "${CONTAINER_ENGINE}" stop "${CONTAINER_NAME}"
	elif [[ $k = r ]] ; then
		${ECHO_IF_DRY_RUN} "${CONTAINER_ENGINE}" stop "${CONTAINER_NAME}"
		${ECHO_IF_DRY_RUN} "${CONTAINER_ENGINE}" rm "${CONTAINER_NAME}"
	fi
fi

# Fixed potential errors in the container due to reduced access to syscalls.
PARAMS="--security-opt seccomp=unconfined"
# SET YOUR DESIGN PATH RIGHT!
if [ -z ${DESIGNS+z} ]; then
	DESIGNS=$HOME/eda/designs
	[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Design directory auto-set to $DESIGNS."
fi
# a relative path starts here: Docker takes a name without a slash as a volume, which is empty (C:/ is a path in Git Bash).
# The shell leaves a quoted ~ as it is. Docker refuses ~user, as before.
[[ "$DESIGNS" == "~" || "$DESIGNS" == "~/"* ]] && DESIGNS="$HOME${DESIGNS:1}"
if [[ -n "$DESIGNS" && "$DESIGNS" != [/~]* && "$DESIGNS" != [A-Za-z]:* ]]; then
	DESIGNS="$PWD/$DESIGNS"
fi

if [ -z ${DOCKER_USER+z} ]; then
	DOCKER_USER="hpretl"
fi

if [ -z ${DOCKER_IMAGE+z} ]; then
	DOCKER_IMAGE="iic-osic-tools"
fi

if [ -z ${DOCKER_TAG+z} ]; then
	DOCKER_TAG="latest"
fi

# Fully qualify the image name (Podman does not resolve short names
# non-interactively); set DOCKER_REGISTRY="" or "none" to use unqualified names.
if [ -z ${DOCKER_REGISTRY+z} ]; then
	DOCKER_REGISTRY="docker.io"
fi
IMAGE_PREFIX="${DOCKER_REGISTRY}/"
if [ -z "${DOCKER_REGISTRY}" ] || [ "${DOCKER_REGISTRY}" = "none" ]; then
	IMAGE_PREFIX=""
fi
# A DOCKER_USER that contains "." or ":", or is "localhost", already names a
# registry (e.g. "myregistry:5000"), so the image name must not be prefixed.
case "${DOCKER_USER}" in
	*.* | *:* | localhost) IMAGE_PREFIX="" ;;
esac
# An empty DOCKER_USER means the image sits at the root of the registry.
IMAGE_PATH="${DOCKER_IMAGE}"
if [ -n "${DOCKER_USER}" ]; then
	IMAGE_PATH="${DOCKER_USER}/${DOCKER_IMAGE}"
fi
IMAGE_NAME="${IMAGE_PREFIX}${IMAGE_PATH}:${DOCKER_TAG}"

if [[ "$OSTYPE" == "linux"* ]]; then
	[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Auto detected Linux."
	# Should also be a sensible default
	if [ -z ${CONTAINER_USER+z} ]; then
	        CONTAINER_USER=$(id -u)
	fi

	if [ -z ${CONTAINER_GROUP+z} ]; then
	        CONTAINER_GROUP=$(id -g)
	fi

	# The container creates a per-user XDG_RUNTIME_DIR (/tmp/runtime-<uid>,
	# owned by the container user with mode 0700 as the XDG spec requires)
	# at startup itself; only pass one when explicitly overridden via
	# CONTAINER_XDG_RUNTIME_DIR.
	if [ -n "${CONTAINER_XDG_RUNTIME_DIR}" ]; then
		PARAMS="${PARAMS} -e XDG_RUNTIME_DIR=${CONTAINER_XDG_RUNTIME_DIR}"
	fi

	# In Podman rootless mode, keep the host UID/GID inside the container for
	# X11/Wayland socket access and bind-mount file ownership (see README 5.1).
	if [ -n "${ENGINE_IS_ROOTLESS}" ] && [ "${CONTAINER_USER}" != "0" ]; then
		if ! echo "${DOCKER_EXTRA_PARAMS}" | grep -q "userns"; then
			[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Adding --userns=keep-id for Podman rootless mode."
			DOCKER_EXTRA_PARAMS="${DOCKER_EXTRA_PARAMS} --userns=keep-id"
		fi
	fi

	# Check if Docker is running on Docker Desktop or classic engine
	docker_info=$(${CONTAINER_ENGINE} version --format '{{.Server.Version}} {{.Server.Os}} {{.Server.Platform.Name}}' 2>/dev/null)

	if echo "$docker_info" | grep -iq "Docker Desktop"; then
		# We are running on Docker Desktop, means no forwarded special files...
		if [ -z ${DISP+z} ]; then
			DISP="host.docker.internal:0"
			if [[ $(type -P "xhost") ]]; then
				${ECHO_IF_DRY_RUN} xhost + > /dev/null
				XHOST_DO_RESET=1
			else
				echo "[WARNING] xhost could not be found, access control to the X server might need to be managed manually!"
			fi
			# If we are running in Wayland, we are using Xwayland. For that we assume that no TCP interface is available.
			# Therefore we have to socat the socket. For X11, this should not be needed.
			echo "Starting socat to enable TCP connections to the X-Server from the container."
			if [[ $(type -P "socat") ]]; then
				#DISPLAY_NUM=$(echo $DISPLAY | sed 's/^[^:]*:\([0-9]*\).*/\1/')
				DISPLAY_NUM=${DISPLAY#*:}
				DISPLAY_NUM=${DISPLAY_NUM%%.*}
				socat TCP-LISTEN:6000,reuseaddr,fork UNIX-CONNECT:/tmp/.X11-unix/X$DISPLAY_NUM &
				SOCAT_PID=$!
				echo "Started socat with PID ${SOCAT_PID} in the background.."
			else
				echo "[ERROR] socat could not be found! This is required to use the X11 mode with Docker Desktop (On Ubuntu/Debian, install it with e.g.: sudo apt -y install socat)"
				exit 1
			fi
		fi
		# Always for indirect rendering on MacOS with XQuartz
		FORCE_LIBGL_INDIRECT=1	
	else
		#We run the Docker-CE runtime, which can access special files.
		if [ -z ${XSOCK+z} ]; then
			if [ -d "/tmp/.X11-unix" ]; then
				XSOCK="/tmp/.X11-unix"
			else
				echo "[ERROR] X11 socket could not be found. Please set it manually!"
				exit 1
			fi
		fi
		if [ -z ${DISP+z} ]; then
			if [ -z ${DISPLAY+z} ]; then
				echo "[ERROR] No DISPLAY set!"
				exit 1
			else
				DISP=$DISPLAY
			fi
		fi

		# The Docker snap runs its daemon with a private /tmp, so host files under
		# /tmp (the X11 sockets, the cookie file below) are invisible to it, and
		# bind-mounting them silently yields empty directories.
		if [ -z "${ENGINE_IS_PODMAN}" ] && ${CONTAINER_ENGINE} info --format '{{.DockerRootDir}}' 2>/dev/null | grep -q "^/var/snap/docker/"; then
			DOCKER_IS_SNAP=1
			[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Docker snap detected, keeping the Xauthority file out of /tmp."
		fi

		# A display on localhost:N comes from SSH X11 forwarding. sshd listens on
		# TCP port 6000+N on the host loopback only and creates no socket in XSOCK,
		# so the container has to share the host network to reach it.
		case "${DISP}" in
			localhost:* | 127.0.0.1:*)
				if echo "${DOCKER_EXTRA_PARAMS}" | grep -qE -- "--net(work)?[= ]"; then
					[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] SSH X11 forwarding detected, keeping the network option from DOCKER_EXTRA_PARAMS."
				else
					[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] SSH X11 forwarding detected (DISPLAY=${DISP}), adding --net=host."
					DOCKER_EXTRA_PARAMS="${DOCKER_EXTRA_PARAMS} --net=host"
				fi
				;;
			*)
				if [ -n "${DOCKER_IS_SNAP}" ]; then
					echo "[WARNING] The Docker snap cannot see the X11 sockets in /tmp, so DISPLAY=${DISP} will most likely not be reachable from the container."
					echo "[HINT] Install Docker CE from Docker's apt repository instead of the snap (e.g. with install.sh)."
				fi
				;;
		esac

		PARAMS="$PARAMS -v $XSOCK:/tmp/.X11-unix:rw"

		# Auto-detect XDG_RUNTIME_DIR if not set (e.g., when running with sudo or in some rootless setups)
		if [ -z "${XDG_RUNTIME_DIR}" ]; then
			XDG_RUNTIME_DIR_AUTO="/run/user/$(id -u)"
			if [ -d "${XDG_RUNTIME_DIR_AUTO}" ]; then
				XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR_AUTO}"
				[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] XDG_RUNTIME_DIR not set, auto-detected as ${XDG_RUNTIME_DIR}."
			else
				[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[WARNING] XDG_RUNTIME_DIR not set, Wayland forwarding will be skipped."
			fi
		fi

		# For testing for the Wayland-Display, we simply assume that XDG_RUNTIME_DIR is set correctly.
		if [ -z ${WAYLAND_DISP+z} ]; then
			WAYLAND_SOCK="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
			WAYLAND_DISP="$WAYLAND_DISPLAY"
			[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Assuming Wayland Socket ${WAYLAND_SOCK}."
		else
			WAYLAND_SOCK="$XDG_RUNTIME_DIR/$WAYLAND_DISP"
		fi

		if [ -S "$WAYLAND_SOCK" ]; then
			[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Wayland Socket exists, forwarding..."
			# Mount the socket at a neutral path; the in-container profile
			# script links it into the per-user XDG_RUNTIME_DIR (bind-mounting
			# it there directly would re-create that directory root-owned).
			if [ -n "${CONTAINER_XDG_RUNTIME_DIR}" ]; then
				WAYLAND_MOUNT_DIR="${CONTAINER_XDG_RUNTIME_DIR}"
			else
				WAYLAND_MOUNT_DIR="/tmp/host-wayland"
			fi
			PARAMS="${PARAMS} -v ${WAYLAND_SOCK}:${WAYLAND_MOUNT_DIR}/${WAYLAND_DISP}:rw -e WAYLAND_DISPLAY=${WAYLAND_DISP}"
		else
			[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[WARNING] Wayland socket could not be found. Falling back to X11."
		fi

		if [ -z ${XAUTH+z} ]; then
			# Senseful defaults (uses XAUTHORITY Shell variable if set, or the default .Xauthority -file in the caller home directory)
			if [ -z ${XAUTHORITY+z} ]; then
				if [ -f "$HOME/.Xauthority" ]; then
					XAUTH="$HOME/.Xauthority"
				else
					echo "[ERROR] Xauthority could not be found. Please set it manually!"
					exit 1
				fi
			else
				XAUTH=$XAUTHORITY
			fi
			# Thanks to https://stackoverflow.com/a/25280523
			XAUTH_TMP_TEMPLATE="/tmp/.${CONTAINER_NAME}_xauthority.XXXXXX"
			if [ -n "${DOCKER_IS_SNAP}" ]; then
				# The snap can only read non-hidden paths below $HOME.
				mkdir -p "$HOME/eda"
				XAUTH_TMP_TEMPLATE="$HOME/eda/${CONTAINER_NAME}_xauthority.XXXXXX"
			fi
			if ! XAUTH_TMP=$(mktemp "${XAUTH_TMP_TEMPLATE}"); then
				echo "[ERROR] Failed to create temporary Xauthority file."
				exit 1
			fi
			if [ -z "${ECHO_IF_DRY_RUN}" ]; then
				xauth -f "${XAUTH}" nlist "${DISP}" | sed -e 's/^..../ffff/' | xauth -f "${XAUTH_TMP}" nmerge -
			else
				echo "\$ xauth -f ${XAUTH} nlist ${DISP} | sed -e 's/^..../ffff/' | xauth -f ${XAUTH_TMP} nmerge -"
			fi
			XAUTH=${XAUTH_TMP}
		fi
		PARAMS="$PARAMS -v $XAUTH:/headless/.xauthority:rw -e XAUTHORITY=/headless/.xauthority"
		if [ -d "/dev/dri" ]; then
			[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] /dev/dri detected, forwarding GPU for graphics acceleration."
			PARAMS="${PARAMS} --device=/dev/dri:/dev/dri"
		else
			[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] No /dev/dri detected!"
			FORCE_LIBGL_INDIRECT=1
		fi

	fi

elif [[ "$OSTYPE" == "darwin"* ]]; then
	if [ -z ${CONTAINER_USER+z} ]; then
	        CONTAINER_USER=1000
	fi

	if [ -z ${CONTAINER_GROUP+z} ]; then
	        CONTAINER_GROUP=1000
	fi
	if [ -z ${DISP+z} ]; then
		if [ -n "${ENGINE_IS_PODMAN}" ]; then
			# Podman machine resolves the host as host.containers.internal.
			DISP="host.containers.internal:0"
		else
			DISP="host.docker.internal:0"
		fi
		if [[ $(type -P "xhost") ]]; then
			${ECHO_IF_DRY_RUN} xhost +localhost > /dev/null
			# Note: do NOT reset xhost on script exit. The container is started
			# detached on macOS and keeps running after this script returns, so
			# the localhost grant must persist for X11 forwarding to work.
		else
			echo "[WARNING] xhost could not be found, access control to the X server must be managed manually!"
		fi
	fi
	if [ "$(defaults read org.xquartz.x11 enable_iglx 2>/dev/null)" = 0 ]; then
		${ECHO_IF_DRY_RUN} defaults write org.xquartz.x11 enable_iglx 1
		echo "[INFO] Enabled XQuartz OpenGL for indirect rendering."
		echo "[ERROR] Please restart XQuartz!"
		exit 1
	fi
	# Always for indirect rendering on MacOS with XQuartz
	FORCE_LIBGL_INDIRECT=1
else
	echo "[ERROR] Not setup for ${OSTYPE}!"
	exit 1
fi

if [ -n "${FORCE_LIBGL_INDIRECT}" ]; then
	[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Using indirect rendering."
	PARAMS="${PARAMS} -e LIBGL_ALWAYS_INDIRECT=1"
fi

# Check for UIDs and GIDs below 1000, except 0 (root)
if [[ ${CONTAINER_USER} -ne 0 ]]  &&  [[ ${CONTAINER_USER} -lt 1000 ]]; then
        prt_str="# [WARNING] Selected User ID ${CONTAINER_USER} is below 1000. This ID might interfere with User-IDs inside the container and cause undefined behavior! #"
        printf -- '#%.0s' $(seq 1 ${#prt_str})
        echo
        echo "${prt_str}"
        printf -- '#%.0s' $(seq 1 ${#prt_str})
        echo
fi

if [[ ${CONTAINER_GROUP} -ne 0 ]]  && [[ ${CONTAINER_GROUP} -lt 1000 ]]; then
        prt_str="# [WARNING] Selected Group ID ${CONTAINER_GROUP} is below 1000. This ID might interfere with Group-IDs inside the container and cause undefined behavior! #"
        printf -- '#%.0s' $(seq 1 ${#prt_str})
        echo
        echo "${prt_str}"
        printf -- '#%.0s' $(seq 1 ${#prt_str})
        echo
fi

# On Apple Silicon the Linux VM behind the container engine advertises SVE2 in
# HWCAP2 while base SVE is missing from HWCAP, which cannot happen on real
# hardware, and SVE instructions trap. The AWS-LC/OpenSSL CPU probe trusts the
# SVE2 bit and runs one at library load time, so anything using that dispatch
# (cryptography, and hence cocotb simulations) dies with SIGILL. Pinning
# OPENSSL_armcap makes the probe use the given mask instead of detecting the
# capabilities; 0 is the safe choice and only costs ARM crypto acceleration.
# See KNOWN_ISSUES.md. Export OPENSSL_armcap to pin another mask, or export it
# empty to switch this off.
if [[ "$OSTYPE" == "darwin"* ]] && [ "$(uname -m)" = "arm64" ]; then
	ARMCAP="${OPENSSL_armcap-0}"
	if [ -n "${ARMCAP}" ]; then
		DOCKER_EXTRA_PARAMS="${DOCKER_EXTRA_PARAMS} -e OPENSSL_armcap=${ARMCAP}"
	fi
fi

# --- BEGIN common SELinux workaround (keep identical in all start_*.sh) ---
# On SELinux hosts the container runs as "container_t", while the bind-mounted
# X11/Wayland sockets keep "user_tmp_t" and the designs directory "user_home_t",
# so access to both is denied (issue #352). The GUI sockets belong to the host
# session and must not be relabeled, so type enforcement is switched off for
# this container; seccomp, capabilities and the user namespace are unaffected.
# See README section 5.1.1. Set IIC_OSIC_TOOLS_SELINUX_LABEL to another label
# option (e.g. "type:container_runtime_t"), or export it empty to switch off.
if [ -n "${IIC_OSIC_TOOLS_SELINUX_LABEL+z}" ]; then
	SELINUX_LABEL="${IIC_OSIC_TOOLS_SELINUX_LABEL}"
elif [[ "$OSTYPE" == "linux"* ]] && host_selinux_enabled; then
	SELINUX_LABEL="disable"
else
	SELINUX_LABEL=""
fi
if [ -n "${SELINUX_LABEL}" ]; then
	if echo "${DOCKER_EXTRA_PARAMS}" | grep -qE -- "--security-opt[= ]label="; then
		[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] An SELinux label option is already set in DOCKER_EXTRA_PARAMS, not adding another one."
	else
		[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] SELinux detected ($(getenforce 2>/dev/null || echo enabled)), adding \"--security-opt label=${SELINUX_LABEL}\" (see README section 5.1.1)."
		DOCKER_EXTRA_PARAMS="${DOCKER_EXTRA_PARAMS} --security-opt label=${SELINUX_LABEL}"
	fi
fi
# --- END common SELinux workaround ---

if [ -n "${IIC_OSIC_TOOLS_QUIET}" ]; then
	DOCKER_EXTRA_PARAMS="${DOCKER_EXTRA_PARAMS} -e IIC_OSIC_TOOLS_QUIET=1"
fi

if [ -n "${DOCKER_EXTRA_PARAMS}" ]; then
	PARAMS="${PARAMS} ${DOCKER_EXTRA_PARAMS}"
fi

# If the container exists but is exited, it can be restarted.
if [ "$(${CONTAINER_ENGINE} ps -aq -f name="${CONTAINER_NAME}")" ]; then
	echo "[WARNING] Container ${CONTAINER_NAME} exists."
	echo "[HINT] It can also be restarted with \"${CONTAINER_ENGINE} start ${CONTAINER_NAME}\" or removed with \"${CONTAINER_ENGINE} rm ${CONTAINER_NAME}\" if required."
	# --- BEGIN common create-time option check (keep identical in all start_*.sh) ---
	# Container options are fixed at create time, so "start" cannot pick up a new flag.
	CREATED_OPTS=$(${CONTAINER_ENGINE} inspect -f '{{range .HostConfig.SecurityOpt}}{{.}} {{end}}' "${CONTAINER_NAME}" 2>/dev/null)
	if [ -n "${SELINUX_LABEL}" ] && [ -n "${CREATED_OPTS}" ] && ! echo "${CREATED_OPTS}" | grep -q "label="; then
		echo "[WARNING] The existing container was created without \"--security-opt label=${SELINUX_LABEL}\" and will not work on this SELinux host."
		echo "[HINT] Press \"r\" to remove it, then run this script again to re-create it."
	fi
	CREATED_ENV=$(${CONTAINER_ENGINE} inspect -f '{{range .Config.Env}}{{.}} {{end}}' "${CONTAINER_NAME}" 2>/dev/null)
	if [ -n "${ARMCAP}" ] && [ -n "${CREATED_ENV}" ] && ! echo "${CREATED_ENV}" | grep -q "OPENSSL_armcap="; then
		echo "[WARNING] The existing container was created without \"OPENSSL_armcap=${ARMCAP}\" and will crash with SIGILL on this Apple Silicon host (see KNOWN_ISSUES.md)."
		echo "[HINT] Press \"r\" to remove it, then run this script again to re-create it."
	fi
	# --- END common create-time option check ---
	CREATED_DISP=$(${CONTAINER_ENGINE} inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "${CONTAINER_NAME}" 2>/dev/null | sed -n 's/^DISPLAY=//p')
	if [ -n "${CREATED_DISP}" ] && [ "${CREATED_DISP}" != "${DISP}" ]; then
		echo "[WARNING] The existing container was created with DISPLAY=${CREATED_DISP}, but the current display is ${DISP}."
		echo "[HINT] Press \"r\" to remove it, then run this script again to re-create it."
	elif echo "${DOCKER_EXTRA_PARAMS}" | grep -q -- "--net=host" && [ "$(${CONTAINER_ENGINE} inspect -f '{{.HostConfig.NetworkMode}}' "${CONTAINER_NAME}" 2>/dev/null)" != "host" ]; then
		echo "[WARNING] The existing container was created without --net=host and cannot reach the SSH-forwarded display ${DISP}."
		echo "[HINT] Press \"r\" to remove it, then run this script again to re-create it."
	fi
	echo
	echo -n "Press \"s\" to start, and \"r\" to remove: "
	read -r -n 1 k </dev/tty
	echo
	if [[ $k = s ]] ; then
		# The xauthority bind-mount source is a temporary file under /tmp that
		# is removed on script exit and wiped on host reboot (e.g. WSL/Wayland).
		# Its name is also randomized per run, so it never matches the path
		# recorded in the existing container. On "docker start" Docker would then
		# recreate the missing source as a *directory* and fail to mount it onto
		# the file /headless/.xauthority. Recreate the recorded source as a file
		# (with the freshly generated cookie) before starting. See issue #300.
		if [ -z "${ECHO_IF_DRY_RUN}" ]; then
			XAUTH_SRC=$(${CONTAINER_ENGINE} inspect -f '{{range .Mounts}}{{if eq .Destination "/headless/.xauthority"}}{{.Source}}{{end}}{{end}}' "${CONTAINER_NAME}" 2>/dev/null)
			if [ -n "${XAUTH_SRC}" ] && [ ! -f "${XAUTH_SRC}" ]; then
				echo "[INFO] Recreating missing xauthority bind-mount source ${XAUTH_SRC} before restart."
				# Remove a stale directory that a previous failed start may have created.
				rm -rf "${XAUTH_SRC}"
				if [ -n "${XAUTH}" ] && [ -f "${XAUTH}" ]; then
					cp "${XAUTH}" "${XAUTH_SRC}"
				else
					: > "${XAUTH_SRC}"
				fi
				chmod 600 "${XAUTH_SRC}" 2>/dev/null || true
			fi
		fi
		if ! ${ECHO_IF_DRY_RUN} "${CONTAINER_ENGINE}" start "${CONTAINER_NAME}"; then
			echo "[ERROR] Could not start the container ${CONTAINER_NAME}."
			selinux_failure_hint
			exit 1
		fi
		if ! check_container_alive; then
			selinux_failure_hint
			exit 1
		fi
		check_container_log_errors
	elif [[ $k = r ]] ; then
		${ECHO_IF_DRY_RUN} "${CONTAINER_ENGINE}" rm "${CONTAINER_NAME}"
	fi
else
	[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Container does not exist, creating ${CONTAINER_NAME}. Please be patient, this can take a few minutes ..."
	keep_id_copy_notice
	# Finally, run the container, and set DISPLAY to the local display number
	${ECHO_IF_DRY_RUN} "${CONTAINER_ENGINE}" pull "${IMAGE_NAME}" > /dev/null
	# Docker would create a missing folder as root, and the user of the container could not write to it
	if [[ "$DESIGNS" == /* && ! -d "$DESIGNS" ]]; then
		[ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Creating the design directory $DESIGNS."
		${ECHO_IF_DRY_RUN} mkdir -p "$DESIGNS" || echo "[WARNING] Could not create $DESIGNS."
	fi
	# Disable SC2086, $PARAMS must be globbed and splitted.
	# shellcheck disable=SC2086
	if ! ${ECHO_IF_DRY_RUN} "${CONTAINER_ENGINE}" run -d --user "${CONTAINER_USER}:${CONTAINER_GROUP}" -e "DISPLAY=${DISP}" -v "${DESIGNS}":"/foss/designs":rw ${PARAMS} --name "${CONTAINER_NAME}" "${IMAGE_NAME}"; then
		echo "[ERROR] Could not create the container ${CONTAINER_NAME}."
		echo "[HINT] A leftover container can be removed with \"${CONTAINER_ENGINE} rm ${CONTAINER_NAME}\"."
		selinux_failure_hint
		exit 1
	fi
	if ! check_container_alive; then
		selinux_failure_hint
		exit 1
	fi
	check_container_log_errors
fi

if [ -n "${SOCAT_PID}" ]; then
	echo "socat is still running. Press Ctrl+C to stop it."
	echo "WARNING: This will kill a running container!"

	# Check if socat is still running and monitor the container status
	while ps -p "${SOCAT_PID}" > /dev/null; do
		# Check if the container is still running
		if ! ${CONTAINER_ENGINE} ps --filter "name=${CONTAINER_NAME}" --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
			echo "Container ${CONTAINER_NAME} is no longer running."
			cleanup
		fi

		# Wait for 1 second before checking again
		sleep 1
	done

	echo "socat or the container is no longer running. Exiting..."
fi
