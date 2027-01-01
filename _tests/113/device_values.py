# SPDX-FileCopyrightText: 2026-2027 Patrick Fath
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Simulate every device of the active IHP PDK in ngspice, Xyce and VACASK and compare one current or capacitance per device with its reference.
#
# The references are results of the PDK models themselves (iic-jku/IHP-Open-PDK e5c53db7, ngspice 47), not measurements.
# They only detect a change of a model, a simulator or a compiled Verilog-A file. They do not show that a model is right.

import math
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field

from vacask.rawfile import rawread

# The simulators agree within 0.3 % where no defect is known, and a model that moves by 1 % has to be found.
VALUE_LIMIT = 0.005
# m=4 against four devices in parallel. The antenna diodes differ by 0.13 % in ngspice.
MULTIPLIER_LIMIT = 0.005

FREQUENCY = 1e6

ISSUE = "https://github.com/iic-jku/IHP-Open-PDK/issues/"
IHP_ISSUE = "https://github.com/IHP-GmbH/IHP-Open-PDK/issues/"


@dataclass
class Known:
    """A reported defect. The result has to be the wrong one that is listed here, so a further change is still found."""

    link: str
    value: float | None = None
    multiplier: float | None = None  # value with m=4 divided by the value of four devices
    missing: tuple[str, ...] = ()  # the simulation stops for one of these reasons, because the model is not in the PDK


@dataclass
class Device:
    name: str
    libs: str  # corner files and their sections
    instance: str  # node a is driven and measured, node g is the second bias
    kind: str  # "I": DC current into node a, "C": capacitance at node a
    bias: float  # voltage at node a
    reference: float | None  # in A or F, None: only the known wrong value is there, the right one is open
    gate: float = 0.0  # voltage at node g
    before: str = ""  # a device that stands before this one in the netlist
    known: dict[str, Known] = field(default_factory=dict)  # by simulator
    vacask_m: bool = True  # False: the subcircuit declares no m, which ngspice and Xyce add on their own and VACASK does not


def no_xyce_model(subcircuit):
    # The MoM capacitors have no subcircuit in ihp-sg13g2, and ihp-sg13cmos5l has no capacitor file at all.
    return {"xyce": Known(ISSUE + "101 finding 4", missing=(f"no subcircuit {subcircuit}", "no file cornerCAP.lib"))}


def xyce_resistor(value, multiplier, more=""):
    # wrong width and a fixed mismatch offset, and m has no effect
    return {"xyce": Known(f"{ISSUE}101 findings 3 and 28, {IHP_ISSUE}1238{more}", value, multiplier)}


FIRST_WIDTH = f", {ISSUE}101 finding 34 (contact resistance of the resistor before it)"


def xyce_antenna(value):
    return {"xyce": Known(f"{ISSUE}68, xyce/models/diodes.lib is older than the ngspice file", value)}


def hbt_multiplier():
    # The VACASK model is converted from the ngspice one and has the same defect.
    return {simulator: Known(IHP_ISSUE + "1454", multiplier=0.25) for simulator in ("ngspice", "vacask")}


