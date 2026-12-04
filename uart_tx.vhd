library ieee;
use ieee.std_logic_1164.all;

-- UART 8N1, idle high, least-significant data bit first.
-- start is accepted while busy=0; data is latched for the entire byte.
entity uart_tx is
    generic (CLKS_PER_BIT : positive := 868); -- 115200 baud at 100 MHz
    port (clk, reset, start : in std_logic;
          data : in std_logic_vector(7 downto 0);
          tx, busy : out std_logic);
end;
architecture rtl of uart_tx is
    signal frame : std_logic_vector(9 downto 0) := (others => '1');
    signal active : std_logic := '0';
    signal tick : natural range 0 to CLKS_PER_BIT-1 := 0;
    signal bit_index : natural range 0 to 9 := 0;
begin
    busy <= active;
    tx <= frame(bit_index) when active='1' else '1';
    process(clk) begin
        if rising_edge(clk) then
            if reset='1' then
                active<='0'; tick<=0; bit_index<=0; frame<=(others=>'1');
            elsif active='0' then
                if start='1' then
                    frame <= '1' & data & '0';
                    active<='1'; tick<=0; bit_index<=0;
                end if;
            elsif tick=CLKS_PER_BIT-1 then
                tick<=0;
                if bit_index=9 then active<='0';
                else bit_index<=bit_index+1; end if;
            else tick<=tick+1;
            end if;
        end if;
    end process;
end;
