library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Periodic latest-value telemetry; acquisition is never blocked by UART.
-- Packet: V1,CCCCC,S,XX\n (hex voltage code, status, XOR checksum).
-- status bits: 0=ready, 1=fault, 2=new sample since previous snapshot.
entity voltage_telemetry is
    generic (CLKS_PER_BIT : positive := 868;
             REPORT_CLKS : positive := 1000000); -- 100 reports/s at 100 MHz
    port (clk, reset : in std_logic;
          vbus_code : in unsigned(19 downto 0);
          vbus_valid, sensor_ready, sensor_fault : in std_logic;
          uart_txd : out std_logic);
end;
architecture rtl of voltage_telemetry is
    subtype byte_t is std_logic_vector(7 downto 0);
    type packet_t is array(0 to 13) of byte_t;
    type state_t is (IDLE, SEND_BYTE, WAIT_BUSY, WAIT_IDLE);
    signal state : state_t := IDLE;
    signal packet : packet_t := (others=>(others=>'0'));
    signal latest : unsigned(19 downto 0) := (others=>'0');
    signal fresh : std_logic := '0';
    signal start, busy : std_logic := '0';
    signal data : byte_t;
    signal index : natural range 0 to 13 := 0;
    signal period : natural range 0 to REPORT_CLKS-1 := 0;
    function hex(n : unsigned(3 downto 0)) return byte_t is
        variable v : natural := to_integer(n);
    begin
        if v<10 then return std_logic_vector(to_unsigned(48+v,8));
        else return std_logic_vector(to_unsigned(65+v-10,8)); end if;
    end;
    function encode(code : unsigned(19 downto 0); status : unsigned(3 downto 0))
        return packet_t is
        variable p : packet_t;
        variable checksum : byte_t := x"00";
    begin
        p(0):=x"56"; p(1):=x"31"; p(2):=x"2C";
        for i in 0 to 4 loop p(3+i):=hex(code(19-i*4 downto 16-i*4)); end loop;
        p(8):=x"2C"; p(9):=hex(status); p(10):=x"2C";
        for i in 0 to 9 loop checksum:=checksum xor p(i); end loop;
        p(11):=hex(unsigned(checksum(7 downto 4)));
        p(12):=hex(unsigned(checksum(3 downto 0))); p(13):=x"0A";
        return p;
    end;
begin
    assert REPORT_CLKS > 140*CLKS_PER_BIT+100
        report "Report interval must exceed a complete UART packet" severity failure;
    data<=packet(index);
    u_uart : entity work.uart_tx generic map(CLKS_PER_BIT=>CLKS_PER_BIT)
        port map(clk,reset,start,data,uart_txd,busy);
    process(clk)
        variable snapshot : unsigned(19 downto 0);
        variable status : unsigned(3 downto 0);
    begin
        if rising_edge(clk) then
            start<='0';
            if reset='1' then
                state<=IDLE; latest<=(others=>'0'); fresh<='0';
                period<=0; index<=0; packet<=(others=>(others=>'0'));
            else
                if vbus_valid='1' then latest<=vbus_code; fresh<='1'; end if;
                if period=REPORT_CLKS-1 then
                    period<=0;
                    if state=IDLE then
                        snapshot:=latest;
                        status:='0' & fresh & sensor_fault & sensor_ready;
                        if vbus_valid='1' then snapshot:=vbus_code; status(2):='1'; end if;
                        packet<=encode(snapshot,status); fresh<='0';
                        index<=0; state<=SEND_BYTE;
                    end if;
                else period<=period+1; end if;
                case state is
                    when IDLE => null;
                    when SEND_BYTE => start<='1'; state<=WAIT_BUSY;
                    when WAIT_BUSY => if busy='1' then state<=WAIT_IDLE; end if;
                    when WAIT_IDLE =>
                        if busy='0' then
                            if index=13 then state<=IDLE;
                            else index<=index+1; state<=SEND_BYTE; end if;
                        end if;
                end case;
            end if;
        end if;
    end process;
end;