# The devices that both PDKs have. CMOS5L links to the SG13G2 models or has a copy, so the references are the same.
DEVICES = [
    # MOS transistors: on current, subthreshold current, slow and fast corner
    Device("lv_nmos", "MOSlv mos_tt", "a g 0 0 sg13_lv_nmos w=1u l=0.13u ng=1", "I", 1.2, 4.00526e-4, gate=1.2),
    Device("lv_pmos", "MOSlv mos_tt", "a g 0 0 sg13_lv_pmos w=1u l=0.13u ng=1", "I", -1.2, -2.11455e-4, gate=-1.2),
    Device("hv_nmos", "MOShv mos_tt", "a g 0 0 sg13_hv_nmos w=1u l=0.45u ng=1", "I", 3.3, 5.32684e-4, gate=3.3),
    Device("hv_pmos", "MOShv mos_tt", "a g 0 0 sg13_hv_pmos w=1u l=0.4u ng=1", "I", -3.3, -2.51348e-4, gate=-3.3),
    Device("lv_nmos_weak", "MOSlv mos_tt", "a g 0 0 sg13_lv_nmos w=1u l=0.13u ng=1", "I", 1.2, 9.79917e-8, gate=0.3),
    Device("hv_nmos_weak", "MOShv mos_tt", "a g 0 0 sg13_hv_nmos w=1u l=0.45u ng=1", "I", 3.3, 4.50446e-6, gate=0.7),
    Device("lv_nmos_ss", "MOSlv mos_ss", "a g 0 0 sg13_lv_nmos w=1u l=0.13u ng=1", "I", 1.2, 3.16939e-4, gate=1.2),
    Device("lv_nmos_ff", "MOSlv mos_ff", "a g 0 0 sg13_lv_nmos w=1u l=0.13u ng=1", "I", 1.2, 4.92826e-4, gate=1.2),
    # MOS transistors: gate capacitance, and drain capacitance with the junction sizes given for ten gates
    Device("lv_nmos_gate", "MOSlv mos_tt", "0 a 0 0 sg13_lv_nmos w=10u l=1u ng=1", "C", 1.2, 1.29665e-13),
    Device("hv_nmos_gate", "MOShv mos_tt", "0 a 0 0 sg13_hv_nmos w=10u l=1u ng=1", "C", 3.3, 5.00487e-14),
    Device("lv_nmos_drain", "MOSlv mos_tt", "a 0 0 0 sg13_lv_nmos w=10u l=0.13u ng=10 as=10p ad=10p ps=20u pd=20u", "C", 1.2, 1.11171e-14,
           known={"xyce": Known(ISSUE + "101 finding 2", 4.44311e-15)}),
    # Resistors. Each has its own netlist, because Xyce takes the contact resistance of the first width for all resistors of a type.
    Device("rsil", "RES res_typ", "a 0 0 rsil w=0.5u l=5u", "I", 0.1, 1.15437e-3, known=xyce_resistor(1.17061e-3, 0.2502)),
    Device("rppd", "RES res_typ", "a 0 0 rppd w=0.5u l=5u b=0", "I", 0.1, 3.69117e-5, known=xyce_resistor(3.72014e-5, 0.2504)),
    Device("rhigh", "RES res_typ", "a 0 0 rhigh w=0.5u l=5u b=0", "I", 0.1, 6.62137e-6, known=xyce_resistor(5.90818e-6, 0.2531)),
    # The same defect on purpose: a narrow rsil after a wide one, and a wide one after a narrow one. Their order must not matter.
    Device("rsil_after_wide", "RES res_typ", "a 0 0 rsil w=0.5u l=5u", "I", 0.1, 1.15437e-3, before="g 0 0 rsil w=5u l=5u", known=xyce_resistor(1.44455e-3, 0.2502, FIRST_WIDTH)),
    Device("rsil_after_narrow", "RES res_typ", "a 0 0 rsil w=5u l=5u", "I", 0.1, 1.13817e-2, before="g 0 0 rsil w=0.5u l=5u", known=xyce_resistor(4.00178e-3, 0.2506, FIRST_WIDTH)),
    Device("pnpMPA", "PNP", "0 0 a pnpMPA a=2p p=6u", "I", 0.7, 2.40068e-7),
    Device("dantenna", "DIO dio_tt", "0 a dantenna w=1u l=1u", "C", 1.0, 8.00780e-16, known=xyce_antenna(8.28880e-16), vacask_m=False),
    Device("dpantenna", "DIO dio_tt", "a 0 dpantenna w=1u l=1u", "C", -1.0, 7.48617e-16, known=xyce_antenna(7.40917e-16), vacask_m=False),
    # Capacitors
    Device("moscap_n", "MOSCAP moscap_tt, MOSlv mos_tt", "a 0 sg13_moscap_n w=10u l=10u", "C", 1.2, 1.26717e-12),
    Device("moscap_p", "MOSCAP moscap_tt, MOSlv mos_tt", "a 0 sg13_moscap_p w=10u l=10u", "C", -1.2, 1.22201e-12),
    Device("svaricap", "MOShv mos_tt", "a 0 a 0 sg13_hv_svaricap w=3.74u l=0.3u Nx=1", "C", 1.0, 1.24142e-14,
           known={"ngspice": Known(ISSUE + "100 finding 5", multiplier=0.2501), **no_xyce_model("sg13_hv_svaricap")}, vacask_m=False),
    Device("cap_cmomi", "CAP cap_typ", "a 0 cap_cmomi w=5u l=5u mmin=1 mmax=4", "C", 0.0, 2.11123e-14, known=no_xyce_model("cap_cmomi")),
    # One metal layer. The model gives it the capacitance of two layers, and the right value is open.
    Device("cap_cmomi_one_layer", "CAP cap_typ", "a 0 cap_cmomi w=5u l=5u mmin=1 mmax=1", "C", 0.0, None,
           known={**{simulator: Known(ISSUE + "100 finding 9", 1.10197e-14) for simulator in ("ngspice", "vacask")}, **no_xyce_model("cap_cmomi")}),
    Device("cap_cmomf", "CAP cap_typ", "a 0 cap_cmomf w=5u l=5u mmin=1 mmax=4", "C", 0.0, 3.21750e-14, known=no_xyce_model("cap_cmomf")),
]

