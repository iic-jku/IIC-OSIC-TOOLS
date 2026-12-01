#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
# every exit != 0 fails the script
set -e

# print out help
help (){
echo "
USAGE:
docker run -d -p 80:80 --user \$(id -u):\$(id -g) hpretl/iic-osic-tools:latest --wait
(or use podman instead of docker; with Podman add --sysctl net.ipv4.ip_unprivileged_port_start=0 so the internal webserver can bind port 80)

TAGS (See https://hub.docker.com/r/hpretl/iic-osic-tools/tags):
latest year.month

This script autodetects if \"\$DISPLAY\" is set. If it is set, it uses the given X-Server to display the output, or starts VNC otherwise.

OPTIONS:
-X, --x11       Force to use local X11 forwarding, requires a working combination of \$DISPLAY, either port forwards or mounted XAUTHORITY and .X11_unix socket.
-V, --vnc       Force use of VNC server, with noVNC and websockify.
-w, --wait      Runs the selected UI and waits for them to exit (or until SIGINT or SIGTERM is received). The script will only return then.
-s, --skip      Skips the UI startup and just executes the assigned command. WARNING: this must be the first parameter to the script or it is ignored!
                example: docker run hpretl/iic-osic-tools --skip bash
-h, --help      print out this help

For source, information see: https://github.com/iic-jku/iic-osic-tools
"
}

# shellcheck disable=SC1091
source "$STARTUPDIR/scripts/generate_container_user.sh"
# shellcheck disable=SC1091
source "$HOME/.bashrc"

# if the first parameter is `skip`:
if [[ $1 == "-s" || $1 == "--skip" ]]; then
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] SKIPPING UI STARTUP"
    # shellcheck disable=SC2145
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Executing command: '${@:2}'"
    exec "${@:2}"
fi

while :
do
    case "$1" in
        -X | --x11 )
            start_x=true
            shift 1
            ;;
        -V | --vnc )
            start_vnc=true
            shift 1
            ;;
        -w | --wait )
            par_wait=true
            shift 1
            ;;
        -h | --help )
            help
            exit 0
            ;;
        -- | "")
            break
            ;;
        *)
            echo "[ERROR] Unexpected option \"$1\""
            help
            exit 1
            ;;
    esac
done

# correct forwarding of shutdown signal
cleanup () {
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Cleanup called, exiting..."
    # Terminate all background jobs started by this script, not just the last one.
    local pids
    pids=$(jobs -p)
    if [ -n "$pids" ]; then
        # shellcheck disable=SC2086
        kill -s SIGTERM $pids 2>/dev/null || true
    fi
    exit 0
}

