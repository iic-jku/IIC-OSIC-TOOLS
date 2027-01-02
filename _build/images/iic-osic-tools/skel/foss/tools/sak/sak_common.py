#!/usr/bin/env python3
# ========================================================================
# Shared code of sak_drc.py, sak_lvs.py and sak_pex.py
#
# SPDX-FileCopyrightText: 2021-2027 Harald Pretl and Simon Dorrer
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
# Imported by these modules (not a command itself).
# ========================================================================

"""Options, PDK and layout lookup, tool runs and verdict output of the SAK DRC, LVS and PEX commands."""

import contextlib
import glob
import gzip
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
import zlib
from typing import Callable, NamedTuple, NoReturn

# Netlists, reports and Tcl scripts pass through unchanged, also with bytes that are no UTF-8
TEXT = {"encoding": "utf-8", "errors": "surrogateescape", "newline": "\n"}

MAG_EXT = (".mag", ".mag.gz")
GDS_EXT = (".gds", ".gds.gz")
# the layout views looked up for a cell name, in this order: the Magic view is found before the GDS views
LAYOUT_VIEWS = (".mag", ".mag.gz", ".gds", ".gds.gz", ".klay.gds")

SMILEY = "\n".join((
    '      .-"""""-.',
    "    .'  _   _  '.",
    "   /   (o) (o)   \\",
    "  |       <       |",
    "  |    {mouth}    |",
    "   \\             /",
    "    '.         .'",
    "      '-.....-'",
))


# ========================================================================
# messages and the end of a run
# ========================================================================

# wrong usage or a missing parameter, the same exit code in all commands
ERR_NO_PARAM = 3
# Ctrl-C, timeout or a batch system, and a closed terminal
END_SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)


class SakError(Exception):
    """A run that ends without a result. ``code`` is the exit code of the command, str() the message.

    ``reason`` is the error text of the --json object, without it the text follows from the exit code.
    """

    def __init__(self, code: int, message: str, reason: str = ""):
        super().__init__(message)
        self.code = code
        self.reason = reason


class HelpRequest(SakError):
    """--help was given, or no argument at all (exit code 3 instead of 0)."""


class Result(NamedTuple):
    """The result of a DRC or LVS run."""

    clean: bool
    cell: str
    layout: str  # as given, not a decompressed copy
    reports: list[str]
    notes: list[str]  # findings that the reports do not show


def error(code: int, *messages: str) -> NoReturn:
    """Print ``messages`` as errors and end the run with ``code``."""
    for message in messages:
        print(f"[ERROR] {message}")
    raise SakError(code, " ".join(messages))


def option_error(code: int, message: str) -> NoReturn:
    """A wrong option, whose message also goes into the --json object."""
    print(f"[ERROR] {message}!")
    raise SakError(code, message, message)


@contextlib.contextmanager
def os_errors(code: int):
    """Decorator for run(): an OSError (an unwritable result directory, a tool that cannot start) becomes a SakError with ``code``."""
    try:
        yield
    except OSError as exc:
        print(f"[ERROR] {exc}")
        raise SakError(code, str(exc), str(exc)) from exc