SG13G2_DEVICES = [
    Device("cap_cmim", "CAP cap_typ", "a 0 cap_cmim w=7u l=7u", "C", 0.0, 7.46200e-14),
    Device("npn13G2", "HBT hbt_typ", "a g 0 0 npn13G2 Nx=1", "I", 1.2, 5.92157e-4, gate=0.85, known=hbt_multiplier()),
    Device("npn13G2l", "HBT hbt_typ", "a g 0 0 npn13G2l Nx=1 El=1.0", "I", 1.2, 6.64336e-4, gate=0.85, known=hbt_multiplier()),
    Device("npn13G2v", "HBT hbt_typ", "a g 0 0 npn13G2v Nx=1 El=1.0", "I", 1.2, 6.88598e-4, gate=0.85, known=hbt_multiplier()),
]

PDK_ROOT = os.environ["PDK_ROOT"]
PDK = os.environ["PDK"]


def corners(device):
    """The corner files of a device and their sections."""
    # pnpMPA is the only device with its model in another corner file in each PDK
    libs = device.libs.replace("PNP", "HBT hbt_typ" if PDK == "ihp-sg13g2" else "PNP typ")
    return [lib.split() for lib in libs.split(", ")]


def netlist(device, simulator):
    """Three circuits with a source each: one device, one with m=4, and four in parallel."""
    lines = [f"* {device.name}"]
    for corner, section in corners(device):
        lines.append(f".lib {PDK_ROOT}/{PDK}/libs.tech/{simulator}/models/corner{corner}.lib {section}")
    lines.append(f"Vg g 0 {device.gate}")
    if device.before:
        lines.append(f"Xbefore {device.before}")
    for node, suffix, count in (("one", "", 1), ("mult", " m=4", 1), ("four", "", 4)):
        instance = " ".join(node if word == "a" else word for word in device.instance.split())
        lines.append(f"V{node} {node} 0 dc {device.bias} ac 1")
        lines += [f"X{node}{i} {instance}{suffix}" for i in range(count)]
    dc = device.kind == "I"
    if simulator == "ngspice":
        lines += [".control", "set num_threads=1", "set numdgt=8", "op" if dc else f"ac lin 1 {FREQUENCY} {FREQUENCY}"]
        for node in ("one", "mult", "four"):
            lines.append(f"let current = {'i' if dc else 'imag(i'}(v{node}){'' if dc else ')'}")
            lines.append("print current")
        lines += ["quit", ".endc"]
    elif dc:
        lines += [".options device temp=27", f".dc Vg {device.gate} {device.gate} 1", ".print dc format=csv I(Vone) I(Vmult) I(Vfour)"]
    else:
        lines += [".options device temp=27", f".ac lin 1 {FREQUENCY} {FREQUENCY}", ".print ac format=csv II(Vone) II(Vmult) II(Vfour)"]
    return "\n".join(lines + [".end", ""])


