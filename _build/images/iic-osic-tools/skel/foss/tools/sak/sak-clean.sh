#!/bin/bash
# ========================================================================
# Cleanup of temporary files
#
# SPDX-FileCopyrightText: 2021-2027 Harald Pretl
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
#
# Usage: sak-clean.sh [dir]
#
#        If [dir] is given then this directory is cleaned, otherwise
#        the current directory is used. Files that git tracks and
#        the files of git itself (.git folders, bare repositories) stay.
#        Nothing is deleted in a repository that git cannot read.
# ========================================================================

if [ $# -eq 0 ]; then
    DIR=$PWD
else
    DIR=$1
fi
if [ ! -d "$DIR" ]; then
    echo "[ERROR] Directory <$DIR> not found!"
    exit 1
fi
# absolute, so that the folders above it can be searched for a repository
DIR=$(realpath -- "$DIR") || exit 1
case $DIR/ in
    */.git/*)
        echo "[ERROR] <$DIR> is in a .git folder, which is not cleaned!"
        exit 1
        ;;
esac

echo "[INFO] Cleaning up files (hierarchically) in $DIR."

# in a git hook these variables point git to the repository of the hook
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars 2> /dev/null)

declare -A REPO_OF TRACKED KEEP_ALL

# set REPO to the folder of the git repository that <dir> is in, empty if there is none
find_repo() {
    local dir=$1
    REPO=${REPO_OF[$1]-unknown}
    [ "$REPO" != unknown ] && return
    while [ -n "$dir" ] && [ ! -e "$dir/.git" ]; do
        if [ -f "$dir/HEAD" ] && [ -d "$dir/objects" ] && [ -d "$dir/refs" ]; then
            # a bare repository, or the folder that a .git file names
            [ -n "${KEEP_ALL[$dir]}" ] || echo "[INFO] <$dir> holds the files of a git repository, so nothing is deleted there."
            TRACKED[$dir/]=1
            KEEP_ALL[$dir]=1
            break
        fi
        dir=${dir%/*}
    done
    REPO=$dir
    REPO_OF[$1]=$REPO
    if [ -n "$REPO" ] && [ -z "${TRACKED[$REPO/]}" ]; then
        read_tracked
    fi
}

# add the files that git tracks in $REPO to TRACKED, or keep all of $REPO if git cannot read it
read_tracked() {
    local file list
    TRACKED[$REPO/]=1
    list=$(mktemp)
    # safe.directory: git refuses a repository of another user, such as a mounted folder.
    # core.fsmonitor: its configuration must not start a command.
    if git -c safe.directory='*' -c core.fsmonitor=false -C "$REPO" ls-files -z > "$list" 2> /dev/null; then
        while IFS= read -r -d '' file; do
            TRACKED[$REPO/$file]=1
        done < "$list"
    else
        KEEP_ALL[$REPO]=1
        echo "[WARNING] git cannot list the files of the repository <$REPO>, so nothing is deleted there."
    fi
    rm -f "$list"
}

DELETE=()
KEPT=0
while IFS= read -r -d '' FILE; do
    find_repo "${FILE%/*}"
    if [ -n "$REPO" ] && [ -n "${KEEP_ALL[$REPO]}" ]; then
        continue
    elif [ -n "$REPO" ] && [ -n "${TRACKED[$FILE]}" ]; then
        KEPT=$((KEPT+1))
    else
        DELETE+=("$FILE")
    fi
done < <(find "$DIR" -name .git -prune -o ! -type d \( \
    -name '*.spc' -o -name '*.ext' -o -name '*.log' -o -name '*.out' -o -name '*.raw' -o -name '*.spice' \
    -o -name '*.vcd' -o -name '*.xml' -o -name 'ext*.tcl' -o -name 'drc*.tcl' -o -name 'pex*.tcl' -o -name '*.rpt' \) -print0)

if [ ${#DELETE[@]} -gt 0 ]; then
    printf '%s\0' "${DELETE[@]}" | xargs -0 rm -f -- || exit 1
fi
echo "[INFO] Deleted ${#DELETE[@]} files, kept $KEPT files that git tracks."