class JsonResult:
    """The one JSON object of a --json run, on the stdout the command was started with.

    Everything else, also the output of the tools, goes to stderr.
    """

    def __init__(self, tool: str, reasons: dict[int, str]):
        self.tool = tool
        self.reasons = reasons
        self.done = False
        sys.stdout.flush()
        self._fd = os.dup(1)
        os.dup2(2, 1)

    def _print(self, obj: dict) -> None:
        with os.fdopen(os.dup(self._fd), "w", encoding="utf-8") as out:
            out.write(json.dumps(obj) + "\n")
        self.done = True

    def print_error(self, code: int, reason: str = "") -> None:
        """The error object of a run that ends without a result."""
        reason = reason or self.reasons.get(code, f"{self.tool}.sh ended with exit code {code}")
        reason = re.sub(r"[\x00-\x1f]", " ", reason)
        self._print({"schema": 1, "tool": self.tool, "status": "error", "error": reason, "exit_code": code, "input": []})

    def report(self, result: Result, no_result: int) -> str:
        """Print the result that sak-report.py reads from the reports, compared against the layout for staleness.

        The exit code of the command follows its own verdict, so a result that contradicts it is not printed. Then the return value is the error text.
        """
        clean = result.clean
        helper = os.path.join(os.path.dirname(os.path.realpath(__file__)), "sak-report.py")
        run = subprocess.run([sys.executable, helper, "--json", "--tool", self.tool, "--newer-than", result.layout, *result.reports],
                             stdout=subprocess.PIPE, check=False)
        try:
            obj = json.loads(run.stdout)
        except ValueError:
            obj = {}
        # 0 and 1 are the verdict of sak-report.py, anything else means it could not read a report (its message is on stderr)
        if run.returncode not in (0, 1) or not obj:
            print("[ERROR] sak-report.py could not summarize the reports!")
            detail = f": {obj['error']}" if obj.get("error") else ""
            reason = f"sak-report.py could not summarize the reports (exit code {shell_status(run.returncode)}){detail}"
            raise SakError(no_result, reason, reason)
        seen_clean = run.returncode == 0
        if seen_clean and not clean and result.notes:
            obj.update(status="findings", match=False, notes=result.notes)
            seen_clean = False
        if seen_clean != clean:
            words = {True: "clean", False: "findings"}
            reason = f"sak-report.py reads the reports as {words[seen_clean]}, but {self.tool}.sh found {words[clean]}"
            print(f"[ERROR] {reason}!")
            return reason
        self._print(obj)
        return ""


def finish_check(result: Result, as_json: JsonResult | None, no_result: int, good: str, bad: str) -> tuple[int, str]:
    """The end of the DRC and LVS commands: the --json object and the verdict. Returns the exit code and the error text for --json."""
    reason = as_json.report(result, no_result) if as_json else ""
    print("---")
    print(good if result.clean else bad)
    print(SMILEY.replace("{mouth}", "\\_____/" if result.clean else " _____ "))
    print("---")
    if result.clean:
        print("[DONE] Bye!")
    return (0 if result.clean else 1), reason


def end_by_signal(number: int, _frame) -> NoReturn:
    """Signal handler: end the run as on Ctrl-C, which stops the tools and deletes the temporary files."""
    # the first signal counts: timeout sends SIGTERM twice, and the second one could stop the clean-up
    for other in END_SIGNALS:
        signal.signal(other, signal.SIG_IGN)
    raise KeyboardInterrupt(number)


def open_std_streams() -> None:
    """Open /dev/null in place of a closed stdin, stdout or stderr (2>&-), else the next opened file takes its number and gets the messages."""
    for fd, name in enumerate(("stdin", "stdout", "stderr")):
        try:
            os.fstat(fd)
        except OSError:
            # the lowest free number, which is fd
            os.set_inheritable(os.open(os.devnull, os.O_RDWR), True)
            setattr(sys, name, open(fd, "w" if fd else "r", encoding="utf-8", closefd=False))  # pylint: disable=consider-using-with


