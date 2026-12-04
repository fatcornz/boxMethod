library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_top is
    generic (DEADTIME_CLKS : positive := 1);
end entity;

architecture sim of tb_top is
    constant CLOCK_PERIOD : time := 10 ns;
    type half_period_table is array (natural range <>) of positive;
    constant HALF_PERIODS : half_period_table := (500, 250, 200, 100);
    signal clk : std_logic := '0';
    signal reset : std_logic := '1';
    signal enable_request, fault_in, clear_fault : std_logic := '0';
    signal frequency_sel : std_logic_vector(1 downto 0) := "00";
    signal gate_high, gate_low, fault_latched : std_logic;
    signal sensor_ready, sensor_fault, voltage_valid : std_logic;
begin
    clk <= not clk after CLOCK_PERIOD / 2;
    dut : entity work.top
        generic map (DEADTIME_CLKS => DEADTIME_CLKS)
        port map (
            clk_100mhz => clk, reset => reset,
            enable_request => enable_request, frequency_sel => frequency_sel,
            fault_in => fault_in, clear_fault => clear_fault,
            gate_high_cmd => gate_high, gate_low_cmd => gate_low,
            fault_latched => fault_latched,
            ina229_miso => '0', ina229_mosi => open,
            ina229_sclk => open, ina229_cs_n => open,
            sensor_ready => sensor_ready, sensor_fault => sensor_fault,
            measured_vbus_code => open, measured_vbus_valid => voltage_valid,
            uart_txd => open
        );

    assert not (gate_high = '1' and gate_low = '1')
        report "Top-level gate commands overlap" severity failure;

    stimulus : process
        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        procedure check_off(scenario : string) is
        begin
            assert gate_high = '0' and gate_low = '0'
                report scenario & ": both gate commands should be low" severity failure;
        end procedure;

        procedure check_switching(half_clocks : positive; scenario : string) is
            constant HALF_TIME : time := half_clocks * CLOCK_PERIOD;
            constant BLANK_TIME : time := DEADTIME_CLKS * CLOCK_PERIOD;
            variable start_edge : time;
        begin
            wait until rising_edge(gate_high);
            start_edge := now;
            wait until falling_edge(gate_high);
            assert now - start_edge = HALF_TIME - BLANK_TIME
                report scenario & ": unexpected high pulse width" severity failure;
            wait until rising_edge(gate_low);
            assert now - start_edge = HALF_TIME
                report scenario & ": incorrect high-to-low timing" severity failure;
            wait until falling_edge(gate_low);
            assert now - start_edge = 2 * HALF_TIME - BLANK_TIME
                report scenario & ": unexpected low pulse width" severity failure;
            wait until rising_edge(gate_high);
            assert now - start_edge = 2 * HALF_TIME
                report scenario & ": incorrect switching period" severity failure;
        end procedure;
    begin
        tick;
        check_off("reset");
        assert fault_latched = '0' and sensor_ready = '0' severity failure;
        wait until falling_edge(clk);
        reset <= '0';

        for setting in HALF_PERIODS'range loop
            wait until falling_edge(clk);
            enable_request <= '0';
            frequency_sel <= std_logic_vector(to_unsigned(setting, frequency_sel'length));
            wait for 1 ns;
            check_off("disable before next clock");
            tick;
            tick; -- Allow the stub's new command to reach the parked generator.
            check_off("disabled while selecting frequency");
            wait until falling_edge(clk);
            enable_request <= '1';
            check_switching(HALF_PERIODS(setting), "frequency setting " & integer'image(setting));
        end loop;

        wait until falling_edge(clk);
        assert gate_high = '1' report "Fault must be injected during an active pulse" severity failure;
        fault_in <= '1';
        wait for 1 ns;
        check_off("external fault masks gates before next clock");
        for cycle in 1 to 3 loop
            tick;
        end loop;
        assert fault_latched = '1' report "External fault did not latch" severity failure;

        wait until falling_edge(clk);
        fault_in <= '0';
        clear_fault <= '1';
        for cycle in 1 to 4 loop
            tick;
            check_off("latched fault after release");
            assert fault_latched = '1' report "Clear succeeded while enabled" severity failure;
        end loop;
        wait until falling_edge(clk);
        enable_request <= '0';
        tick;
        assert fault_latched = '0' report "Clear failed while disabled" severity failure;
        check_off("successful clear while disabled");
        wait until falling_edge(clk);
        clear_fault <= '0';
        tick;
        check_off("clear alone does not restart switching");
        wait until falling_edge(clk);
        enable_request <= '1';
        check_switching(HALF_PERIODS(3), "fresh enable after clearing fault");

        -- The tied-low MISO models a missing sensor. Verify the current
        -- open-loop behavior at the integration boundary.
        wait until sensor_fault = '1';
        wait for 1 ns;
        assert sensor_ready = '0' and voltage_valid = '0' and fault_latched = '0'
            report "Missing sensor produced invalid status or latched a gate fault" severity failure;
        check_switching(HALF_PERIODS(3), "open-loop switching after sensor failure");

        wait until falling_edge(clk);
        reset <= '1';
        wait for 1 ns;
        check_off("reset masks gates before next clock");
        tick;
        assert sensor_fault = '0' and fault_latched = '0'
            report "Reset did not clear fault status" severity failure;
        report "PASS top-level switching and faults: " & integer'image(DEADTIME_CLKS) & " dead-time clocks";
        stop;
        wait;
    end process;

    watchdog : process
    begin
        wait for 2 ms;
        assert false report "Top-level bench timed out" severity failure;
    end process;
end architecture;
