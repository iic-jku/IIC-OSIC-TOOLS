#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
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
                A first parameter that is not an option is executed the same way, so --skip can be left out.
-h, --help      print out this help

For source, information see: https://github.com/iic-jku/iic-osic-tools
"
}

# shellcheck disable=SC1091
source "$STARTUPDIR/scripts/generate_container_user.sh"
# shellcheck disable=SC1091
[ -r "$HOME/.bashrc" ] && source "$HOME/.bashrc"
# HOME can point elsewhere (Distrobox, enroot with ENROOT_MOUNT_HOME), where .bashrc is missing or does not set up the tools.
if [ -z "${FOSS_INIT_DONE+x}" ]; then
    # shellcheck disable=SC1091
    source /etc/profile.d/iic-osic-tools-setup.sh
fi

# if the first parameter is `skip`:
if [[ $1 == "-s" || $1 == "--skip" ]]; then
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] SKIPPING UI STARTUP"
    # shellcheck disable=SC2145
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Executing command: '${@:2}'"
    exec "${@:2}"
elif [[ -n $1 && $1 != -* ]]; then
    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo "[INFO] Executing command: '$*'"
    exec "$@"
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

# True if a TCP port ($1) has a listener in this network namespace.
port_in_use() {
    awk -v port="$(printf '%04X' "$1")" \
        '$4 == "0A" && $2 ~ (":" port "$") { found = 1 } END { exit !found }' \
        /proc/net/tcp /proc/net/tcp6 2>/dev/null
}

# True if an X server runs on display number $1. Its abstract socket is visible across containers that share the network namespace.
display_in_use() {
    grep -qE "@/tmp/\.X11-unix/X$1\$" /proc/net/unix 2>/dev/null
}

# First free display. This is :1 unless the network is shared with other sessions (enroot, --net=host).
free_display() {
    local n
    for ((n=1; n<100; n++)); do
        if ! display_in_use "$n" && ! port_in_use $((5900 + n)); then
            echo ":$n"
            return 0
        fi
    done
    echo ":1"
}

if [ "$start_x" != true ] && [ "$start_vnc" != true ]; then
    if [ -z "${DISPLAY+x}" ]; then
        # DISPLAY is not set, so set it and run the startup script.
        start_vnc=true
        DISPLAY=$(free_display)
        export DISPLAY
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
    DISPLAY=$(free_display)
    export DISPLAY
fi

if [ "$start_vnc" = true ]; then
    if [ ! -w "$HOME" ]; then
        echo "[ERROR] The home directory $HOME is not writable, VNC cannot start."
        echo "[HINT] With enroot use start_enroot.sh, or mount a writable copy of /headless there, see README section 5.3."
        exit 1
    fi

    # 5901 is the image default and belongs to display :1. Another display gets its own port, so that noVNC does not connect to the session of someone else.
    display_num=${DISPLAY##*:}
    display_num=${display_num%%.*}
    if [ "$VNC_PORT" = 5901 ] && [[ $display_num =~ ^[0-9]+$ ]]; then
        VNC_PORT=$((5900 + display_num))
    fi
    vnc_localhost=no
    novnc_listen=$NO_VNC_PORT
    if [ -n "${IIC_OSIC_TOOLS_LOCALHOST_ONLY}" ]; then
        vnc_localhost=yes
        novnc_listen=127.0.0.1:$NO_VNC_PORT
    fi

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
    "$NO_VNC_HOME"/utils/novnc_proxy --vnc localhost:"$VNC_PORT" --listen "$novnc_listen" 2>&1 | grep -v --line-buffered "could not find self.pem" | tag "[NOVNC]" &

    [ -z "${IIC_OSIC_TOOLS_QUIET}" ] && echo -e "[INFO] Starting vncserver and window manager with param: VNC_COL_DEPTH=$VNC_COL_DEPTH, VNC_RESOLUTION=$VNC_RESOLUTION."

    # workaround, lock files are not removed if the container is re-run otherwise which makes vncserver unaccessible
    if ! display_in_use "$display_num"; then
        rm -rf "/tmp/.X${display_num}-lock"
        rm -rf "/tmp/.X11-unix/X${display_num}"
    fi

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

    vncserver "$DISPLAY" -depth "$VNC_COL_DEPTH" -geometry "$VNC_RESOLUTION" -localhost "$vnc_localhost" -rfbport "$VNC_PORT" -fg -xstartup startxfce4 2>&1 | tag "[VNC]" &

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
    # The status of this command is the one of the container
    if [ -z "${IIC_OSIC_TOOLS_QUIET}" ]; then
        echo -e "[INFO] One sub process stopped, exiting..."
    fi
fi