def run_command(tool: str, usage: str, run: Callable, finish: Callable, crash_code: int, json_reasons: dict[int, str] | None = None) -> NoReturn:
    """Run a command with the arguments of the process, and end the process with its exit code.

    ``run(arguments, program name)`` does the work, and ``finish(what it returned, JsonResult or None)`` prints the end and returns the exit code and the error text for --json.
    ``json_reasons`` maps the exit codes to the error texts of --json, None for a command without --json.
    An unexpected exception ends with ``crash_code``, since Python's own exit code 1 would read as findings.
    """
    # the command as the user called it: the .sh wrapper passes its name in SAK_PROG, which the tools must not inherit
    prog = os.environ.pop("SAK_PROG", "") or sys.argv[0]
    # as in a shell: a closed pipe (| head) ends the command quietly
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    open_std_streams()
    for stream in (sys.stdout, sys.stderr):
        # line by line, so that the messages keep their order with those of the tools
        stream.reconfigure(line_buffering=True, errors="surrogateescape")
    args = sys.argv[1:]
    result = None
    if json_reasons is not None and "--json" in args:
        args = [a for a in args if a != "--json"]
        result = JsonResult(tool, json_reasons)
    reason = ""
    for number in END_SIGNALS:
        # a signal that is ignored stays so, as SIGHUP under nohup
        if signal.getsignal(number) != signal.SIG_IGN:
            signal.signal(number, end_by_signal)
    try:
        code, reason = finish(run(args, prog), result)
    except HelpRequest as exc:
        print(usage.replace("{prog}", prog))
        # --json promises a result object, which the usage is not
        code = ERR_NO_PARAM if result else exc.code
    except SakError as exc:
        code, reason = exc.code, exc.reason
    except KeyboardInterrupt as exc:
        # end by the signal, so that a calling script stops as well
        number = exc.args[0] if exc.args else signal.SIGINT
        signal.signal(number, signal.SIG_DFL)
        os.kill(os.getpid(), number)
        code = 128 + number
    except Exception as exc:  # pylint: disable=broad-except
        code, reason = crash_code, f"unexpected {type(exc).__name__}: {exc}"
        # the messages themselves may be what fails (a full disk)
        with contextlib.suppress(OSError):
            print(f"[ERROR] {reason}")
    if result and not result.done:
        result.print_error(code, reason)
    try:
        sys.stdout.flush()
    except OSError:
        code = crash_code
    sys.exit(code)


# ========================================================================
# options
# ========================================================================

class Option(NamedTuple):
    """An option with a long name, a letter, or both. ``value`` tells if it takes a value."""

    name: str = ""
    letter: str = ""
    value: bool = False


def parse_options(args: list[str], options: list[Option]) -> tuple[list[tuple[str, str]], list[str]]:
    """Split ``args`` into the options in their order, as (letter or --name, value), and the other arguments.

    An unknown option, one without its value and one behind the first other argument, where it would have no effect, are errors.
    """
    if not args:
        raise HelpRequest(ERR_NO_PARAM, "No arguments given")
    letters = {o.letter: o for o in options if o.letter}
    names = {o.name: o for o in options if o.name}
    found: list[tuple[str, str]] = []
    rest: list[str] = []
    queue = list(args)
    while queue:
        arg = queue.pop(0)
        if arg == "--":
            return found, rest + queue
        if arg.startswith("--"):
            name, has_value, value = arg[2:].partition("=")
            if rest:
                option_error(ERR_NO_PARAM, f"Option --{name} must be placed before the cell name")
            if name == "help":
                if has_value:
                    option_error(ERR_NO_PARAM, "Option --help takes no value")
                raise HelpRequest(0, "--help prints the usage")
            if name not in names:
                option_error(ERR_NO_PARAM, f"Unknown option --{name} (--help lists the options)")
            option = names[name]
            if option.value and not has_value:
                if not queue:
                    option_error(ERR_NO_PARAM, f"Option --{name} needs a value")
                # a value is taken as it is, also if it looks like an option
                value = queue.pop(0)
            elif has_value and not option.value:
                option_error(ERR_NO_PARAM, f"Option --{name} takes no value")
            found.append((option.letter or f"--{name}", value))
        elif len(arg) < 2 or arg[0] != "-":
            rest.append(arg)
        elif rest:
            option_error(ERR_NO_PARAM, f"Option {arg} must be placed before the cell name")
        else:
            cluster = arg[1:]
            while cluster:
                letter, cluster = cluster[0], cluster[1:]
                if letter == "-":
                    option_error(ERR_NO_PARAM, f"Unknown option <{arg}> (--help lists the options)")
                if letter not in letters:
                    option_error(ERR_NO_PARAM, f"Unknown option -{letter} (--help lists the options)")
                elif not letters[letter].value:
                    found.append((letter, ""))
                elif cluster or queue:
                    found.append((letter, cluster or queue.pop(0)))
                    break
                else:
                    option_error(ERR_NO_PARAM, f"Option -{letter} needs a value")
    return found, rest


