#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
project_dir=$(pwd)
GHDL=${GHDL:-ghdl}
NVC=${NVC:-}
build_dir=$(mktemp -d "${TMPDIR:-/tmp}/boxmethod-test.XXXXXX")
trap 'rm -rf "$build_dir"' EXIT
cd "$build_dir"

analyze() {
  if [ -n "$NVC" ]; then
    "$NVC" --std=2008 -a "$@"
  else
    "$GHDL" -a --std=08 "$@"
  fi
}

simulate() {
  bench=$1
  shift
  if [ -n "$NVC" ]; then
    "$NVC" --std=2008 -e "$@" "$bench" -r --exit-severity=error
  else
    "$GHDL" --elab-run --std=08 "$bench" "$@" --assert-level=error
  fi
}

analyze "$project_dir/spi_master.vhd" "$project_dir/ina229_interface.vhd" \
  "$project_dir/uart_tx.vhd" "$project_dir/voltage_telemetry.vhd" \
  "$project_dir/controller_stub.vhd" "$project_dir/frequency_generator.vhd" \
  "$project_dir/deadtime_generator.vhd" "$project_dir/fault_controller.vhd" "$project_dir/top.vhd"
analyze "$project_dir/tests/tb_deadtime_generator.vhd" "$project_dir/tests/tb_fault_controller.vhd" \
  "$project_dir/tests/tb_frequency_generator.vhd" "$project_dir/tests/tb_top.vhd" \
  "$project_dir/tests/tb_ina229_interface.vhd" "$project_dir/tests/tb_voltage_telemetry.vhd"

for deadtime in 1 5; do
  simulate tb_deadtime_generator -gDEADTIME_CLKS="$deadtime"
  simulate tb_top -gDEADTIME_CLKS="$deadtime"
done
simulate tb_fault_controller
simulate tb_frequency_generator
for half_period in 5 50; do
  for scenario in 0 1 2 3 4 5; do
    simulate tb_ina229_interface -gSCENARIO="$scenario" -gHALF_PERIOD="$half_period"
  done
done
simulate tb_voltage_telemetry
if [ -z "$NVC" ]; then
  "$GHDL" --synth --std=08 ina229_interface > ina229_synth.vhd
  "$GHDL" --synth --std=08 top > top_synth.vhd
else
  printf '%s\n' 'NVC simulation complete. Synthesis checks require GHDL.'
fi
cd "$project_dir"
python3 -B -m unittest discover -s tests -p 'test_*.py'
