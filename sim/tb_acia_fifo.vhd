library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_acia_fifo is end;
architecture t of tb_acia_fifo is
  signal clk:std_logic:='0'; signal rst:std_logic:='1';
  signal cs,rs,rw:std_logic:='0'; signal din,dout,ed:std_logic_vector(7 downto 0):=(others=>'0');
  signal rxd:std_logic:='1'; signal ev,ea:std_logic:='0'; signal done:boolean:=false; signal kick:boolean:=false;
  constant BT:natural:=10;
begin
  clk<= not clk after 5 ns when not done;
  u: entity work.acia6850 generic map(CLK_HZ=>1_000_000,BAUD=>100_000)
     port map(clk,rst,cs,rs,rw,din,dout,open,open,rxd,ev,ed,ea,open,open);
  process begin
    wait until kick; ed<=x"7A"; ev<='1';
    wait until rising_edge(clk) and ea='1'; ev<='0'; wait;
  end process;
  process
    procedure tick(n:natural) is begin for i in 1 to n loop wait until rising_edge(clk); end loop; end;
    procedure sendb(b:natural) is variable v:std_logic_vector(7 downto 0); begin
      v:=std_logic_vector(to_unsigned(b,8));
      rxd<='0'; tick(BT); for i in 0 to 7 loop rxd<=v(i); tick(BT); end loop; rxd<='1'; tick(BT); end;
    procedure rd(r:std_logic; variable o:out std_logic_vector(7 downto 0)) is begin
      rs<=r; rw<='1'; wait until falling_edge(clk); o:=dout; cs<='1'; wait until rising_edge(clk); wait for 1 ns; cs<='0'; tick(2); end;
    variable s,d:std_logic_vector(7 downto 0); variable got:natural:=0; variable err:natural:=0;
  begin
    tick(3); rst<='0'; tick(2);
    rs<='0'; rw<='0'; din<=x"15"; cs<='1'; wait until rising_edge(clk); wait for 1 ns; cs<='0'; tick(3);
    -- 20 bytes arrive, nobody reads
    for i in 1 to 20 loop sendb(i); end loop; tick(30);
    rd('0',s); report "status after 20 unread: " & to_hstring(s);
    if s(5)/='1' then report "expected OVRN" severity error; err:=err+1; end if;
    loop
      rd('0',s); exit when s(0)='0';
      rd('1',d); got:=got+1;
      if to_integer(unsigned(d))/=got then report "wrong byte "&integer'image(to_integer(unsigned(d))) severity error; err:=err+1; end if;
    end loop;
    report "bytes read back in order: " & integer'image(got);
    if got/=17 then err:=err+1; end if;
    rd('0',s); if s(5)/='0' then report "OVRN not cleared" severity error; err:=err+1; end if;
    -- serial interleaved with reads, plus keyboard when fifo empty
    for i in 1 to 3 loop sendb(16#40#+i); end loop; tick(20);
    kick<=true;
    got:=0;
    loop rd('0',s); exit when s(0)='0'; rd('1',d);  report "got " & to_hstring(d); got:=got+1; end loop;
    if got/=4 then err:=err+1; end if;
    if err=0 then report "ALL PASS"; else report "FAILURES: "&integer'image(err) severity error; end if;
    done<=true; wait;
  end process;
end;