class Debug:
    """The -d switch: messages that only a debug run prints."""

    def __init__(self) -> None:
        self.on = False

    def __call__(self, message: str) -> None:
        if self.on:
            print(f"[INFO] {message}")

    def option(self, flag: str, value: str, options: list[Option]) -> None:
        """Print an option, and turn the messages on at -d."""
        if flag == "d":
            print("[INFO] DEBUG is enabled!")
            self.on = True
        elif flag.startswith("--"):
            self(f"option {flag}{'=' + value if value else ''} is set.")
        elif any(o.letter == flag and o.value for o in options):
            self(f"flag -{flag} is set to <{value}>.")
        else:
            self(f"flag -{flag} is set.")


# ========================================================================
# PDK, layout and tools
# ========================================================================

# in this order, the first pattern found in the PDK name wins
PDK_FAMILIES = (
    ("sky130", r"sky130"),
    ("gf180mcu", r"gf180mcu"),
    ("ihp-sg13g2", r"ihp-sg13g2"),
    ("ihp-sg13cmos5l", r"ihp-sg13cmos5l"),
    ("ics55", r"^ics55"),
    ("asap7", r"asap7"),
    ("TR-1um", r"^TR-1um"),
    ("nangate45", r"^nangate45"),
)
IHP = ("ihp-sg13g2", "ihp-sg13cmos5l")
# these PDKs have no Magic technology and no Netgen setup
NO_MAGIC = ("ics55", "asap7", "TR-1um", "nangate45")


def pdk_environment(names: tuple[str, ...], code: int) -> None:
    """Stop with ``code`` if one of the environment variables ``names`` is not set."""
    for name in names:
        if not os.environ.get(name):
            error(code, f"Variable {name} not set!")


def pdk_family(supported: tuple[str, ...], code: int, debug: Debug) -> str:
    """The family of $PDK, which has to be one of ``supported``."""
    pdk = os.environ["PDK"]
    for family, pattern in PDK_FAMILIES:
        if family in supported and re.search(pattern, pdk, flags=re.I):
            debug(f"{family} PDK selected.")
            return family
    error(code, f"The PDK {pdk} is not yet supported!")


def find_view(cell: str, magic: bool = True) -> str:
    """The layout file of ``cell``, looked up as LAYOUT_VIEWS lists them, empty if there is none."""
    for ext in LAYOUT_VIEWS:
        if (magic or ext not in MAG_EXT) and os.path.isfile(cell + ext):
            return cell + ext
    return ""


def find_layout(args: list[str], bad_format: int, not_found: int, magic: bool = True) -> str:
    """The layout for the cell name or layout file given as first argument. ``magic`` includes the Magic views."""
    if not args or not args[0]:
        error(ERR_NO_PARAM, "No cellname provided!")
    cell = args[0]
    if os.path.isfile(cell):
        if not cell.endswith(MAG_EXT + GDS_EXT):
            error(bad_format, f"Unsupported layout format <{cell}> (expected .mag, .mag.gz, .gds, .gds.gz, .klay.gds)!")
        return cell
    layout = find_view(cell, magic)
    if not layout:
        error(not_found, f"Layout <{cell}> not found!")
    return layout


def cell_of_layout(layout: str) -> str:
    """The cell name of a layout file: only a known extension goes, so a name containing dots is not truncated.

    A layout drawn in KLayout is named <cell>.klay.gds, so .klay goes as well to reach the name of the GDS top cell.
    """
    name = os.path.basename(layout)
    for ext in (".klay.gds", ".mag.gz", ".gds.gz", ".mag", ".gds"):
        if name.endswith(ext):
            return name[:-len(ext)]
    return name


