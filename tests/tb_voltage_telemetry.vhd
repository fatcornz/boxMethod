library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
entity tb_voltage_telemetry is end;
architecture sim of tb_voltage_telemetry is
 signal clk : std_logic := '0';
 signal reset : std_logic := '1';
 signal code : unsigned(19 downto 0) := to_unsigned(245760,20);
 signal valid, ready, fault : std_logic := '0';
 signal tx : std_logic;
 signal packets : natural := 0;
begin
 clk<=not clk after 5 ns;
 dut : entity work.voltage_telemetry
 generic map(CLKS_PER_BIT=>8,REPORT_CLKS=>2000)
 port map(clk,reset,code,valid,ready,fault,tx);
 receiver : process
   variable b : std_logic_vector(7 downto 0);
   variable line : string(1 to 14);
   variable expected : string(1 to 14);
 begin
   for p in 0 to 4 loop
     for c in 1 to 14 loop
       wait until falling_edge(tx);
       wait for 40 ns;
       assert tx='0' report "Bad start bit" severity failure;
       for i in 0 to 7 loop wait for 80 ns; b(i):=tx; end loop;
       wait for 80 ns;
       assert tx='1' report "Bad stop bit" severity failure;
       line(c):=character'val(to_integer(unsigned(b)));
     end loop;
     case p is
       when 0 => expected:="V1,3C000,5,12" & character'val(10);
       when 1 => expected:="V1,3E800,5,1C" & character'val(10);
       when 2 => expected:="V1,3E800,1,18" & character'val(10);
       when 3 => expected:="V1,3E800,2,1B" & character'val(10);
       when others => expected:="V1,00000,0,67" & character'val(10);
     end case;
     assert line=expected report "Unexpected packet: " & line severity failure;
     packets<=packets+1;
   end loop;
   report "PASS UART framing, immutable snapshot, latest sample, stale/fault heartbeat, reset";
   stop; wait;
 end process;
 stimulus : process begin
   wait for 100 ns; wait until falling_edge(clk); reset<='0';
   ready<='1'; valid<='1'; wait for 10 ns; valid<='0';
   -- Update during transmission: first packet must remain at 48 V.
   wait for 21 us;
   code<=to_unsigned(256000,20); valid<='1'; wait for 10 ns; valid<='0';
   wait until packets=3; ready<='0'; fault<='1';
   wait until packets=4;
   wait for 1 us; reset<='1'; ready<='0'; fault<='0';
   wait for 100 ns; reset<='0';
   wait;
 end process;
 watchdog : process begin wait for 200 us; assert false report "Timeout" severity failure; end process;
end;
