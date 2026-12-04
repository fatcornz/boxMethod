"""Run an NVC test bench or inspect its value change dump."""

import argparse
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

from vcdvcd import VCDVCD


BENCHES = (
    "tb_deadtime_generator", "tb_fault_controller", "tb_frequency_generator",
    "tb_top", "tb_ina229_interface", "tb_voltage_telemetry",
)
RTL_SOURCES = (
    "spi_master.vhd", "ina229_interface.vhd", "uart_tx.vhd", "voltage_telemetry.vhd",
    "controller_stub.vhd", "frequency_generator.vhd", "deadtime_generator.vhd",
    "fault_controller.vhd", "top.vhd",
)


def simulate(args):
    nvc = shutil.which(args.nvc)
    if not nvc:
        raise ValueError(f"NVC executable not found: {args.nvc}")
    project = args.project.resolve()
    sources = [project / source for source in RTL_SOURCES]
    sources.append(project / "tests" / f"{args.bench}.vhd")
    for source in sources:
        if not source.is_file():
            raise ValueError(f"Missing source {source}. Run from boxMethod or pass --project.")
    for generic in args.generic:
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*=.+", generic):
            raise ValueError(f"Expected NAME=VALUE for --generic, got {generic!r}")

    output = args.output.resolve()
    if output.exists():
        raise ValueError(f"Output already exists: {output}")
    if not output.parent.is_dir():
        raise ValueError(f"Output directory does not exist: {output.parent}")

    with tempfile.TemporaryDirectory(prefix="boxmethod-nvc-") as directory:
        trace = Path(directory) / "wave.vcd"
        command = [str(Path(nvc).resolve()), "--std=2008"]
        subprocess.run(command + ["-a", *sources], cwd=directory, check=True)
        generics = [f"-g{setting}" for setting in args.generic]
        subprocess.run(
            command + ["-e", *generics, args.bench, "-r", "--exit-severity=error",
                       "--format=vcd", f"--wave={trace}"],
            cwd=directory, check=True,
        )
        with trace.open("rb") as source, output.open("xb") as target:
            shutil.copyfileobj(source, target)
    print(f"Saved {output}")


def digital_signals(vcd):
    """Return scalar signals with digital values that can be plotted."""
    states = {"0", "1", "x", "z"}
    return [
        name for name in vcd.signals
        if int(vcd[name].size) == 1
        and vcd[name].tv
        and all(value.lower() in states for _, value in vcd[name].tv)
    ]


def select_signal(request, signals):
    if request in signals:
        return request
    matches = [name for name in signals if name.endswith("." + request)]
    if not matches:
        raise ValueError(f"No scalar digital signal named {request!r}. Use the signals command.")
    shallowest = min(name.count(".") for name in matches)
    preferred = [name for name in matches if name.count(".") == shallowest]
    if len(preferred) > 1:
        raise ValueError(f"Ambiguous signal {request!r}: {', '.join(preferred)}")
    return preferred[0]


def list_signals(args):
    vcd = VCDVCD(str(args.vcd))
    for name in digital_signals(vcd):
        print(name)


def plot(args):
    import matplotlib

    if args.output:
        matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    vcd = VCDVCD(str(args.vcd))
    available = digital_signals(vcd)
    selected = [select_signal(name, available) for name in args.signal]
    scale_ns = float(vcd.timescale["timescale"]) * 1e9
    if args.window and args.window[0] >= args.window[1]:
        raise ValueError("--window-ns requires START < END")

    figure, axes = plt.subplots(
        len(selected), 1, sharex=True, squeeze=False,
        figsize=(10, max(3, 1.4 * len(selected))), layout="constrained",
    )
    for axis, name in zip(axes[:, 0], selected):
        changes = vcd[name].tv
        times = [time * scale_ns for time, _ in changes]
        values = [int(value) if value in ("0", "1") else float("nan")
                  for _, value in changes]
        # VCD records changes, so extend the final value to the end of the run.
        times.append(vcd.endtime * scale_ns)
        values.append(values[-1])
        axis.step(times, values, where="post")
        axis.set_title(name, loc="left")
        axis.set(yticks=[0, 1], ylim=(-0.2, 1.2))
        axis.grid(axis="x", alpha=0.3)

    axes[-1, 0].set_xlabel("Time (ns)")
    if args.window:
        axes[-1, 0].set_xlim(*args.window)
    if args.output:
        if args.output.exists():
            raise ValueError(f"Output already exists: {args.output}")
        figure.savefig(args.output)
        print(f"Saved {args.output.resolve()}")
    else:
        plt.show()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest="command", required=True)

    sim = subcommands.add_parser("simulate", help="run an NVC bench and save a VCD")
    sim.add_argument("bench", choices=BENCHES)
    sim.add_argument("-g", "--generic", action="append", default=[], metavar="NAME=VALUE")
    sim.add_argument("--project", type=Path, default=Path.cwd(), help="boxMethod checkout path")
    sim.add_argument("--nvc", default="nvc", help="NVC executable name or path")
    sim.add_argument("-o", "--output", type=Path, required=True, metavar="FILE.vcd")
    sim.set_defaults(handler=simulate)

    signals = subcommands.add_parser("signals", help="list scalar digital signals in a VCD")
    signals.add_argument("vcd", type=Path)
    signals.set_defaults(handler=list_signals)

    view = subcommands.add_parser("plot", help="show digital waveforms or save an image")
    view.add_argument("vcd", type=Path)
    view.add_argument("--signal", action="append", required=True, help="signal name (repeatable)")
    view.add_argument("--window-ns", dest="window", type=float, nargs=2, metavar=("START", "END"))
    view.add_argument("-o", "--output", type=Path, help="image path such as waveform.png")
    view.set_defaults(handler=plot)

    args = parser.parse_args()
    try:
        args.handler(args)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"boxmethod-fpga: {error}\n")


if __name__ == "__main__":
    main()