def need_tools(code: int, *tools: tuple[str, str]) -> None:
    """Stop with ``code`` if a tool, given as (command, name in the message), is not in PATH."""
    for command, name in tools:
        if not shutil.which(command):
            error(code, f"{name} could not be found!")


def result_dir(value: str) -> str:
    """The result directory given with -w."""
    if not value:
        # an unset variable in a script, whose results would land in the current directory
        option_error(ERR_NO_PARAM, "Option --workdir (-w) needs a directory, got an empty name")
    return os.path.realpath(value)


def current_dir() -> str:
    """The current directory as the shell names it, with the symlinks the user went through."""
    pwd = os.environ.get("PWD", "")
    try:
        if os.path.isabs(pwd) and os.path.samefile(pwd, "."):
            return pwd
    except OSError:
        pass
    return os.getcwd()


def decompress(source: str, target: str, code: int) -> str:
    """Decompress the layout ``source`` to ``target``, since Magic cannot read a gzipped layout.

    An error stops the command with ``code``: the part read so far could give a clean verdict.
    """
    try:
        with gzip.open(source, "rb") as src, open(target, "wb") as dst:
            shutil.copyfileobj(src, dst)
    except (OSError, EOFError, zlib.error) as exc:
        remove(target)
        error(code, f"Could not decompress <{source}> to <{target}>: {exc}!")
    return target


def check_cells_defined(layout: str, cell: str, code: int) -> None:
    """Stop with ``code`` if the GDS ``layout`` does not define a cell that ``cell`` uses, directly or through other cells.

    KLayout, gdscheck, DaVinci and kpex take such a cell for an empty one without a message, so the result would be that of the rest. Magic looks for the cell elsewhere.
    """
    # here, since a run with Magic alone does not need it
    import klayout.db as kdb  # pylint: disable=import-outside-toplevel
    # the cells without their shapes, which takes less time and memory
    options = kdb.LoadLayoutOptions()
    options.set_layer_map(kdb.LayerMap(), False)
    db = kdb.Layout()
    try:
        db.read(layout, options)
    except RuntimeError as exc:
        error(code, f"KLayout could not read <{layout}>: {exc}!")
    # the sky130 decks check the top cell of the file, whatever its name
    tops = [db.cell(cell)] if db.cell(cell) else db.top_cells()
    used = {index for top in tops for index in (top.cell_index(), *top.called_cells())}
    undefined = sorted(db.cell(index).name for index in used if db.cell(index).is_ghost_cell())
    if undefined:
        more = f" and {len(undefined) - 10} more" if len(undefined) > 10 else ""
        error(code, f"The GDS uses cells that it does not define, so there is no result: {', '.join(undefined[:10])}{more}!", "Add them to the GDS, then re-run.")


def glob_match(pattern: str, text: str) -> bool:
    """True if ``text`` matches the glob ``pattern`` as Magic reads it, a port of Match() in its utils/match.c.

    fnmatch does not do: Magic takes a backslash as escape character, but not between [ and ], and a range also backwards ([z-a]).
    """
    p = t = 0
    while p < len(pattern):
        char = pattern[p]
        if char == "*":
            rest = pattern[p + 1:]
            return not rest or any(glob_match(rest, text[i:]) for i in range(t, len(text)))
        if t == len(text):
            return False
        if char == "[":
            p += 1
            while True:
                if p == len(pattern) or pattern[p] == "]":
                    return False
                if pattern[p] == text[t]:
                    break
                if pattern[p + 1:p + 2] == "-":
                    if p + 2 == len(pattern):
                        return False
                    low, high = sorted((pattern[p], pattern[p + 2]))
                    if low <= text[t] <= high:
                        break
                    p += 2
                p += 1
            end = pattern.find("]", p)
            p = end if end >= 0 else len(pattern)
        elif char != "?":
            if char == "\\":
                p += 1
            if pattern[p:p + 1] != text[t]:
                return False
        p += 1
        t += 1
    return t == len(text)


