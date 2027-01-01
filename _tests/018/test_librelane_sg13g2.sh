#!/bin/bash
# SPDX-FileCopyrightText: 2024-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test LibreLane for IHP-SG13G2

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

if command -v librelane >/dev/null 2>&1; then
    LOG=${RUNS_DIR}/${RAND}/018/result_ll_sg13g2.log
    STDERR_LOG=${RUNS_DIR}/${RAND}/018/result_ll_sg13g2.stderr.log
    WORKDIR=${RUNS_DIR}/${RAND}/018
    DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    # Switch to ihp-sg13g2 PDK
    # shellcheck source=/dev/null
    source sak-pdk-script.sh ihp-sg13g2 sg13g2_stdcell > /dev/null
    # Run the LibreLane smoke test
    mkdir -p "$WORKDIR"
    find "$DIR" -maxdepth 1 -type f -exec cp {} "$WORKDIR" \;
    librelane --manual-pdk "$WORKDIR/counter.json" > "$LOG" 2> "$STDERR_LOG"
    LL_RC=$?

    # Grepping the stdout log for "ERROR" is not enough on its own. A step that
    # dies from an uncaught exception prints its traceback on stderr, leaves no
    # "ERROR" in the stdout log, and the run's own error.log stays empty -- so
    # this test would report "passed" over a flow that crashed in its very last
    # step, which is what happened to test 019 (gzipped Liberty, see
    # install_eda.sh). Check the exit code, both logs, and that the flow
    # actually reached its end.
    FAILED=""
    [ "$LL_RC" -eq 0 ] || FAILED="librelane exited with $LL_RC"
    if [ -z "$FAILED" ] && grep -q "ERROR" "$LOG"; then
        FAILED="ERROR in the stdout log"
    fi
    if [ -z "$FAILED" ] && grep -q "Traceback (most recent call last)" "$STDERR_LOG"; then
        FAILED="Python traceback in the stderr log"
    fi
    # The flow writes final/metrics.json only after the last step it runs, so a missing
    # one means the run stopped early no matter how quiet it was.
    if [ -z "$FAILED" ] && \
        [ -z "$(find "$WORKDIR/runs" -maxdepth 3 -path "*/final/metrics.json" -print -quit 2>/dev/null)" ]; then
        FAILED="the flow produced no final/metrics.json"
    fi

    # A run stopped with --to writes final/metrics.json as well, but holds only
    # the metrics of the steps that ran.
    STOP_DIR="$WORKDIR/stopped"
    if [ -z "$FAILED" ]; then
        mkdir -p "$STOP_DIR"
        find "$DIR" -maxdepth 1 -type f -exec cp {} "$STOP_DIR" \;
        librelane --manual-pdk --to Checker.YosysSynthChecks "$STOP_DIR/counter.json" > "$STOP_DIR/librelane.log" 2>&1 || \
            FAILED="librelane --to exited with $?, see $STOP_DIR/librelane.log"
    fi

    # sak-run-summary.py reads the run directory the flow just wrote
    if [ -z "$FAILED" ]; then
        SUMMARY_ERR=$(WORKDIR="$WORKDIR" STOP_DIR="$STOP_DIR" RUNS_DIR="$RUNS_DIR" RAND="$RAND" python3 - <<'PYEOF' 2>&1
import json, os, runpy, shutil, subprocess, sys

workdir = os.environ["WORKDIR"]
debug = os.environ.get("DEBUG") == "1"


def summary(path):
    try:
        proc = subprocess.run(["sak-run-summary.py", "--json", path], capture_output=True, text=True, check=False)
    except FileNotFoundError:
        sys.exit("sak-run-summary.py: command not found")
    if debug:
        print(proc.stdout, proc.stderr, file=sys.stderr)
    try:
        return proc.returncode, json.loads(proc.stdout)
    except ValueError:
        sys.exit(f"sak-run-summary.py {path}: no JSON on stdout (exit {proc.returncode}): {proc.stderr.strip()[:300]}")


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


code, design = summary(workdir)
if code not in (0, 1):
    sys.exit(f"design dir: exit {code}")
if design.get("finished") is not True:
    sys.exit("design dir: finished is not true")
if not number(design["timing"]["setup_ws_ns"]):
    sys.exit("design dir: timing.setup_ws_ns is not a number")
if design["checks"]["lvs_errors"] != 0:
    sys.exit(f"design dir: checks.lvs_errors is {design['checks']['lvs_errors']}")
gds = design["final_views"].get("gds")
if not gds or not os.path.isfile(gds):
    sys.exit(f"design dir: final_views.gds {gds!r} is no file")
if len(design["steps"]) <= 10:
    sys.exit(f"design dir: only {len(design['steps'])} steps")
if not all(number(step["runtime_s"]) for step in design["steps"]):
    sys.exit("design dir: a step runtime_s is not a number")
corners = design["timing"]["corners"]
if not corners or not all("setup_violations" in c and "hold_violations" in c for c in corners):
    sys.exit("design dir: a timing.corners entry lacks setup_violations or hold_violations")

code, direct = summary(design["run_dir"])
if code not in (0, 1) or direct["run_dir"] != design["run_dir"]:
    sys.exit(f"run dir: exit {code}, run_dir {direct.get('run_dir')!r} differs from {design['run_dir']!r}")

copy = os.path.join(os.environ["RUNS_DIR"], os.environ["RAND"], "18_nofinal")
shutil.rmtree(copy, ignore_errors=True)
shutil.copytree(design["run_dir"], copy, symlinks=True)
shutil.rmtree(os.path.join(copy, "final"))
code, partial = summary(copy)
if code != 1 or partial.get("finished") is not False:
    sys.exit(f"run without final/: exit {code}, finished {partial.get('finished')!r}")
if not isinstance(partial.get("last_step"), str) or not partial["last_step"]:
    sys.exit("run without final/: last_step is not a non-empty string")
shutil.rmtree(copy, ignore_errors=True)

code, stopped = summary(os.environ["STOP_DIR"])
if code != 1 or stopped.get("finished") is not False:
    sys.exit(f"run stopped with --to: exit {code}, finished {stopped.get('finished')!r}")
if not stopped["last_step"].endswith("-checker-yosyssynthchecks"):
    sys.exit(f"run stopped with --to: last_step is {stopped['last_step']!r}")


def skip_and_gate(lines):
    """A step skipped with --skip before a step that ran, the last step gated off: still finished."""
    runs = [i for i, line in enumerate(lines) if line.startswith("Running '")]
    gated = ["Gating variable for step 'Misc.ReportManufacturability' set to 'False'- the step will be skipped.\n",
             "Skipping step 'Report Manufacturability'…\n"]
    return (lines[:runs[-2]] + ["Skipping step 'Skipped'…\n"] + lines[runs[-2]:runs[-1]] + gated
            + lines[runs[-1] + 1:])


def without_running(lines):
    """--log-level INFO drops the Running lines, a step skipped with --from at the start: still finished."""
    lines = [line for line in lines if not line.startswith("Running '")]
    start = lines.index("Starting…\n")
    return lines[:start + 1] + ["Skipping step 'Skipped'…\n"] + lines[start + 1:]


def reproducible(lines):
    """--reproducible stops at the last step."""
    last = max(i for i, line in enumerate(lines) if line.startswith("Running '"))
    return lines[:last] + ["Reproducible created at: 'x'\n"] + lines[last + 1:]


def resumed(lines):
    """--reproducible, then a --last-run session that ran to its end: finished."""
    return reproducible(lines) + lines[lines.index("Starting…\n"):]


# later librelane sessions on a run append to its flow.log
interrupted = ["Starting…\n", "Running 'Verilator.Lint' at 'x'…\n"]
viewer = ["Starting…\n", "Running 'OpenROAD.OpenGUI' at 'x'…\n", "Saving views to 'y'…\n", "Flow complete.\n"]
viewer_info = ["Starting…\n", "Saving views to 'y'…\n", "Flow complete.\n"]
full, stop = design["run_dir"], stopped["run_dir"]
for tag, run, edit, expected, source in (
        ("--skip and gated last step", full, skip_and_gate, True, "metrics.json"),
        ("no Running lines", full, without_running, True, "metrics.json"),
        ("--reproducible", full, reproducible, False, "metrics.json"),
        ("--reproducible, then a full session", full, resumed, True, "metrics.json"),
        ("interrupted session", full, lambda lines: lines + interrupted, False, "state_out.json"),
        ("viewer after --to", stop, lambda lines: lines + viewer, False, "metrics.json"),
        ("INFO viewer after --to", stop, lambda lines: lines + viewer_info, False, "metrics.json")):
    copy = os.path.join(os.environ["RUNS_DIR"], os.environ["RAND"], "18_log")
    shutil.rmtree(copy, ignore_errors=True)
    shutil.copytree(run, copy, symlinks=True)
    with open(os.path.join(copy, "flow.log"), encoding="utf-8") as handle:
        lines = handle.readlines()
    with open(os.path.join(copy, "flow.log"), "w", encoding="utf-8") as handle:
        handle.writelines(edit(lines))
    code, result = summary(copy)
    shutil.rmtree(copy, ignore_errors=True)
    if result.get("finished") is not expected:
        sys.exit(f"flow.log with {tag}: exit {code}, finished {result.get('finished')!r}")
    # after a session that did not save its views, the numbers come from the newest step
    path = result["input"][0]["path"]
    folder = "final" if source == "metrics.json" else result["last_step"]
    if (os.path.basename(os.path.dirname(path)), os.path.basename(path)) != (folder, source):
        sys.exit(f"flow.log with {tag}: numbers read from {path}")

empty = os.path.join(os.environ["RUNS_DIR"], os.environ["RAND"], "18_empty")
os.makedirs(empty, exist_ok=True)
code, none = summary(empty)
os.rmdir(empty)
if code != 2 or none.get("status") != "error":
    sys.exit(f"empty dir: exit {code}, status {none.get('status')!r}")

# a metrics.json that cannot be read as clean is an input error
metric_keys = runpy.run_path(shutil.which("sak-run-summary.py"))["METRIC_KEYS"]
with open(os.path.join(design["run_dir"], "final", "metrics.json"), encoding="utf-8") as handle:
    metrics = json.load(handle)
for tag, changed in (("string check metric", {**metrics, "design__lvs_error__count": "0"}),
                     ("renamed metrics", {(f"renamed_{k}" if k in metric_keys.values() else k): v
                                          for k, v in metrics.items()})):
    copy = os.path.join(os.environ["RUNS_DIR"], os.environ["RAND"], "18_metrics")
    shutil.rmtree(copy, ignore_errors=True)
    shutil.copytree(design["run_dir"], copy, symlinks=True)
    with open(os.path.join(copy, "final", "metrics.json"), "w", encoding="utf-8") as handle:
        json.dump(changed, handle)
    code, bad = summary(copy)
    shutil.rmtree(copy, ignore_errors=True)
    if code != 2 or bad.get("status") != "error":
        sys.exit(f"{tag}: exit {code}, status {bad.get('status')!r}")
PYEOF
)
        [ $? -eq 0 ] || FAILED="sak-run-summary.py check failed: $SUMMARY_ERR"
    fi

    if [ -n "$FAILED" ]; then
        echo "[ERROR] Test <LibreLane smoke-test with ihp-sg13g2> FAILED ($FAILED). Check the logs <$LOG> and <$STDERR_LOG>."
        exit 1
    else
        echo "[INFO] Test <LibreLane smoke-test with ihp-sg13g2> passed."
        exit 0
    fi
else
    echo "[ERROR] Test <LibreLane smoke-test with ihp-sg13g2> FAILED. LibreLane is not installed!"
    exit 1
fi
