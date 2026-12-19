-- The terminal's ANSI colours on the VGA screen: feeds text with colour
-- codes to terminal.vhd (COLOUR => true) and saves one frame of vdu_vga.vhd
-- as colour.ppm (640 x 480).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_colour is
end entity;

architecture sim of tb_colour is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal done : boolean := false;
  signal in_valid : std_logic := '0';
  signal in_data  : std_logic_vector(7 downto 0) := x"00";
  signal t_we : std_logic;
  signal t_addr, vdu_addr : std_logic_vector(11 downto 0);
  signal t_din, t_attr, vdu_q, attr_q : std_logic_vector(7 downto 0);
  signal t_top, t_row : unsigned(4 downto 0);
  signal t_col : unsigned(6 downto 0);
  signal hs, vs : std_logic;
  signal r, b : std_logic_vector(4 downto 0);
  signal g : std_logic_vector(5 downto 0);
begin
  clk <= not clk after 10 ns when not done;

  u_term : entity work.terminal
    generic map (COLOUR => true)
    port map (clk => clk, rst => rst, in_valid => in_valid, in_data => in_data,
              ram_we => t_we, ram_addr => t_addr, ram_din => t_din, ram_attr => t_attr,
              top_row => t_top, cur_row => t_row, cur_col => t_col,
              ntsc => '0', osi => '0', hold => '0');
  u_scr : entity work.tdpram
    generic map (ABITS => 12)
    port map (clk => clk, we_a => t_we, addr_a => t_addr, din_a => t_din, dout_a => open,
              addr_b => vdu_addr, dout_b => vdu_q);
  u_attr : entity work.tdpram
    generic map (ABITS => 12)
    port map (clk => clk, we_a => t_we, addr_a => t_addr, din_a => t_attr, dout_a => open,
              addr_b => vdu_addr, dout_b => attr_q);
  u_vdu : entity work.vdu_vga
    port map (clk => clk, scr_addr => vdu_addr, scr_q => vdu_q, attr_q => attr_q,
              top_row => t_top, cur_row => t_row, cur_col => t_col, cur_on => '1',
              osi => '0', colour => "00", gfx_addr => open, gfx_q => x"00",
              gmode => "00", gpal => x"0000", hsync_n => hs, vsync_n => vs,
              red => r, green => g, blue => b);

  stim : process
    procedure put(s : string) is
    begin
      for i in s'range loop
        wait until rising_edge(clk);
        in_valid <= '1';
        in_data  <= std_logic_vector(to_unsigned(character'pos(s(i)), 8));
        wait until rising_edge(clk);
        in_valid <= '0';
        for k in 1 to 60 loop wait until rising_edge(clk); end loop;   -- (a clear takes 128 clocks)
      end loop;
    end procedure;
    constant E : string := ESC & "[";
    constant NL : string := CR & LF;
    file f : text;
    variable l : line;
  begin
    wait for 200 ns;
    rst <= '0';
    wait for 100 us;                      -- the first clear
    put("Normal text in the default colour" & NL & NL);
    for i in 0 to 7 loop
      put(E & "3" & character'val(48 + i) & "m3" & character'val(48 + i) & " ");
      put(E & "1m bright " & E & "22m");
    end loop;
    put(E & "0m" & NL & NL);
    for i in 0 to 7 loop
      put(E & "4" & character'val(48 + i) & ";30m 4" & character'val(48 + i) & " ");
    end loop;
    put(E & "0m" & NL & NL);
    put(E & "1;33;44m Bright yellow on blue, " & E & "7minverse" & E & "27m back " & E & "0m normal" & NL & NL);
    put(E & "41m" & E & "2K" & " A whole line in red (ESC [ 2 K clears it in the background colour)" & E & "0m" & NL);
    put(E & "92mBright green with 92, " & E & "39mdefault again" & NL);
    -- grab a frame
    wait until rising_edge(vs);
    for i in 1 to 33 loop wait until rising_edge(hs); end loop;
    file_open(f, "colour.ppm", write_mode);
    write(l, string'("P3 640 480 63")); writeline(f, l);
    for y in 0 to 479 loop
      wait until rising_edge(hs);
      wait for 48 * 40 ns + 20 ns;
      for x in 0 to 639 loop
        write(l, integer'image(to_integer(unsigned(r)) * 2 + 1) & " " &
                 integer'image(to_integer(unsigned(g))) & " " &
                 integer'image(to_integer(unsigned(b)) * 2 + 1) & " ");
        wait for 40 ns;
      end loop;
      writeline(f, l);
    end loop;
    file_close(f);
    done <= true;
    wait;
  end process;
end architecture;