# ========================================================================
# files
# ========================================================================

def remove(*paths: str) -> None:
    """rm -rf"""
    for path in paths:
        if os.path.isdir(path) and not os.path.islink(path):
            shutil.rmtree(path)
        elif os.path.lexists(path):
            os.remove(path)


def remove_matching(directory: str, *patterns: str) -> None:
    """rm -rf <directory>/<pattern>, the directory name is no pattern."""
    for pattern in patterns:
        remove(*glob.glob(os.path.join(glob.escape(directory), pattern)))


def new_dir(path: str) -> None:
    """An empty directory, so that its contents only reflect this run."""
    remove(path)
    os.makedirs(path)


def files_below(directory: str, ext: str) -> list[str]:
    """All files below ``directory`` that end with ``ext``, sorted."""
    return sorted(os.path.join(base, name) for base, _, names in os.walk(directory) for name in names if name.endswith(ext))


def read_text(path: str) -> str:
    """The contents of a text file, empty if it cannot be read (a log that was never written)."""
    try:
        with open(path, **TEXT) as fh:
            return fh.read()
    except OSError:
        return ""


def count_text(needle: str, *paths: str) -> int:
    """How often ``needle``, a text within one line, occurs in the files. Reads by line, since the reports of a chip can take hundreds of MB."""
    count = 0
    for path in paths:
        with contextlib.suppress(OSError), open(path, "rb") as fh:
            count += sum(line.count(needle.encode()) for line in fh)
    return count


def write_text(path: str, text: str) -> None:
    """Write a text file."""
    with open(path, "w", **TEXT) as fh:
        fh.write(text)


def write_lines(path: str, lines: list[str]) -> None:
    """Write a text file from lines without line ends."""
    write_text(path, "".join(line + "\n" for line in lines))


def has_line(text: str, pattern: str) -> bool:
    """True if a line of ``text`` matches (^ and $ are the ends of a line)."""
    return re.search(pattern, text, flags=re.M) is not None


# ========================================================================
# running tools
# ========================================================================

def shell_status(returncode: int) -> int:
    """The exit code as the shell gives it, 128 + n for signal n."""
    return 128 - returncode if returncode < 0 else returncode


def process_stat(pid: int | str) -> list[str]:
    """State, parent pid and the further fields of /proc/<pid>/stat, empty if the process is gone."""
    # <pid> (<name>) <state> <parent pid> ..., the name can hold blanks and parentheses
    return read_text(f"/proc/{pid}/stat").rpartition(")")[2].split()


def terminate(*tools: subprocess.Popen) -> None:
    """Terminate tools and the processes they started, e.g. the KLayout runs of run_drc.py, which would go on without it.

    Waits until all of them have ended, so that they write no more files, and kills what is left after 3 s.
    """
    pids = [proc.pid for proc in tools if proc.poll() is None]
    if not pids:
        return
    children: dict[int, list[int]] = {}
    for path in glob.glob("/proc/[0-9]*"):
        pid = os.path.basename(path)
        if stat := process_stat(pid):
            children.setdefault(int(stat[1]), []).append(int(pid))
    for pid in pids:
        pids += children.get(pid, [])
    for number in (signal.SIGTERM, signal.SIGKILL):
        for pid in pids:
            with contextlib.suppress(OSError):
                os.kill(pid, number)
        end = time.monotonic() + 3
        # a zombie (Z) has ended, its parent has not asked for the exit code yet
        while (pids := [pid for pid in pids if process_stat(pid)[:1] not in ([], ["Z"])]) and time.monotonic() < end:
            time.sleep(0.05)


