# USB/UART ground station

Data path: INA229 -> isolated SPI -> FPGA -> UART TX -> USB bridge -> computer.
The local top level now connects `voltage_telemetry.vhd` and `uart_tx.vhd`.
Use a 100 MHz FPGA clock for the default timing: 115200 baud, 8 data bits,
no parity, 1 stop bit, no flow control. Telemetry reports at 100 Hz.
It sends the latest reading, not every ADC conversion. No commands travel
back to the FPGA, and telemetry does not alter converter control.

## Run on your computer

From the project directory:

```sh
python3 -m venv .venv
# macOS/Linux:
source .venv/bin/activate
# Windows PowerShell instead: .venv\Scripts\Activate.ps1
python -m pip install -r ground_station/requirements.txt
python ground_station/monitor.py --list-ports
python ground_station/monitor.py --port /dev/cu.usbserial-EXAMPLE --csv voltage.csv
# Windows example: python ground_station/monitor.py --port COM5 --csv voltage.csv
```

Replace the example port with a device returned by `--list-ports`. CSV files
must be new filenames. Ctrl+C stops logging. Timestamps are UTC computer
receipt times, not FPGA measurement times. A fault or missing fresh sample
marks the displayed voltage as invalid/stale; the retained numeric value is
logged alongside its status. No valid packet for one second produces a link
timeout warning. Connect the board with a data-capable USB cable and program
it with the integrated design before expecting readings.

## Board hookup

Digilent documents a USB-UART bridge at J10 in the
[Arty S7 reference manual](https://digilent.com/reference/_media/reference/programmable-logic/arty-s7/arty-s7_rm.pdf).
For **Arty S7-50 Rev. E**, its
[official master XDC](https://github.com/Digilent/digilent-xdc/blob/master/Arty-S7-50-Master.xdc)
maps the bridge's receive signal `uart_rxd_out` to FPGA pin R12. The FPGA
output `uart_txd` should connect to that net:

```tcl
set_property -dict { PACKAGE_PIN R12 IOSTANDARD LVCMOS33 } [get_ports { uart_txd }]
```

Confirm your board model/revision before using this constraint. The opposite
bridge direction is V12 and is unused here. This is only the UART constraint;
the project still needs the correct clock, sensor, control, and other I/O
constraints plus Vivado timing checks. Do not connect FPGA pins directly to
USB D+/D-; the board's bridge performs that conversion.

## Packet format

Example: `V1,3C000,5,12` followed by LF.

- `V1`: protocol version.
- Five uppercase hexadecimal digits: 20-bit raw voltage code.
- One hexadecimal status digit: bit 0 ready, bit 1 sensor fault, bit 2 a new
  sample arrived since the previous telemetry snapshot.
- Two hexadecimal digits: XOR of the first ten ASCII bytes, before the final
  comma. This catches some transmission errors; it is not a CRC or a safety check.

For the example, raw code 0x3C000 = 245760 = 48 V. A packet is captured as a
whole before transmission, so a new sensor sample cannot mix fields mid-frame.
Freshness is cleared at snapshot time. Startup, stale, and fault packets still
transmit when no new ADC results arrive. There is no retransmission, sequence
number, or guarantee that every sample/packet reaches the computer.

## Verification

`sh tests/run.sh` runs sensor regressions, UART waveform decoding, telemetry
snapshot/status/reset checks, Python decoder tests, and GHDL synthesis.
The telemetry simulation accelerates baud/report timing. Physical serial-port
operation and board timing have not been tested.
