-- Unit test of sdram_ctl.vhd against sdram_model.vhd: random reads and
-- writes, one per "CPU cycle", checked against a copy of the memory.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_sdram is
  generic (CPU_DIV : natural := 50);
end entity;

architecture sim of tb_sdram is
  signal clk   : std_logic := '0';
  signal phase : natural range 0 to CPU_DIV - 1 := 0;
  signal ready : std_logic;
  signal rd_addr, wr_addr : std_logic_vector(20 downto 0) := (others => '0');
  signal q, wr_data : std_logic_vector(7 downto 0) := (others => '0');
  signal wr_req : std_logic := '0';
  signal dclk, cke, cs_n, ras_n, cas_n, we_n, ldqm, udqm : std_logic;
  signal ba   : std_logic_vector(1 downto 0);
  signal addr : std_logic_vector(12 downto 0);
  signal dq   : std_logic_vector(15 downto 0);
  signal nerr, nwr, nrd : natural;
  signal done : boolean := false;
begin
  clk <= not clk after 10 ns when not done;

  process (clk)
  begin
    if rising_edge(clk) then
      if phase = CPU_DIV - 1 then phase <= 0; else phase <= phase + 1; end if;
    end if;
  end process;

  dut : entity work.sdram_ctl
    generic map (CPU_DIV => CPU_DIV, INIT_WAIT => 10500)
    port map (clk => clk, phase => phase, ready => ready,
              rd_addr => rd_addr, q => q, wr_req => wr_req, wr_addr => wr_addr,
              wr_data => wr_data,
              dram_clk => dclk, dram_cke => cke, dram_cs_n => cs_n,
              dram_ras_n => ras_n, dram_cas_n => cas_n, dram_we_n => we_n,
              dram_ba => ba, dram_addr => addr, dram_ldqm => ldqm,
              dram_udqm => udqm, dram_dq => dq);

  mdl : entity work.sdram_model
    port map (clk => dclk, cke => cke, cs_n => cs_n, ras_n => ras_n,
              cas_n => cas_n, we_n => we_n, ba => ba, addr => addr,
              ldqm => ldqm, udqm => udqm, dq => dq,
              nerr => nerr, nwr => nwr, nrd => nrd);

  stim : process
    type ref_t is array (0 to 131071) of std_logic_vector(7 downto 0);
    variable ref : ref_t := (others => x"00");
    variable s1, s2 : positive := 7;
    variable r : real;
    variable a, d : natural;
    variable bad : natural := 0;
    variable wr : boolean;
    -- addresses: mostly a small area (so reads find written data), some anywhere
    impure function rnd(n : natural) return natural is
    begin
      uniform(s1, s2, r);
      return natural(floor(r * real(n)));
    end function;
  begin
    wait until ready = '1';
    for i in 1 to 6000 loop
      wait until rising_edge(clk) and phase = 0;
      if rnd(4) = 0 then a := rnd(131072); else a := 16#0F80# + rnd(256); end if;
      if rnd(8) = 0 then a := 16#10000# + (a mod 256); end if;
      wr := rnd(2) = 0;
      d := rnd(256);
      rd_addr <= std_logic_vector(to_unsigned(a, 21));
      -- read result, available from period 10
      wait until rising_edge(clk) and phase = 11;
      if q /= ref(a) then
        bad := bad + 1;
        if bad < 10 then
          report "read " & integer'image(a) & " got " & integer'image(to_integer(unsigned(q))) &
                 " want " & integer'image(to_integer(unsigned(ref(a)))) severity error;
        end if;
      end if;
      -- write request seen at the end of period CPU_DIV/2
      if wr then
        wait until rising_edge(clk) and phase = CPU_DIV / 2 - 1;
        wr_req  <= '1';
        wr_addr <= std_logic_vector(to_unsigned(a, 21));
        wr_data <= std_logic_vector(to_unsigned(d, 8));
        wait until rising_edge(clk);
        wr_req  <= '0';
        ref(a) := std_logic_vector(to_unsigned(d, 8));
      end if;
    end loop;
    wait for 2 us;
    report "CPU_DIV " & integer'image(CPU_DIV) & ": " & integer'image(nrd) & " reads, " &
           integer'image(nwr) & " writes, " & integer'image(bad) & " wrong, " &
           integer'image(nerr) & " timing errors";
    done <= true;
    wait;
  end process;
end architecture;