class Jobs:
    """Runs tools, in the foreground or in background threads, and stops them on Ctrl-C."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._running: set[subprocess.Popen] = set()
        self._threads: list[threading.Thread] = []
        self._errors: list[BaseException] = []
        self._stopped = False

    def run(self, command: list[str], log: str | None = None, **kwargs) -> int:
        """Run ``command`` and return its exit code as the shell gives it. stdout and stderr go to ``log``, without it nowhere."""
        with open(log or os.devnull, "wb") as out:
            kwargs.setdefault("stderr", subprocess.STDOUT)
            if threading.current_thread() is not threading.main_thread():
                kwargs.setdefault("stdin", subprocess.DEVNULL)
            with self._lock:
                if self._stopped:
                    return 130
                # pylint: disable-next=consider-using-with
                proc = subprocess.Popen(command, stdout=out, **kwargs)
                self._running.add(proc)
            try:
                return shell_status(proc.wait())
            except KeyboardInterrupt:
                self.stop()
                raise
            finally:
                with self._lock:
                    self._running.discard(proc)

    def run_tee(self, command: list[str], log: str) -> int:
        """As run(), with the output also on the terminal."""
        with open(log, "wb") as out, subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
            try:
                while chunk := proc.stdout.read1():
                    out.write(chunk)
                    print(chunk.decode("utf-8", "replace"), end="", flush=True)
                return shell_status(proc.wait())
            except KeyboardInterrupt:
                terminate(proc)
                raise

    def start(self, func: Callable, *args) -> None:
        """Call ``func`` in the background. It runs its tools with run(), without a terminal as stdin."""
        def call() -> None:
            try:
                func(*args)
            except BaseException as exc:  # pylint: disable=broad-except
                self._errors.append(exc)

        thread = threading.Thread(target=call, daemon=True)
        self._threads.append(thread)
        thread.start()

    def lanes(self, count: int, func: Callable[[str], None], parts: list[str]) -> None:
        """Call ``func`` for every part in at most ``count`` background lanes, each lane works through its parts one after another.

        The parts are dealt in snake order (lane 1, 2, ..., n, n, ..., 2, 1, 1, ...), so the long parts listed first land in different lanes.
        """
        lanes: list[list[str]] = [[] for _ in range(count)]
        for i, part in enumerate(parts):
            pos = i % (2 * count)
            lanes[pos if pos < count else 2 * count - 1 - pos].append(part)

        def work(lane: list[str]) -> None:
            for part in lane:
                func(part)

        for lane in lanes:
            if lane:
                self.start(work, lane)

    def wait(self) -> None:
        """Wait for everything in the background, and raise the first exception of it."""
        try:
            for thread in self._threads:
                # with a timeout, since a signal that comes just before join() blocks is not handled until it returns
                while thread.is_alive():
                    thread.join(0.5)
        except KeyboardInterrupt:
            self.stop()
            raise
        if self._errors:
            raise self._errors[0]

    def stop(self) -> None:
        """Terminate the running tools and start no more."""
        with self._lock:
            self._stopped = True
            terminate(*self._running)


def log_exit_status(log: str, status: int) -> None:
    """End a KLayout log with the exit status, which the evaluation reads."""
    with open(log, "a", **TEXT) as fh:
        fh.write(f"[INFO] KLayout exit status: {status}\n")


# ========================================================================
# Magic scripts
# ========================================================================

def tcl_read_gds(layout: str, cell: str, marker: str, flatglob: list[str] | None = None) -> list[str]:
    """Tcl lines that read a GDS and load ``cell``.

    If the GDS has no such top cell, Magic would silently load an empty cell and give a clean result.
    So the script checks for it first and, if it is missing, writes the top cells found to ``marker`` and quits.
    ``flatglob`` are the patterns of the cells that Magic reads flat into their parents, in braces, which keep Tcl from substituting [...] and \\ in them.
    """
    return [
        *(f"gds flatglob {{{pattern}}}" for pattern in flatglob or []),
        f"gds read {layout}",
        f"if {{[lsearch [cellname list topcells] {{{cell}}}] < 0}} {{",
        f"    set _fp [open {{{marker}}} w]",
        "    puts $_fp [cellname list topcells]",
        "    close $_fp",
        "    quit -noprompt",
        "}",
        f"load {cell}",
    ]


def tcl_flatten(cell: str, new_name: str, log_kept: str = "") -> list[str]:
    """Tcl lines that flatten the loaded top cell ``cell`` into ``new_name``, but keep the cells that Magic extracts as one device.

    A cell whose "device" property names a device type (the MoM capacitors of ihp-sg13cmos5l) extracts as one device, which a plain flatten dissolves.
    Magic 8.3.720 extracts a cell with a "gencell" property through the procedure <library>::<gencell>_extract if the PDK defines it (a KLayout PCell read from GDS), and its result wins over the "device" property.
    sak_device returns what Magic extracts the cell as (ExtGetDeviceString in extract/ExtBasic.c), so both kinds are kept.
    So every other cell gets the property "flatten", and flatten -doproperty flattens only those.
    The top cell is always flattened, and a "device primitive" cell (sky130A cap_vpp, gf180mcuD bipolars) too, as Magic would write it with one pin per label.
    A cell is made writeable first, since Magic drops a property on a read-only cell (a PDK library cell, a .mag locked by another Magic).
    expand all reads every cell of a .mag view, so that the loop sees all their properties.
    The flat copy gets a name of its own first (<cell>_flat), since flattening a cell into itself crashes Magic in an infinite loop (https://github.com/RTimothyEdwards/netgen/issues/106).
    ``log_kept`` is the text in front of the kept cells in the Magic log, without it they are not logged.
    """
    keep = ["        lappend _kept $_c"] if log_kept else []
    return [
        "expand all",
        "proc sak_device {c} {",
        "    set p [cellname property $c]",
        "    set g [lindex [lsearch -inline -index 0 -exact $p gencell] 1]",
        '    if {$g ne ""} {',
        "        set l [lindex [lsearch -inline -index 0 -exact $p library] 1]",
        '        if {$l eq ""} {set l toolkit}',
        "        set x ::${l}::${g}_extract",
        '        if {[info commands $x] ne "" && ![catch {$x [lindex [lsearch -inline -index 0 -exact $p parameters] 1]} r] && [string trim $r] ne ""} {return [string trim $r]}',
        "    }",
        "    return [lindex [lsearch -inline -index 0 -exact $p device] 1]",
        "}",
        *(["set _kept {}"] if log_kept else []),
        "foreach _c [cellname list allcells] {",
        "    set _d [sak_device $_c]",
        f'    if {{$_d ne "" && ![string match primitive* $_d] && $_c ne {{{cell}}}}} {{',
        *keep,
        "        continue",
        "    }",
        "    cellname writeable $_c true",
        "    cellname property $_c flatten true",
        "}",
        *([f'if {{[llength $_kept] > 0}} {{puts "{log_kept}[join [lsort $_kept] {{ }}]"}}'] if log_kept else []),
        f"flatten -doproperty {cell}_flat",
        f"load {cell}_flat",
        f"cellname delete {cell}",
        f"cellname rename {cell}_flat {new_name}",
        "select top cell",
    ]


def magic_command(script: str) -> list[str]:
    """The call of Magic that runs ``script`` with the setup of the PDK."""
    return ["magic", "-dnull", "-noconsole", "-rcfile",
            f"{os.environ['PDKPATH']}/libs.tech/magic/{os.environ['PDK']}.magicrc", script]


def check_top_cell(marker: str, cell: str, code: int, hint: str) -> None:
    """Stop with ``code`` if the script of tcl_read_gds() did not find ``cell`` as top cell."""
    if not os.path.isfile(marker):
        return
    found = read_text(marker).rstrip("\n")
    remove(marker)
    error(code, f"GDS top cell does not match <{cell}>!", f"GDS top cell(s) found: <{found}>.", hint)
