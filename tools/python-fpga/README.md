# boxMethod FPGA tools

Run the boxMethod VHDL test benches with NVC, save their VCD waveforms, and
inspect scalar digital signals with Python and Matplotlib.

From the repository root, use Python 3.10 or newer and install NVC separately
for simulation. Viewing an existing VCD only requires the Python package.

```sh
python3 -m venv .venv
source .venv/bin/activate
python -m pip install ./tools/python-fpga
```

## Run and view a simulation

```sh
boxmethod-fpga simulate tb_deadtime_generator -g DEADTIME_CLKS=5 -o dead-time.vcd
boxmethod-fpga signals dead-time.vcd
boxmethod-fpga plot dead-time.vcd --signal phase_cmd --signal low_cmd --signal high_cmd --window-ns 60 140
```

The low-side command falls at 75 ns, and the high-side command rises at
125 ns. Both are low during the 50 ns between those transitions.
Add `-o dead-time.png` to the plot command to save an image without opening a
window. The commands require a new output filename.

Run `boxmethod-fpga simulate --help` to list the available test benches. Use
`--project /path/to/boxMethod` from another folder or `--nvc /path/to/nvc` if
NVC is outside your PATH. The simulator exits on an assertion failure. Use
`NVC=nvc sh tests/run.sh` from the repository root for the full regression.
