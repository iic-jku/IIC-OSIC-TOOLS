#!/bin/bash
# ========================================================================
# Start script for ICD@JKU docker images (enroot, all modes)
#
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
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

usage() {
	cat <<- EOF
	Usage: $0 [shell|x|vnc|jupyter] [COMMAND [ARG...]]

	  shell    Interactive shell, or COMMAND if given (default mode)
	  x        Terminal on the X server of the host
	  vnc      XFCE desktop through VNC and noVNC
	  jupyter  JupyterLab

	The container runs in the foreground and ends with this script. For the variables that change the defaults, see README section 5.3.
	EOF
}

info() {
	[ -n "${IIC_OSIC_TOOLS_QUIET}" ] || echo "[INFO] $*"
}

die() {
	echo "[ERROR] $*" >&2
	exit 1
}

# Run a command, or only print it with DRY_RUN.
run() {
	if [ -n "${DRY_RUN}" ]; then
		echo "$ $*"
	else
		"$@"
	fi
}

MODE="${1:-shell}"
[ $# -gt 0 ] && shift
case "${MODE}" in
	shell) ;;
	x | vnc | jupyter)
		[ $# -eq 0 ] || die "Mode \"${MODE}\" takes no command, use \"$0 shell COMMAND\"."
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		usage
		die "Unknown mode \"${MODE}\"."
		;;
esac

if [ -n "${DRY_RUN}" ]; then
	echo "[INFO] This is a dry run, all commands will be printed to the shell (Commands printed but not executed are marked with $)!"
fi

# Settings persisted by install.sh. It uses ": ${VAR:=value}", so the environment wins.
IIC_OSIC_TOOLS_CONF="${IIC_OSIC_TOOLS_CONF:-${XDG_CONFIG_HOME:-$HOME/.config}/iic-osic-tools/env}"
if [ -r "${IIC_OSIC_TOOLS_CONF}" ]; then
	# shellcheck source=/dev/null
	. "${IIC_OSIC_TOOLS_CONF}"
	info "Loaded settings from ${IIC_OSIC_TOOLS_CONF}."
fi

if [ -z "${DRY_RUN}" ] && ! command -v enroot > /dev/null 2>&1; then
	die "enroot not found, see https://github.com/NVIDIA/enroot (Linux only)."
fi

# SET YOUR DESIGN PATH RIGHT!
if [ -z ${DESIGNS+z} ]; then
	DESIGNS=$HOME/eda/designs
	info "Design directory auto-set to $DESIGNS."
	[ -d "$DESIGNS" ] || run mkdir -p "$DESIGNS"
fi

# --- Image and container root filesystem ---

DOCKER_USER="${DOCKER_USER-hpretl}"
DOCKER_IMAGE="${DOCKER_IMAGE-iic-osic-tools}"
DOCKER_TAG="${DOCKER_TAG-latest}"
DOCKER_REGISTRY="${DOCKER_REGISTRY-docker.io}"
IMAGE_PATH="${DOCKER_USER:+${DOCKER_USER}/}${DOCKER_IMAGE}"
# As in the other start scripts, a DOCKER_USER with "." or ":", or "localhost", names a registry.
case "${DOCKER_USER}" in
	*.* | *:* | localhost)
		DOCKER_REGISTRY="${IMAGE_PATH%%/*}"
		IMAGE_PATH="${IMAGE_PATH#*/}"
		;;
esac
# enroot separates the registry with "#" and uses Docker Hub without one.
case "${DOCKER_REGISTRY}" in
	"" | none | docker.io) IMAGE_URI="docker://${IMAGE_PATH}:${DOCKER_TAG}" ;;
	*) IMAGE_URI="docker://${DOCKER_REGISTRY}#${IMAGE_PATH}:${DOCKER_TAG}" ;;
esac

CONTAINER_NAME="${CONTAINER_NAME:-${IMAGE_PATH//\//+}+${DOCKER_TAG}}"
STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/iic-osic-tools"
ENROOT_HOME_DIR="${ENROOT_HOME_DIR:-${STATE_DIR}/enroot-home/${CONTAINER_NAME}}"

