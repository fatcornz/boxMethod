library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

entity tb_fault_controller is end entity;

architecture sim of tb_fault_controller is
    signal clk : std_logic := '0';
    signal reset : std_logic := '1';
    signal run_enable, fault_in, clear_fault : std_logic := '0';
    signal fault_latched, inhibit : std_logic;
begin
    clk <= not clk after 5 ns;
    dut : entity work.fault_controller
        port map (clk, reset, run_enable, fault_in, clear_fault, fault_latched, inhibit);

    stimulus : process
        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        procedure check_fault(latched, inhibited : std_logic; scenario : string) is
        begin
            assert fault_latched = latched and inhibit = inhibited
                report scenario & ": expected latch/inhibit "
                    & std_logic'image(latched) & "/" & std_logic'image(inhibited)
                    & ", got " & std_logic'image(fault_latched) & "/" & std_logic'image(inhibit)
                severity failure;
        end procedure;
    begin
        tick;
        check_fault('0', '0', "reset");
        wait until falling_edge(clk);
        reset <= '0';
        run_enable <= '1';
        fault_in <= '1';
        wait for 1 ns;
        check_fault('0', '1', "between-edge pulse asserts inhibit immediately");
        fault_in <= '0';
        wait for 1 ns;
        check_fault('0', '0', "between-edge pulse releases inhibit immediately");
        for cycle in 1 to 3 loop
            tick;
            check_fault('0', '0', "unsampled pulse leaves latch clear");
        end loop;

        wait until falling_edge(clk);
        fault_in <= '1';
        wait for 1 ns;
        check_fault('0', '1', "sustained fault immediately inhibits");
        for cycle in 1 to 2 loop
            tick;
            check_fault('0', '1', "fault propagates through synchronizer");
        end loop;
        tick;
        check_fault('1', '1', "fault latched on third sampling edge");

        wait until falling_edge(clk);
        run_enable <= '0';
        clear_fault <= '1';
        tick;
        check_fault('1', '1', "clear rejected during active fault");

        wait until falling_edge(clk);
        run_enable <= '1';
        fault_in <= '0';
        for cycle in 1 to 3 loop
            tick;
            check_fault('1', '1', "clear rejected while enabled after fault release");
        end loop;
        wait until falling_edge(clk);
        run_enable <= '0';
        tick;
        check_fault('0', '0', "clear accepted while disabled and fault released");

        wait until falling_edge(clk);
        clear_fault <= '0';
        fault_in <= '1';
        for cycle in 1 to 3 loop
            tick;
        end loop;
        check_fault('1', '1', "second fault latched");
        wait until falling_edge(clk);
        reset <= '1';
        tick;
        check_fault('0', '1', "reset clears latch while active input still inhibits");
        wait until falling_edge(clk);
        fault_in <= '0';
        reset <= '0';
        tick;
        check_fault('0', '0', "reset recovery");
        report "PASS fault controller";
        stop;
        wait;
    end process;

    watchdog : process
    begin
        wait for 10 us;
        assert false report "Fault bench timed out" severity failure;
    end process;
end architecture;
