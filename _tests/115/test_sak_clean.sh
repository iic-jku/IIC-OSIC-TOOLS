#!/bin/bash
# SPDX-FileCopyrightText: 2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that sak-clean.sh deletes temporary files, but no file that git tracks
# and nothing in a .git folder, also in nested repositories, in a repository of
# another user and from a git hook, and that it deletes nothing in a repository
# that git cannot read.
#
# Set SAK_CLEAN=<path> to test a not-yet-installed version of the script.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
TMP=${RUNS_DIR}/${RAND}/115
LOG=$TMP/sak_clean.log
mkdir -p "$TMP"
: > "$LOG"

SAK_CLEAN=${SAK_CLEAN:-sak-clean.sh}
FAILED=0
NEWLINE=$'new\nline.log'

fail() {
    echo "[ERROR] $*"
    FAILED=1
}

# check <kept|gone> <file>...
check() {
    local want=$1 file
    shift
    for file in "$@"; do
        if [ -e "$file" ]; then
            [ "$want" = kept ] || fail "<$file> was not deleted."
        else
            [ "$want" = gone ] || fail "<$file> was deleted."
        fi
    done
}

# a repository with tracked files and temporary files, one branch has the name of a log file
make_repo() {
    mkdir -p "$1/sub dir"
    (
        cd "$1" || exit 1
        git init -q .
        touch tracked.spice "sub dir/tracked report.rpt" "sub dir/ext_tracked.tcl" "$NEWLINE"
        git add .
        git -c user.name=test -c user.email=test@localhost commit -q -m test
        git branch fix.log
        touch temp.spice temp.raw "sub dir/temp file.log" drc_temp.tcl staged.rpt
        git add staged.rpt
    ) >> "$LOG" 2>&1
}
check_repo() {
    check kept "$1/tracked.spice" "$1/sub dir/tracked report.rpt" "$1/sub dir/ext_tracked.tcl" "$1/$NEWLINE" "$1/staged.rpt" "$1/.git/refs/heads/fix.log"
    check gone "$1/temp.spice" "$1/temp.raw" "$1/sub dir/temp file.log" "$1/drc_temp.tcl"
}

clean() {
    "$SAK_CLEAN" "$@" >> "$LOG" 2>&1
}

# no repository: every temporary file goes, other files stay
mkdir -p "$TMP/plain/sub" "$TMP/plain/folder.ext"
touch "$TMP/plain/a.ext" "$TMP/plain/sub/b.out" "$TMP/plain/sub/c.gds" "$TMP/plain/folder.ext/d.gds"
clean "$TMP/plain" || fail "sak-clean.sh failed without a repository."
check gone "$TMP/plain/a.ext" "$TMP/plain/sub/b.out"
check kept "$TMP/plain/sub/c.gds" "$TMP/plain/folder.ext/d.gds"

# a repository in a repository, from above both and as current directory through a symlink
make_repo "$TMP/all/outer"
make_repo "$TMP/all/outer/inner"
clean "$TMP/all" || fail "sak-clean.sh failed above two repositories."
check_repo "$TMP/all/outer"
check_repo "$TMP/all/outer/inner"
make_repo "$TMP/cwd"
ln -s "$TMP/cwd" "$TMP/link"
(cd "$TMP/link" && clean) || fail "sak-clean.sh failed in the current directory."
check_repo "$TMP/cwd"

# only a subfolder of a repository
make_repo "$TMP/part"
clean "$TMP/part/sub dir" || fail "sak-clean.sh failed in a subfolder of a repository."
check kept "$TMP/part/temp.spice" "$TMP/part/sub dir/tracked report.rpt" "$TMP/part/sub dir/ext_tracked.tcl"
check gone "$TMP/part/sub dir/temp file.log"

# git treats every repository as one of another user with this variable
make_repo "$TMP/owner"
if GIT_TEST_ASSUME_DIFFERENT_OWNER=1 git -C "$TMP/owner" ls-files > /dev/null 2>&1; then
    fail "GIT_TEST_ASSUME_DIFFERENT_OWNER has no effect, adapt this test."
fi
GIT_TEST_ASSUME_DIFFERENT_OWNER=1 clean "$TMP/owner" || fail "sak-clean.sh failed in a repository of another user."
check_repo "$TMP/owner"

# git must not start a command from the configuration of a repository
make_repo "$TMP/monitor"
printf '#!/bin/sh\ntouch "%s"\n' "$TMP/monitor_ran" > "$TMP/monitor.sh"
chmod +x "$TMP/monitor.sh"
git -C "$TMP/monitor" config core.fsmonitor "$TMP/monitor.sh"
clean "$TMP/monitor" || fail "sak-clean.sh failed in a repository with a file system monitor."
check_repo "$TMP/monitor"
check gone "$TMP/monitor_ran"
git -C "$TMP/monitor" ls-files > /dev/null 2>&1
check kept "$TMP/monitor_ran"

# the files of git outside of a .git folder: a bare repository, and a repository whose .git is a file
make_repo "$TMP/git/work"
git clone -q --bare "$TMP/git/work" "$TMP/git/bare.git" >> "$LOG" 2>&1
git -C "$TMP/git/bare.git" branch bare.log
git init -q --separate-git-dir="$TMP/git/store" "$TMP/git/work" >> "$LOG" 2>&1
clean "$TMP/git" || fail "sak-clean.sh failed beside a bare repository."
check kept "$TMP/git/bare.git/refs/heads/bare.log" "$TMP/git/store/refs/heads/fix.log" "$TMP/git/work/tracked.spice"
check gone "$TMP/git/work/temp.spice"
for repo in bare.git store; do
    [ "$(grep -c "INFO.*<$TMP/git/$repo> holds the files of a git repository" "$LOG")" -eq 1 ] || fail "Not one message about <$repo>."
done

# the variables of a git hook name another repository
make_repo "$TMP/hook"
GIT_DIR=$TMP/owner/.git GIT_INDEX_FILE=$TMP/none clean "$TMP/hook" || fail "sak-clean.sh failed with the variables of a git hook."
check_repo "$TMP/hook"

# git cannot read the repository, so nobody knows which files it tracks
make_repo "$TMP/broken"
echo broken > "$TMP/broken/.git/index"
clean "$TMP/broken"
check kept "$TMP/broken/tracked.spice" "$TMP/broken/temp.spice"
grep -q "WARNING.*$TMP/broken" "$LOG" || fail "No warning about the unreadable repository."

# no directory, or one in .git
clean "$TMP/none" && fail "A missing directory is no error."
(cd "$TMP/plain" && touch e.log && clean "") && fail "An empty directory name is no error."
check kept "$TMP/plain/e.log"
mkdir -- "$TMP/plain/-x"
touch "$TMP/plain/-x/f.log"
(cd "$TMP/plain" && clean -x) || fail "sak-clean.sh failed in a folder whose name starts with a dash."
check gone "$TMP/plain/-x/f.log"
clean "$TMP/cwd/.git/refs" && fail "A folder in .git is no error."
check kept "$TMP/cwd/.git/refs/heads/fix.log"

if [ $FAILED -ne 0 ]; then
    echo "[ERROR] Test <sak-clean.sh keeps the files that git tracks> FAILED. Check the log file $LOG for details."
    exit 1
fi
echo "[INFO] Test <sak-clean.sh keeps the files that git tracks> passed."
exit 0