def vacask_instance(name, text):
    """An instance line of ngspice in the syntax of VACASK, where the converted models have their parameters in lower case."""
    # VACASK cannot set a parameter whose default depends on another one (El=le*1e6), so the emitter length goes in as le.
    words = text.replace("El=1.0", "le=1u").split()
    nodes = [word for word in words if "=" not in word]
    parameters = [word.lower() for word in words if "=" in word]
    return " ".join([name, f"({' '.join(nodes[:-1])})", nodes[-1], *parameters])


def vacask_netlist(device):
    """The circuits of netlist() for VACASK, without the one with m=4 if the model has no m."""
    common = "sg13g2" if PDK == "ihp-sg13g2" else "sg13cmos5l"
    lines = [device.name, f'include "{common}_vacask_common.lib"']
    lines += [f'include "corner{corner}.lib" section={section}' for corner, section in corners(device)]
    lines += ["model vsrc vsource", f"vg (g 0) vsrc dc={device.gate}"]
    if device.before:
        lines.append(vacask_instance("xbefore", device.before))
    for node, suffix, count in (("one", "", 1), ("mult", " m=4", 1), ("four", "", 4)):
        if suffix and not device.vacask_m:
            continue
        instance = " ".join(node if word == "a" else word for word in device.instance.split())
        lines.append(f"v{node} ({node} 0) vsrc dc={device.bias} mag=1")
        lines += [vacask_instance(f"x{node}{i}", instance + suffix) for i in range(count)]
    analysis = "op" if device.kind == "I" else f'ac from={FREQUENCY} to={FREQUENCY} mode="lin" points=1'
    return "\n".join(lines + ["control", f"  analysis {device.name}_vacask {analysis}", "endc", ""])


class SimulationError(Exception):
    """The simulation gave no result."""


def simulate(device, simulator):
    """The values of one device, of m=4 (None if VACASK has no m for it) and of four devices."""
    base = f"{device.name}.{simulator}"
    deck = f"{base}.{'sim' if simulator == 'vacask' else 'spice'}"
    # VACASK names the result after the analysis
    result = f"{device.name}_vacask.raw" if simulator == "vacask" else f"{deck}.{'csv' if device.kind == 'I' else 'FD.csv'}"
    # A result of an earlier run with the same RAND must not count for this one.
    if os.path.exists(result):
        os.remove(result)
    with open(deck, "w") as f:
        f.write(vacask_netlist(device) if simulator == "vacask" else netlist(device, simulator))
    if simulator == "ngspice":
        command = ["ngspice", "-b", deck]
    elif simulator == "vacask":
        command = ["vacask", "--extra-tomlfile", f"{PDK_ROOT}/{PDK}/libs.tech/vacask/.vacaskrc.toml", deck]
    else:
        # CMOS5L has no Xyce plugins of its own. Two -plugin options do not work, Xyce loads only the last one.
        plugins = [f"{PDK_ROOT}/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_{name}.so" for name in ("PSP103_VA", "r3_cmc")]
        command = ["xyce", "-plugin", ",".join(plugins), deck]
    try:
        run = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300)
    except subprocess.TimeoutExpired:
        raise SimulationError("timeout") from None
    output = run.stdout
    with open(f"{base}.log", "w") as f:
        f.write(output)
    # A missing model is named only if Xyce found no other error.
    missing = [line.split()[1].lower() for line in output.splitlines() if line.startswith(" Subcircuit ") and "has not been defined" in line]
    if run.returncode and len(set(missing)) == 1 and output.count("Netlist error") == len(missing):
        raise SimulationError(f"no subcircuit {missing[0]}")
    if run.returncode and "Could not find include file" in output:
        raise SimulationError(f"no file {output.split('Could not find include file')[1].split()[0].split('/')[-1]}")
    if run.returncode:
        raise SimulationError(f"exit code {run.returncode}")
    # ngspice goes on with its own copy of a model when the library of the PDK does not load
    if "couldn't be loaded" in output:
        raise SimulationError("a compiled model of the PDK does not load")
    try:
        if simulator == "ngspice":
            currents = [float(line.split("=")[1]) for line in output.splitlines() if line.startswith("current = ")]
        elif simulator == "vacask":
            plot = rawread(result).get()
            currents = [plot[f"v{node}:flow(br)"][0] for node in ("one", "mult", "four") if node != "mult" or device.vacask_m]
            currents = [float(x.real if device.kind == "I" else x.imag) for x in currents]
        else:
            with open(result) as f:
                currents = [float(x) for x in f.read().splitlines()[1].split(",")[-3:]]
    except (OSError, IndexError, KeyError, ValueError):
        raise SimulationError("no result") from None
    count = 3 if simulator != "vacask" or device.vacask_m else 2
    if len(currents) != count or not all(math.isfinite(x) and x != 0 for x in currents):
        raise SimulationError(f"unusable result {currents}")
    # The sources measure the current that flows out of the circuit.
    scale = -1.0 if device.kind == "I" else -1.0 / (2 * 3.141592653589793 * FREQUENCY)
    values = [scale * current for current in currents]
    return values if count == 3 else [values[0], None, values[1]]


