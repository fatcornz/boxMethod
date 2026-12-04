library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_frequency_generator is end entity;

architecture sim of tb_frequency_generator is
    signal clk : std_logic := '0';
    signal reset : std_logic := '1';
    signal enable : std_logic := '0';
    signal half_period : unsigned(15 downto 0) := to_unsigned(4, 16);
    signal phase_cmd : std_logic;
begin
    clk <= not clk after 5 ns;
    dut : entity work.frequency_generator
        port map (clk, reset, enable, half_period, phase_cmd);

    stimulus : process
        procedure check_tick(expected : std_logic; scenario : string) is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
            assert phase_cmd = expected
                report scenario & ": expected " & std_logic'image(expected)
                    & ", got " & std_logic'image(phase_cmd) severity failure;
        end procedure;

        -- Called immediately after a phase edge, or just before counting
        -- the first enabled clock for the initial low half-cycle.
        procedure check_half(current_phase : std_logic; clocks : positive;
                             scenario : string) is
        begin
            for cycle in 1 to clocks - 1 loop
                check_tick(current_phase, scenario & " before edge at clock " & integer'image(cycle));
            end loop;
            check_tick(not current_phase, scenario & " edge at clock " & integer'image(clocks));
        end procedure;
    begin
        check_tick('0', "reset");
        wait until falling_edge(clk);
        reset <= '0';
        enable <= '1';
        check_half('0', 4, "first low half");
        check_half('1', 4, "steady high half");
        check_half('0', 4, "steady low half");

        check_tick('1', "first clock after rising phase edge");
        wait until falling_edge(clk);
        half_period <= to_unsigned(7, 16);
        check_half('1', 3, "update preserves the remainder of the current high half");
        check_half('0', 4, "update preserves the following low half");
        check_half('1', 7, "new period applies at the low-to-high boundary");
        check_half('0', 7, "new low half matches the new high half");

        -- Disable while high, then exercise both below-minimum inputs.
        for requested in 0 to 1 loop
            wait until falling_edge(clk);
            enable <= '0';
            half_period <= to_unsigned(requested, 16);
            check_tick('0', "disable forces low");
            check_tick('0', "phase stays low while disabled");
            wait until falling_edge(clk);
            enable <= '1';
            check_half('0', 2, "clamped initial low half");
            check_half('1', 2, "clamped high half");
            check_half('0', 2, "clamped low half");
        end loop;

        wait until falling_edge(clk);
        reset <= '1';
        check_tick('0', "reset while high");
        wait until falling_edge(clk);
        reset <= '0';
        check_half('0', 2, "reset restarts the initial low half");
        report "PASS frequency generator";
        stop;
        wait;
    end process;

    watchdog : process
    begin
        wait for 10 us;
        assert false report "Frequency bench timed out" severity failure;
    end process;
end architecture;
