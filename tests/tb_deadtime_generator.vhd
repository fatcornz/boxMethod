library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

entity tb_deadtime_generator is
    generic (DEADTIME_CLKS : positive := 1);
end entity;

architecture sim of tb_deadtime_generator is
    signal clk : std_logic := '0';
    signal reset : std_logic := '1';
    signal enable, phase_cmd : std_logic := '0';
    signal high_cmd, low_cmd : std_logic;
begin
    clk <= not clk after 5 ns;
    dut : entity work.deadtime_generator
        generic map (DEADTIME_CLKS => DEADTIME_CLKS)
        port map (clk, reset, enable, phase_cmd, high_cmd, low_cmd);

    assert not (high_cmd = '1' and low_cmd = '1')
        report "Dead-time outputs overlap" severity failure;

    stimulus : process
        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        procedure check_outputs(high_expected, low_expected : std_logic;
                                scenario : string) is
        begin
            assert high_cmd = high_expected and low_cmd = low_expected
                report scenario & ": expected " & std_logic'image(high_expected)
                    & "/" & std_logic'image(low_expected) & ", got "
                    & std_logic'image(high_cmd) & "/" & std_logic'image(low_cmd)
                severity failure;
        end procedure;

        procedure check_transition(target_phase : std_logic; scenario : string) is
        begin
            for cycle in 1 to DEADTIME_CLKS loop
                tick;
                check_outputs('0', '0', scenario & " blanking cycle " & integer'image(cycle));
            end loop;
            tick;
            check_outputs(target_phase, not target_phase, scenario & " turn-on");
        end procedure;
    begin
        tick;
        check_outputs('0', '0', "reset");
        wait until falling_edge(clk);
        reset <= '0';
        enable <= '1';
        check_transition('0', "startup");

        wait until falling_edge(clk);
        phase_cmd <= '1';
        check_transition('1', "low to high");
        wait until falling_edge(clk);
        phase_cmd <= '0';
        check_transition('0', "high to low");

        wait until falling_edge(clk);
        phase_cmd <= '1';
        tick;
        check_outputs('0', '0', "before phase reversal");
        wait until falling_edge(clk);
        phase_cmd <= '0';
        check_transition('0', "phase reversal restarts blanking");

        wait until falling_edge(clk);
        enable <= '0';
        tick;
        check_outputs('0', '0', "disable while driving");
        wait until falling_edge(clk);
        phase_cmd <= '1';
        tick;
        check_outputs('0', '0', "phase change while disabled");
        wait until falling_edge(clk);
        enable <= '1';
        check_transition('1', "re-enable");

        wait until falling_edge(clk);
        phase_cmd <= '0';
        tick;
        check_outputs('0', '0', "before reset during blanking");
        wait until falling_edge(clk);
        reset <= '1';
        for cycle in 1 to DEADTIME_CLKS + 1 loop
            tick;
            check_outputs('0', '0', "reset during blanking");
        end loop;
        wait until falling_edge(clk);
        reset <= '0';
        check_transition('0', "reset recovery");
        report "PASS dead time: " & integer'image(DEADTIME_CLKS) & " clocks";
        stop;
        wait;
    end process;

    watchdog : process
    begin
        wait for 10 us;
        assert false report "Dead-time bench timed out" severity failure;
    end process;
end architecture;