def close(value, target, limit):
    return abs(value / target - 1) < limit


def check(device, simulator):
    """Returns (ok, message)."""
    known = device.known.get(simulator)
    try:
        value, mult, four = simulate(device, simulator)
    except SimulationError as error:
        if known and str(error) in known.missing:
            return True, f"{error}, {known.link}"
        return False, f"{error}, see {device.name}.{simulator}.log"
    if known and known.missing:
        return False, f"simulates now, remove the known defect ({known.link})"

    unit = "A" if device.kind == "I" else "F"
    message = f"{value:.5e} {unit}"
    notes = []

    if known and known.value is not None:
        reference = f"reference {device.reference:.5e} {unit}" if device.reference else "no reference"
        if device.reference and close(value, device.reference, VALUE_LIMIT):
            return False, f"{message} is right now, remove the known value ({known.link})"
        if not close(value, known.value, VALUE_LIMIT):
            return False, f"{message}, known wrong value {known.value:.5e} {unit}, {reference} ({known.link})"
        notes.append(reference)
    elif not close(value, device.reference, VALUE_LIMIT):
        return False, f"{message}, reference {device.reference:.5e} {unit}"

    if mult is None:
        # Nothing to compare m=4 with, but four devices still have to be four times one.
        if not close(four, 4 * value, MULTIPLIER_LIMIT):
            return False, f"{message}, four devices give {four / value:.4f} times the value of one"
        return True, ", ".join([message, *notes, "no m in VACASK", *([known.link] if known else [])])

    ratio = mult / four
    factor = f"m=4 gives {ratio:.4f} times the value of four devices"
    if known and known.multiplier is not None:
        if close(ratio, 1, MULTIPLIER_LIMIT):
            return False, f"m=4 is right now, remove the known multiplier ({known.link})"
        if not close(ratio, known.multiplier, MULTIPLIER_LIMIT):
            return False, f"{message}, {factor}, known is {known.multiplier:.4f} ({known.link})"
        notes.append(factor)
    elif not close(ratio, 1, MULTIPLIER_LIMIT):
        return False, f"{message}, {factor}"

    return True, ", ".join([message, *notes, *([known.link] if known else [])])


def main():
    devices = DEVICES + (SG13G2_DEVICES if PDK == "ihp-sg13g2" else [])
    jobs = [(device, simulator) for device in devices for simulator in ("ngspice", "xyce", "vacask")]
    failed = 0
    with ThreadPoolExecutor(min(4, os.cpu_count() or 1)) as pool:
        for (device, simulator), (ok, message) in zip(jobs, pool.map(lambda job: check(*job), jobs)):
            known = ok and simulator in device.known
            if not ok or os.environ.get("DEBUG") == "1":
                print(f"[{'ERROR' if not ok else 'WARNING' if known else 'INFO'}] {PDK} {simulator} {device.name}: {message}")
            failed += not ok
    return 1 if failed else 0


sys.exit(main())