# enroot separates the fields of a mount with colons and does not accept whitespace.
for path in "${DESIGNS}" "${ENROOT_HOME_DIR}"; do
	[[ ${path} == *[[:space:]:]* ]] && die "enroot cannot mount \"${path}\", the path contains whitespace or a colon."
	[[ ${path} == /* ]] || die "\"${path}\" is not an absolute path."
done
[ -d "${DESIGNS}" ] || [ -n "${DRY_RUN}" ] || die "The design directory ${DESIGNS} does not exist."

# A site-wide ENROOT_MOUNT_HOME would replace /headless as the home directory.
export ENROOT_MOUNT_HOME=no

if [ -n "${ENROOT_IMAGE}" ]; then
	# A squashfs image, e.g. one shared by all users of a cluster, is started without unpacking it.
	[ -f "${ENROOT_IMAGE}" ] || [ -n "${DRY_RUN}" ] || die "ENROOT_IMAGE=${ENROOT_IMAGE} does not exist."
	ROOTFS="${ENROOT_IMAGE}"
else
	ROOTFS="${CONTAINER_NAME}"
	if ! enroot list 2> /dev/null | grep -Fxq -- "${CONTAINER_NAME}"; then
		info "Container ${CONTAINER_NAME} does not exist, importing ${IMAGE_URI}. This downloads and unpacks several GB."
		SQSH="${STATE_DIR}/${CONTAINER_NAME}.$$.sqsh"
		trap 'rm -f "${SQSH}"' EXIT
		run mkdir -p "${STATE_DIR}"
		run enroot import -o "${SQSH}" "${IMAGE_URI}" || die "Could not import ${IMAGE_URI}."
		run enroot create -n "${CONTAINER_NAME}" "${SQSH}" || die "Could not create ${CONTAINER_NAME}. Remove leftovers with \"enroot remove ${CONTAINER_NAME}\"."
		rm -f "${SQSH}"
		trap - EXIT
		if [ -d "${ENROOT_HOME_DIR}" ]; then
			echo "[WARNING] Keeping the home directory of an earlier image. If tools miss settings, move ${ENROOT_HOME_DIR} away to get a new one."
		fi
	fi
fi

# The root filesystem stays read-only, so /headless is a directory of the host with the content of the image.
if [ ! -d "${ENROOT_HOME_DIR}" ]; then
	info "Creating the home directory ${ENROOT_HOME_DIR}."
	HOME_TMP="${ENROOT_HOME_DIR}.tmp.$$"
	run mkdir -p "${HOME_TMP}" || die "Could not create ${HOME_TMP}."
	run enroot start -e IIC_OSIC_TOOLS_QUIET=1 -m "${HOME_TMP}:/mnt" "${ROOTFS}" --skip cp -dR --preserve=mode,timestamps /headless/. /mnt/ \
		|| die "Could not fill the home directory, remove ${HOME_TMP}."
	run mv "${HOME_TMP}" "${ENROOT_HOME_DIR}" || die "Could not create ${ENROOT_HOME_DIR}."
fi

# Images before 2027.01 ignore IIC_OSIC_TOOLS_LOCALHOST_ONLY and JUPYTER_TOKEN: they ship a Jupyter configuration that turns the token off. Newer images ship none.
IMAGE_HAS_ACCESS_CONTROL=1
JUPYTER_CONFIG="${ENROOT_HOME_DIR}/.jupyter/jupyter_notebook_config.py"
if [ -z "${DRY_RUN}" ] && [ -f "${JUPYTER_CONFIG}" ] && ! grep -q JUPYTER_TOKEN "${JUPYTER_CONFIG}"; then
	IMAGE_HAS_ACCESS_CONTROL=""
fi

# --- Options for enroot ---

# The user has a passwd entry in the container, nss_wrapper is not needed.
PARAMS=(-m "${ENROOT_HOME_DIR}:/headless" -m "${DESIGNS}:/foss/designs" -e IIC_OSIC_TOOLS_DISABLE_NSSWRAPPER=1)
[ -n "${IIC_OSIC_TOOLS_QUIET}" ] && PARAMS+=(-e IIC_OSIC_TOOLS_QUIET=1)

# True if a TCP port ($1) has a listener on the host, whose network the container shares.
port_in_use() {
	awk -v port="$(printf '%04X' "$1")" \
		'$4 == "0A" && $2 ~ (":" port "$") { found = 1 } END { exit !found }' \
		/proc/net/tcp /proc/net/tcp6 2> /dev/null
}

# Print the first free port from $1 on.
free_port() {
	local p
	for ((p=$1; p<$1+100; p++)); do
		port_in_use "$p" || { echo "$p"; return 0; }
	done
	return 1
}

# Use the port in the variable $1 if set, else the first free one from $2 on.
select_port() {
	local port="${!1}"
	if [ -z "${port}" ]; then
		port=$(free_port "$2") || die "No free port found from $2 on, set $1."
	elif port_in_use "${port}"; then
		die "Port ${port} is in use, set $1 to another one."
	fi
	printf -v "$1" '%s' "${port}"
}

random_string() {
	LC_ALL=C tr -dc 'a-zA-Z0-9' < /dev/urandom | head -c "$1"
}

# Forward the X server of the host. A DISPLAY like "localhost:10.0" (ssh -X) works over the shared network and needs only the cookie.
add_x_params() {
	local xauth="${XAUTHORITY:-$HOME/.Xauthority}"
	PARAMS+=(-e "DISPLAY=${DISPLAY}")
	[ -d /tmp/.X11-unix ] && PARAMS+=(-m "/tmp/.X11-unix:/tmp/.X11-unix:none:x-create=dir,bind")
	if [ -r "${xauth}" ]; then
		PARAMS+=(-m "${xauth}:/tmp/.host-xauthority:none:x-create=file,bind,ro" -e XAUTHORITY=/tmp/.host-xauthority)
	fi
}

# The ports are on the network of the host, so only local users can connect by default, and a password or token keeps them out as well.
LOCALHOST_ONLY="${IIC_OSIC_TOOLS_LOCALHOST_ONLY-1}"
add_network_params() {
	[ -n "${LOCALHOST_ONLY}" ] && PARAMS+=(-e IIC_OSIC_TOOLS_LOCALHOST_ONLY=1)
	return 0
}

tunnel_hint() {
	[ -n "${LOCALHOST_ONLY}" ] || return 0
	info "From another computer, open a tunnel first: ssh -L $1:localhost:$1 $(id -un)@$(hostname)"
}

case "${MODE}" in
	shell)
		[ -n "${DISPLAY}" ] && add_x_params
		[ $# -eq 0 ] && set -- /bin/bash
		CMD=(--skip "$@")
		;;
	x)
		[ -n "${DISPLAY}" ] || die "DISPLAY is not set, there is no X server to use."
		add_x_params
		CMD=(--x11 --wait)
		;;
	vnc)
		select_port WEBSERVER_PORT 8080
		for ((n=1; n<100; n++)); do
			port_in_use $((5900 + n)) || [ -e "/tmp/.X11-unix/X${n}" ] || grep -qs "@/tmp/.X11-unix/X${n}\$" /proc/net/unix || break
		done
		[ "$n" -lt 100 ] || die "No free X display found."
		[ -n "${IMAGE_HAS_ACCESS_CONTROL}" ] || [ -z "${LOCALHOST_ONLY}" ] || echo "[WARNING] This image is older than 2027.01, its VNC ports are open to the whole network and only protected by the password."
		VNC_PW="${VNC_PW:-$(random_string 8)}"
		# Without a value on the command line, where other users of the host could read it.
		export VNC_PW
		add_network_params
		PARAMS+=(-e VNC_PW -e "DISPLAY=:${n}" -e "VNC_PORT=$((5900 + n))" -e "NO_VNC_PORT=${WEBSERVER_PORT}")
		PARAMS+=(-e "XKB_KEYBOARD_LAYOUT=${XKB_KEYBOARD_LAYOUT:-us}" -e "XKB_KEYBOARD_VARIANT=${XKB_KEYBOARD_VARIANT:-}")
		CMD=(--vnc --wait)
		tunnel_hint "${WEBSERVER_PORT}"
		echo "[INFO] To access the VNC session, open http://localhost:${WEBSERVER_PORT}/?password=${VNC_PW} in a browser. Press Ctrl+C here to end it."
		;;
	jupyter)
		[ -n "${IMAGE_HAS_ACCESS_CONTROL}" ] || die "This image is older than 2027.01 and would open JupyterLab to the whole network without a password. Use a newer DOCKER_TAG, and move an older ${ENROOT_HOME_DIR} away."
		select_port JUPYTER_PORT 8888
		JUPYTER_TOKEN="${JUPYTER_TOKEN:-$(random_string 32)}"
		export JUPYTER_TOKEN
		add_network_params
		PARAMS+=(-e JUPYTER_TOKEN)
		CMD=(--skip jupyter lab --no-browser "--port=${JUPYTER_PORT}" --ServerApp.port_retries=0 --ServerApp.root_dir=/foss/designs)
		# JupyterLab listens on localhost only by default.
		[ -n "${LOCALHOST_ONLY}" ] || CMD+=(--ServerApp.ip=0.0.0.0)
		tunnel_hint "${JUPYTER_PORT}"
		echo "[INFO] To access JupyterLab, open http://localhost:${JUPYTER_PORT}/lab?token=${JUPYTER_TOKEN} in a browser. Press Ctrl+C here to end it."
		;;
esac

# XFCE derives the name of a socket on the shared network from its PID. With a PID namespace, two sessions get the same PIDs and the second one fails.
[ "${MODE}" = vnc ] && export ENROOT_UNSHARE_PID=no

# Disable SC2086, ENROOT_EXTRA_PARAMS must be globbed and splitted.
# shellcheck disable=SC2086
set -- enroot start "${PARAMS[@]}" ${ENROOT_EXTRA_PARAMS} "${ROOTFS}" "${CMD[@]}"
[ -n "${DRY_RUN}" ] || exec "$@"
run "$@"
