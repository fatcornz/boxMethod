"""Receive boxMethod voltage telemetry over USB serial; optionally log CSV."""
import argparse
import csv
from datetime import datetime, timezone
import re
import sys
import time

PACKET = re.compile(rb"V1,([0-9A-F]{5}),([0-7]),([0-9A-F]{2})\n")


def decode(line):
    match = PACKET.fullmatch(line)
    if not match:
        raise ValueError("invalid packet format")
    checksum = 0
    for byte in line[:10]:
        checksum ^= byte
    if checksum != int(match[3], 16):
        raise ValueError("checksum mismatch")
    code, status = int(match[1], 16), int(match[2], 16)
    if code > 435200:
        raise ValueError("voltage outside INA229 range")
    return dict(code=code, volts=code / 5120,
                ready=bool(status & 1), fault=bool(status & 2),
                fresh=bool(status & 4))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", help="COM port or /dev/cu.* device")
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--csv", help="new CSV output file (never overwrites)")
    parser.add_argument("--list-ports", action="store_true")
    args = parser.parse_args()
    try:
        import serial
        from serial.tools import list_ports
    except ImportError:
        parser.error("Install pyserial: python3 -m pip install pyserial")
    if args.list_ports:
        for port in list_ports.comports():
            print(f"{port.device}: {port.description}")
        return
    if not args.port:
        parser.error("--port is required unless using --list-ports")
    logfile = None
    try:
        if args.csv:
            logfile = open(args.csv, "x", newline="")
        writer = csv.writer(logfile) if logfile else None
        if writer:
            writer.writerow(["received_utc", "raw_code", "volts", "ready", "fault", "fresh"])
        with serial.Serial(args.port, args.baud, timeout=0.2, bytesize=8,
                           parity="N", stopbits=1, xonxoff=False, rtscts=False) as port:
            last_good = time.monotonic()
            warned = False
            pending = bytearray()
            discarding = False
            while True:
                chunk = port.read(max(1, min(port.in_waiting, 256)))
                for byte in chunk:
                    if discarding:
                        if byte == 10:
                            discarding = False
                        continue
                    pending.append(byte)
                    if len(pending) > 64:
                        pending.clear()
                        discarding = byte != 10
                        print("Discarding oversized frame", file=sys.stderr)
                        continue
                    if byte != 10:
                        continue
                    line = bytes(pending)
                    pending.clear()
                    try:
                        reading = decode(line)
                    except ValueError as error:
                        print(f"Dropped packet: {error}", file=sys.stderr)
                        continue
                    last_good = time.monotonic()
                    warned = False
                    timestamp = datetime.now(timezone.utc).isoformat()
                    healthy = reading['ready'] and not reading['fault'] and reading['fresh']
                    label = "OK" if healthy else "FAULT" if reading['fault'] else "STALE/NOT READY"
                    print(f"{timestamp} {reading['volts']:.4f} V [{label}]", flush=True)
                    if writer:
                        writer.writerow([timestamp, reading['code'], reading['volts'],
                                         int(reading['ready']), int(reading['fault']), int(reading['fresh'])])
                        logfile.flush()
                if time.monotonic() - last_good > 1 and not warned:
                    print("LINK TIMEOUT: no valid telemetry for 1 second", file=sys.stderr)
                    warned = True
    except KeyboardInterrupt:
        pass
    except (serial.SerialException, OSError) as error:
        parser.exit(1, f"Ground station error: {error}\n")
    finally:
        if logfile:
            logfile.close()


if __name__ == "__main__":
    main()
