-- ============================================================================
-- sdram_model.vhd - simulation model of the W9825G6KH-6 SDRAM, just enough
-- for sdram_ctl.vhd, with its timing rules checked:
--
--   * initialisation: 200 us of NOPs, PRECHARGE ALL, auto refreshes, LOAD
--     MODE before the first ACTIVE; mode must be CAS latency 2, burst 1
--   * tRCD (ACTIVE to READ/WRITE) >= 18 ns, tRC (ACTIVE to ACTIVE or
--     REFRESH) >= 60 ns, tRP (precharge to ACTIVE) >= 18 ns,
--     tRAS (ACTIVE to precharge) >= 42 ns, tWR >= 2 clocks,
--     tRFC (REFRESH to anything) >= 60 ns
--   * a row must be open for READ/WRITE, banks idle for ACTIVE / REFRESH
--   * a refresh at least every 7.8 us once running
--   * write data must be a real level at the SDRAM edge that takes it
--   * read data is driven only from tAC (5 ns) after the first edge after
--     READ until tOH (3 ns) after the second (CAS latency 2), 'X' before
--     it, so a controller sampling at the wrong time reads 'X'
-- Only bank 0, rows 0-511 (byte addresses $00000-$1FFFF) are stored, low
-- byte lane only.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sdram_model is
  port (
    clk    : in    std_logic;
    cke    : in    std_logic;
    cs_n   : in    std_logic;
    ras_n  : in    std_logic;
    cas_n  : in    std_logic;
    we_n   : in    std_logic;
    ba     : in    std_logic_vector(1 downto 0);
    addr   : in    std_logic_vector(12 downto 0);
    ldqm   : in    std_logic;
    udqm   : in    std_logic;
    dq     : inout std_logic_vector(15 downto 0);
    nerr   : out   natural := 0;
    nwr    : out   natural := 0;
    nrd    : out   natural := 0
  );
end entity;

architecture sim of sdram_model is
  type mem_t is array (0 to 131071) of std_logic_vector(7 downto 0);
  signal dq_o : std_logic_vector(15 downto 0) := (others => 'Z');
begin
  dq <= dq_o;

  process
    variable mem      : mem_t := (others => x"00");
    variable errs     : natural := 0;
    variable writes, reads : natural := 0;
    variable t_act, t_pre, t_ref, t_last_ref : time := -1 ms;
    variable row_open : boolean := false;
    variable row      : natural := 0;
    variable pre_all, n_ref, mrs_ok : boolean := false;
    variable nref     : natural := 0;
    variable running  : boolean := false;
    variable cmd      : std_logic_vector(3 downto 0);
    variable rd_pend  : integer := -1;    -- edges until the read data
    variable rd_byte  : std_logic_vector(7 downto 0);
    variable ap_edges : integer := -1;    -- edges until auto precharge
    variable a        : natural;
    variable tprev    : time := 0 ns;

    procedure err(s : string) is
    begin
      report "SDRAM: " & s & " at " & time'image(now) severity error;
      errs := errs + 1;
      nerr <= errs;
    end procedure;
  begin
    wait until rising_edge(clk);
    -- read data pipeline (CAS latency 2): edges after the READ
    if rd_pend = 1 then
      dq_o <= transport (others => 'X');
      dq_o <= transport x"00" & rd_byte after 5 ns;    -- tAC
      rd_pend := 0;
    elsif rd_pend = 0 then
      dq_o <= transport (others => 'X') after 3 ns;    -- tOH
      dq_o <= transport (others => 'Z') after 4 ns;
      rd_pend := -1;
    end if;
    -- auto precharge
    if ap_edges = 0 then
      if now - t_act < 42 ns then err("tRAS"); end if;
      row_open := false;
      t_pre := now;
      ap_edges := -1;
    elsif ap_edges > 0 then
      ap_edges := ap_edges - 1;
    end if;

    if cke = '1' then
      cmd := cs_n & ras_n & cas_n & we_n;
      if is_x(cmd) then err("command is X"); cmd := "1111"; end if;
      if cmd(3) = '0' and cmd /= "0111" then
        if now - t_ref < 60 ns then err("tRFC"); end if;
      end if;
      case cmd is
        when "0011" =>                                   -- ACTIVE
          if not running then err("ACTIVE before initialisation"); end if;
          if row_open then err("ACTIVE with a row open"); end if;
          if now - t_act < 60 ns then err("tRC"); end if;
          if now - t_pre < 18 ns then err("tRP"); end if;
          if ba /= "00" then err("bank not 0"); end if;
          row := to_integer(unsigned(addr));
          row_open := true;
          t_act := now;
        when "0101" | "0100" =>                          -- READ / WRITE
          if not row_open then err("READ/WRITE with no row open"); end if;
          if now - t_act < 18 ns then err("tRCD"); end if;
          if addr(10) /= '1' then err("no auto precharge"); end if;
          if row > 511 then err("row beyond the model"); row := 0; end if;
          a := row * 256 + to_integer(unsigned(addr(7 downto 0)));
          if ldqm /= '0' or udqm /= '1' then err("DQM"); end if;
          if cmd = "0101" then
            rd_byte := mem(a);
            rd_pend := 1;
            ap_edges := 0;                             -- precharge at the next edge
            reads := reads + 1;
            nrd <= reads;
          else
            if is_x(dq(7 downto 0)) then err("write data not driven"); end if;
            mem(a) := to_x01(dq(7 downto 0));
            ap_edges := 1;                             -- precharge tWR = 2 clocks on
            writes := writes + 1;
            nwr <= writes;
          end if;
        when "0010" =>                                   -- PRECHARGE
          if addr(10) = '1' then pre_all := true; end if;
          row_open := false;
          t_pre := now;
        when "0001" =>                                   -- AUTO REFRESH
          if row_open then err("REFRESH with a row open"); end if;
          if now - t_pre < 18 ns then err("tRP before REFRESH"); end if;
          if now - t_act < 60 ns then err("tRC before REFRESH"); end if;
          if not pre_all then err("REFRESH before PRECHARGE ALL"); end if;
          if running and now - t_last_ref > 7800 ns then
            err("refresh gap " & time'image(now - t_last_ref));
          end if;
          t_ref := now;
          t_last_ref := now;
          nref := nref + 1;
        when "0000" =>                                   -- LOAD MODE
          if now < 200 us then err("LOAD MODE before 200 us"); end if;
          if nref < 2 then err("LOAD MODE before 2 refreshes"); end if;
          if addr(6 downto 4) /= "010" or addr(2 downto 0) /= "000" then
            err("mode not CL 2, burst 1");
          end if;
          running := true;
        when others => null;                             -- NOP / deselect
      end case;
      if not running and cmd /= "0111" and cmd(3) = '0' and now < 200 us then
        err("command before 200 us");
      end if;
    end if;
    tprev := now;
  end process;
end architecture;
