-- Testbench for rtl/gfx_plot.vhd (the 10CL025 graphics plotter) with its
-- 16K RAM: clear, plot at the corners and off the screen, read a pixel,
-- palette and mode. Run: see run_c25.sh.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_gfx_plot is end;
architecture t of tb_gfx_plot is
  signal clk : std_logic := '0'; signal rst : std_logic := '1';
  signal wr : std_logic := '0'; signal a, ra : std_logic_vector(3 downto 0) := x"0";
  signal din, dout : std_logic_vector(7 downto 0) := x"00";
  signal m_addr : std_logic_vector(13 downto 0); signal m_we : std_logic; signal m_din, m_q : std_logic_vector(7 downto 0);
  signal gm : std_logic_vector(1 downto 0); signal gp : std_logic_vector(15 downto 0);
  signal vaddr : std_logic_vector(13 downto 0) := (others=>'0'); signal vq : std_logic_vector(7 downto 0);
  signal done : boolean := false;
begin
  clk <= not clk after 10 ns when not done;
  u : entity work.gfx_plot port map (clk, rst, wr, a, din, ra, dout, m_addr, m_we, m_din, m_q, gm, gp);
  r : entity work.tdpram generic map (ABITS=>14, INIT=>x"00") port map (clk, m_we, m_addr, m_din, m_q, vaddr, vq);
  process
    procedure w(reg : integer; v : integer) is begin
      wait until rising_edge(clk); a <= std_logic_vector(to_unsigned(reg,4)); din <= std_logic_vector(to_unsigned(v,8)); wr <= '1';
      wait until rising_edge(clk); wr <= '0';
      for i in 1 to 20 loop wait until rising_edge(clk); end loop;   -- a CPU cycle or so
    end;
    procedure rd(reg : integer; v : out integer) is begin ra <= std_logic_vector(to_unsigned(reg,4)); wait for 1 ns; v := to_integer(unsigned(dout)); end;
    procedure mem(ad : integer; v : out integer) is begin vaddr <= std_logic_vector(to_unsigned(ad,14)); wait until rising_edge(clk); wait until rising_edge(clk); v := to_integer(unsigned(vq)); end;
    variable v : integer;
    procedure plot(x, y, c : integer) is begin w(1, x mod 256); w(2, x / 256); w(3, y); w(4, c); w(5, 1); end;
  begin
    wait for 100 ns; rst <= '0';
    rd(15, v); assert v = 16#47# report "sig" severity failure;
    w(4, 2); w(5, 2);   -- clear to colour 2
    rd(5, v); report "busy right after clear: " & integer'image(v);
    for i in 1 to 17000 loop wait until rising_edge(clk); end loop;
    rd(5, v); assert v = 0 report "still busy" severity failure;
    mem(0, v); assert v = 16#AA# report "clear byte 0 " & integer'image(v) severity failure;
    mem(16383, v); assert v = 16#AA# report "clear last" severity failure;
    plot(0, 0, 3); mem(0, v); assert v = 16#EA# report "plot 0,0 -> " & integer'image(v) severity failure;
    plot(3, 0, 0); mem(0, v); assert v = 16#E8# report "plot 3,0 -> " & integer'image(v) severity failure;
    plot(319, 199, 1); mem(199*80+79, v); assert v = 16#A9# report "plot 319,199 -> " & integer'image(v) severity failure;
    plot(320, 0, 3); mem(80, v); assert v = 16#AA# report "off screen x touched" severity failure;
    plot(5, 200, 3); mem(0, v);
    w(1, 1); w(2, 0); w(3, 0); w(5, 3); rd(6, v); assert v = 2 report "read pixel 1,0 = " & integer'image(v) severity failure;
    w(1, 0); w(5, 3); rd(6, v); assert v = 3 report "read pixel 0,0 = " & integer'image(v) severity failure;
    mem(0, v); assert v = 16#E8# report "read changed it" severity failure;
    w(8, 5); rd(8, v); assert v = 5 and gp(3 downto 0) = "0101" report "pal" severity failure;
    w(0, 3); assert gm = "11" report "mode" severity failure;
    report "ALL PLOT TESTS PASSED"; done <= true; wait;
  end process;
end;
