#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
# shellcheck disable=SC1091

set -e

# Create dirs if not yet existing
mkdir -p "$DESIGNS"
mkdir -p "$PDK_ROOT"
mkdir -p "$EXAMPLES"

# Folder for links to all tool binaries into one bin folder
mkdir -p "$TOOLS/bin"

# Create dir for logs
mkdir -p "$STARTUPDIR"/logs

# For the WSLg VGPU to correctly work, the potentially mounted driver directory needs to be added to the dynamic linker config:
echo "/usr/lib/wsl/lib" > /etc/ld.so.conf.d/ld.wsl.conf
ldconfig

# Set /usr/bin/python3 to provide "/usr/bin/python"
update-alternatives --set python /usr/bin/python3

# Update the mime-type and application database so typical IC-Design files are recognized
update-mime-database /usr/share/mime
update-desktop-database /usr/share/applications

# Note: XDG_RUNTIME_DIR is NOT created here. The XDG spec requires it to be
# owned by the current user with mode 0700, and the UID is only known at
# container startup; /etc/profile.d/iic-osic-tools-setup.sh creates a
# per-user /tmp/runtime-<uid> instead.

# Remove Ubuntu user in container to prevent conflicts with designer user
userdel ubuntu

# Trim the udisks2 GVfs volume monitor, which really is useless inside a
# container: there is no udisks daemon and no system D-Bus for it to talk to.
#
# Tumbler, the thumbnailer, is NOT trimmed with it. It was, and the result was
# an error dialog ("The thumbnailer-service can not be reached ... Install
# Tumbler") from Thunar and Ristretto every time a directory or an image was
# opened -- the applications ask for the service whether or not its activation
# file is there, and only the answer changes. Unlike the volume monitor,
# tumbler needs nothing but the session bus and works here: it activates and
# serves thumbnails in a VNC desktop and over X11 forwarding alike.
rm -f /usr/share/gvfs/remote-volume-monitors/udisks2.monitor \
      /usr/share/dbus-1/services/org.gtk.vfs.UDisks2VolumeMonitor.service

# Interactive bash shells: env via the setup script, plus aliases and PS1
cat >> /etc/bash.bashrc <<'EOF'

# IIC-OSIC-TOOLS interactive shell config (system-level ~/.bashrc).
# Source the environment for non-login interactive shells. The setup script's FOSS_INIT_DONE guard prevents duplicate PATH/PYTHONPATH growth.
if [ -f /etc/profile.d/iic-osic-tools-setup.sh ]; then
    . /etc/profile.d/iic-osic-tools-setup.sh
fi

#------ Tool aliases ------
alias mmagic='MAGTYPE=mag magic'
alias lmagic='MAGTYPE=maglef magic'

alias k='klayout'
alias ke='klayout -e'

# IHP-SG13G2 needs this plugin, using an alias seems to the the only proper solution for now
alias xyce='xyce -plugin $PDK_ROOT/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_PSP103_VA.so'
alias Xyce='Xyce -plugin $PDK_ROOT/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_PSP103_VA.so'

# Show hint that OpenLane has been removed
alias flow.tcl='printf "[INFO] OpenLane has been depreciated.\n[INFO] Please use LibreLane (start with <librelane>).\n"'
# Show hint that OpenLane2 has been removed
alias openlane='printf "[INFO] OpenLane2 has been depreciated.\n[INFO] Please use LibreLane (start with <librelane>).\n"'

alias iic-pdk='source iic-pdk-script.sh'
alias sak-pdk='source sak-pdk-script.sh'
alias tt='cd $TOOLS'
alias dd='cd $DESIGNS'
alias pp='cd $PDK_ROOT'
alias destroy='sudo \rm -rf'
alias cp='cp -i'
alias egrep='egrep '
alias fgrep='fgrep '
alias grep='grep '
alias ls='ls --color=auto'
alias l.='ls -d .* '
alias ll='ls -l'
alias la='ls -al '
alias llt='ls -lt'
alias llta='ls -alt'
alias du='du -skh'
alias mv='mv -i'
alias rm='rm -i'
alias vrc='vi /etc/profile.d/iic-osic-tools-setup.sh'
alias dux='du -sh* | sort -h'
alias shs='md5sum'
alias h='history'
alias hh='history | grep'
alias rc='source /etc/profile.d/iic-osic-tools-setup.sh'
alias m='less'
alias term='xfce4-terminal'

#------ Git ------
alias gcl='git clone'
alias gcll='git clone --single-branch --depth=1'
alias ga='git add'
alias gc='git commit -a'
alias gps='git push'
alias gpl='git pull'
alias gco='git checkout'
alias gss='git status'
alias gr='git remote -v'
alias gl='git log'
alias gln='git log --name-status'
alias gsss='git submodule status'

#------ User functions ------
function mdview() {
    if [ $# -eq 0 ]; then
        echo "Usage: mdview <file.md>"
        return 1
    fi
    if [ ! -f "$1" ]; then
        echo "[ERROR] File not found: $1"
        return 1
    fi
    local base
    base=$(basename -- "$1")
    pandoc "$1" > "/tmp/${base}.html" \
        && xdg-open "/tmp/${base}.html"
}

export PS1='\[\033[0;32m\]\w >\[\033[0;38m\] '
EOF

# Remove Rust toolchains/caches that rustup auto-downloads when pip has to
# build a package from source (no prebuilt wheel, e.g. on aarch64); a
# toolchain is re-downloaded on first cargo use if a user needs Rust
rm -rf "$HOME/.rustup" "$HOME/.cargo"

# Set access rights for home dir and designs dir
chown -R 1000:1000 "$HOME"
chmod -R +rw "$HOME"
chown -R 1000:1000 "$DESIGNS"

# Set correct user permissions
# Perms for $STARTUPDIR and $HOME are set by the RUN after the skel COPY in
# the Dockerfile: at this point the skel content is not in the image yet.