# Marks log lines of outputs so they can be identified
# https://unix.stackexchange.com/questions/67392/multiple-background-processes-in-a-script
# Use a literal delimiter that is unlikely to appear in tag names and escape
# any backslashes/ampersands in the tag to keep sed happy.
tag() {
    local t=${1//\\/\\\\}
    t=${t//&/\\&}
    stdbuf -oL sed "s|^|${t} |"
}

if [ "$start_x" != true ] && [ "$start_vnc" != true ]; then
    if [ -z "${DISPLAY+x}" ]; then
        # DISPLAY is not set, so set it and run the startup script.
        start_vnc=true
        export DISPLAY=:1
        [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Auto-selected VNC."
    else
        start_x=true
        [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Auto-selected local X11."
    fi
fi

# `-V`/`--vnc` skips the auto-detection above, which is the only place that would otherwise
# set DISPLAY. Left empty, `vncserver ""` still picks a display number of its own while the
# rest of this script keeps talking to an empty DISPLAY, so `setxkbmap` fails with "Cannot
# open display" and `set -e` tears the container down just after the session came up. A
# DISPLAY provided by the caller is kept, so the session can still be put on another display
# number.
if [ "$start_vnc" = true ] && [ -z "${DISPLAY:-}" ]; then
    export DISPLAY=:1
fi

if [ "$start_vnc" = true ]; then
    # resolve_vnc_connection (best-effort; only used for the info log below)
    VNC_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
    [ -z "$VNC_IP" ] && VNC_IP="<unknown>"

    # change the vnc password
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Change VNC password..."
    # first entry is control, second is the view (if only one is valid for both)
    mkdir -p "$HOME/.vnc"
    PASSWD_PATH="$HOME/.vnc/passwd"
    echo "$VNC_PW" | vncpasswd -f > "$PASSWD_PATH"
    chmod 600 "$PASSWD_PATH"

    # start vncserver and noVNC webclient
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Start noVNC..."

    # No SSL certificate is shipped on purpose (noVNC is served over plain
    # HTTP), so drop the harmless "could not find self.pem" warning.
    "$NO_VNC_HOME"/utils/novnc_proxy --vnc localhost:"$VNC_PORT" --listen "$NO_VNC_PORT" 2>&1 | grep -v --line-buffered "could not find self.pem" | tag "[NOVNC]" &

    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Starting vncserver and window manager with param: VNC_COL_DEPTH=$VNC_COL_DEPTH, VNC_RESOLUTION=$VNC_RESOLUTION."

    # workaround, lock files are not removed if the container is re-run otherwise which makes vncserver unaccessible
    rm -rf /tmp/.X1-lock
    rm -rf /tmp/.X11-unix/X1

    # Pre-create the Xauthority file so the first vncserver run does not log
    # "xauth: file /headless/.Xauthority does not exist".
    touch "$HOME/.Xauthority"

    # Start the session bus before the desktop. The XFCE 4.20 xinitrc calls
    # dbus-update-activation-environment before xfce4-session starts its own bus, and with no
    # bus yet libdbus autolaunches a second one through X11 that nothing else uses.
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v dbus-launch >/dev/null 2>&1; then
        eval "$(dbus-launch --sh-syntax)"
    fi

    if [ "$(arch)" == "aarch64" ]; then
        OLD_LD_PRELOAD=$LD_PRELOAD
        export LD_PRELOAD="/lib/aarch64-linux-gnu/libgcc_s.so.1 ${LD_PRELOAD}"
    fi

    vncserver "$DISPLAY" -depth "$VNC_COL_DEPTH" -geometry "$VNC_RESOLUTION" -localhost no -fg -xstartup startxfce4 2>&1 | tag "[VNC]" &

    if [ "$(arch)" == "aarch64" ]; then
        export LD_PRELOAD="$OLD_LD_PRELOAD"
    fi

    # log connect options
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] VNC environment started."
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] VNCSERVER started on DISPLAY= $DISPLAY \n\t=> connect via VNC viewer with $VNC_IP:$VNC_PORT."
    # This is the container-internal address; the port reachable from the host is
    # whatever the start scripts published for it (see WEBSERVER_PORT), which is not
    # visible from in here.
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] noVNC HTML client started:\n\t=> connect via http://$VNC_IP:$NO_VNC_PORT/?password=$VNC_PW\n\t   (container-internal; from the host use the port published via WEBSERVER_PORT)\n"
fi

wait_for_x() {
    local display=${DISPLAY:-:1}
    # Kept short so a failed X11 start ends the container within the 2s
    # startup check of the start_*.sh scripts.
    local retries=10

    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Waiting for X server on $display..."

    for ((i=0; i<retries; i++)); do
        if xdpyinfo -display "$display" >/dev/null 2>&1; then
            [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] X server is ready."
            return 0
        fi
        sleep 0.1
    done

    echo "[ERROR] Cannot connect to the X server at DISPLAY=$display (waited $((retries / 10))s)."
    echo "[ERROR] Likely causes:"
    echo "[ERROR]   - /tmp/.X11-unix is not mounted, or the container may not write it (SELinux"
    echo "[ERROR]     hosts need \"--security-opt label=disable\", see README section 5.1.1)"
    echo "[ERROR]   - the cookie in XAUTHORITY=${XAUTHORITY:-<unset>} does not match this display"
    echo "[ERROR]   - the host X server refuses the connection (check \"xhost\" on the host)"
    return 1
}

# Non-fatal: on macOS/Windows a cold X server can exceed the wait above and the
# terminal still connects. A real failure ends the container via "wait -n" below.
wait_for_x || true

# Only set the keyboard layout for VNC sessions; in X11-forwarding mode
# this would alter the host X server's keyboard configuration.
if [ "$start_vnc" = true ]; then
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Keyboard layout: $XKB_KEYBOARD_LAYOUT ${XKB_KEYBOARD_VARIANT:+($XKB_KEYBOARD_VARIANT)}"
    if [ -n "${XKB_KEYBOARD_VARIANT}" ]; then
        setxkbmap "${XKB_KEYBOARD_LAYOUT}" -variant "${XKB_KEYBOARD_VARIANT}"
    else
        setxkbmap "${XKB_KEYBOARD_LAYOUT}"
    fi
fi

if [ "$start_x" = true ]; then
    # Run the terminal with its own D-Bus session bus so xfconfd can be
    # activated on demand (settings work, and no "Failed to initialize
    # Xfconf" warning); apps started from this terminal inherit the bus.
    # Filter known-harmless log noise: there is no session manager in X11
    # mode (GTK warning), and dbus-daemon chats about service activation and
    # the shared XDG_RUNTIME_DIR on stderr.
    dbus-run-session -- xfce4-terminal 2>&1 \
        | grep -v --line-buffered \
            -e "Failed to connect to.*session manager" \
            -e "^dbus-daemon\[" \
            -e "^dbus\[" \
            -e "^$" \
        | tag "[TERM]" &
    # add an empty newline so one can see that this script is done.
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo
fi

if [ "$par_wait" = true ]; then
    trap cleanup SIGINT SIGTERM
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Waiting until one of the sub-processes stops..."
    wait -n
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] One sub process stopped, exiting..."
fi
