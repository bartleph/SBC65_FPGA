-- ============================================================================
-- sdram_ctl.vhd - byte-wide access to the W9825G6KH SDRAM on the QMTECH
-- 10CL025 core board, locked to the CPU cycle.
--
-- The CPU is slow (1 MHz, 50 board clocks per cycle), so this controller is
-- simple rather than fast. Every CPU cycle gets the same fixed timetable:
--
--   * a read of rd_addr, finished long before the CPU wants the data;
--   * a write, if the CPU asked for one at the mid-cycle strobe;
--   * one auto refresh (8192 are needed every 64 ms: one per microsecond
--     is eight times as many as needed).
--
-- Every row is closed again straight away (auto precharge), so each access
-- starts from idle and no row has to be tracked.
--
-- The SDRAM clock is 25 MHz: the board clock halved by a register, high in
-- the odd periods of the CPU-cycle counter (phase). Commands change at the
-- start of an even period and the SDRAM takes them at the start of the next
-- odd one, 20 ns later; they stay put for another 20 ns after that. Read
-- data is taken 20 ns after the SDRAM edge it follows (CAS latency 2), in
-- the middle of the time it is valid. All the SDRAM's own timings (tRCD,
-- tRP, tRC, tRAS, tWR: 15-60 ns) are met with room to spare at 40 ns per
-- SDRAM clock.
--
-- Only the low byte lane (DQ0-7, LDQM) is used: one byte per 16-bit word,
-- so the 32 MB chip gives 16 MB of byte addresses. UDQM is held high.
--
-- Address: byte addr(20..0) = row addr(20..8), column addr(7..0), bank 0.
--
-- Timetable, in periods of the phase counter. A command set at the end of
-- odd period p is taken by the SDRAM at the start of period p+2.
-- (S = CPU_DIV/2, the period in which bus_stb is high; W = the first odd
-- period after S.)
--    3   ACTIVE  (read row)               SDRAM edge 5
--    5   READ, auto precharge             SDRAM edge 7
--    9   read data captured -> q          (driven after edge 9, CL 2)
--    W   ACTIVE  (write row)  \ only if   SDRAM edge W+2
--   W+2  WRITE, auto precharge/ a write   SDRAM edge W+4
--   W+8  AUTO REFRESH                     SDRAM edge W+10
-- CPU_DIV must be even and at least 24 (2 MHz).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sdram_ctl is
  generic (
    CPU_DIV   : natural := 50;
    INIT_WAIT : natural := 20000     -- board clocks after power-up (400 us)
  );
  port (
    clk      : in  std_logic;                       -- 50 MHz
    phase    : in  natural range 0 to CPU_DIV - 1;  -- CPU cycle counter
    ready    : out std_logic;                       -- '1' after initialisation
    -- read: rd_addr is taken at the end of period 3
    rd_addr  : in  std_logic_vector(20 downto 0);
    q        : out std_logic_vector(7 downto 0);    -- valid from period 10
    -- write: wr_req is seen at the end of period S (bus_stb high)
    wr_req   : in  std_logic;
    wr_addr  : in  std_logic_vector(20 downto 0);
    wr_data  : in  std_logic_vector(7 downto 0);
    -- SDRAM pins
    dram_clk  : out   std_logic;
    dram_cke  : out   std_logic;
    dram_cs_n : out   std_logic;
    dram_ras_n: out   std_logic;
    dram_cas_n: out   std_logic;
    dram_we_n : out   std_logic;
    dram_ba   : out   std_logic_vector(1 downto 0);
    dram_addr : out   std_logic_vector(12 downto 0);
    dram_ldqm : out   std_logic;
    dram_udqm : out   std_logic;
    dram_dq   : inout std_logic_vector(15 downto 0)
  );
end entity;

architecture rtl of sdram_ctl is
  constant S  : natural := CPU_DIV / 2;
  -- first odd period number after S, minus one (commands are set one
  -- period early, at the end of an odd period)
  function first_odd_after (n : natural) return natural is
  begin
    if n mod 2 = 0 then return n + 1; else return n + 2; end if;
  end function;
  constant W  : natural := first_odd_after(S);

  -- command = CS RAS CAS WE
  subtype cmd_t is std_logic_vector(3 downto 0);
  constant C_NOP  : cmd_t := "0111";
  constant C_ACT  : cmd_t := "0011";
  constant C_READ : cmd_t := "0101";
  constant C_WRIT : cmd_t := "0100";
  constant C_PRE  : cmd_t := "0010";
  constant C_REF  : cmd_t := "0001";
  constant C_MRS  : cmd_t := "0000";
  -- mode register: burst length 1, sequential, CAS latency 2, single writes
  constant MODE   : std_logic_vector(12 downto 0) := "000" & "0" & "00" & "010" & "0" & "000";

  signal cmd      : cmd_t := C_NOP;
  signal a        : std_logic_vector(12 downto 0) := (others => '0');
  signal sclk     : std_logic := '0';
  signal cke      : std_logic := '0';
  signal dout     : std_logic_vector(7 downto 0) := (others => '0');
  signal drive    : std_logic := '0';
  signal q_r      : std_logic_vector(7 downto 0) := (others => '0');

  signal ra       : std_logic_vector(20 downto 0) := (others => '0');
  signal wa       : std_logic_vector(20 downto 0) := (others => '0');
  signal wd       : std_logic_vector(7 downto 0) := (others => '0');
  signal wpend    : std_logic := '0';

  -- initialisation: wait, PRECHARGE ALL, 8 x AUTO REFRESH, LOAD MODE
  signal init_cnt : natural range 0 to INIT_WAIT := 0;
  signal init_st  : natural range 0 to 15 := 0;      -- 15 = running
  signal istep    : natural range 0 to 7 := 0;       -- odd periods between steps
  signal rdy      : std_logic := '0';
begin
  assert CPU_DIV >= 24 and CPU_DIV mod 2 = 0
    report "sdram_ctl: CPU_DIV must be even and at least 24" severity failure;
  assert W + 9 <= CPU_DIV
    report "sdram_ctl: no room for the refresh in the CPU cycle" severity failure;

  dram_clk   <= sclk;
  dram_cke   <= cke;
  dram_cs_n  <= cmd(3);
  dram_ras_n <= cmd(2);
  dram_cas_n <= cmd(1);
  dram_we_n  <= cmd(0);
  dram_ba    <= "00";
  dram_addr  <= a;
  dram_ldqm  <= '0';
  dram_udqm  <= '1';
  dram_dq    <= x"00" & dout when drive = '1' else (others => 'Z');
  q          <= q_r;
  ready      <= rdy;

  process (clk)
    variable odd : boolean;
  begin
    if rising_edge(clk) then
      -- the SDRAM clock is high in the odd periods
      if phase mod 2 = 0 then sclk <= '1'; else sclk <= '0'; end if;
      odd := phase mod 2 = 1;

      -- requests
      if phase = 3 then
        ra <= rd_addr;
      end if;
      if phase = S and wr_req = '1' and rdy = '1' then
        wa    <= wr_addr;
        wd    <= wr_data;
        wpend <= '1';
      end if;
      if phase = 9 then
        q_r <= to_x01(dram_dq(7 downto 0));
      end if;

      -- commands: set at the end of an odd period, so they are steady
      -- for the whole of the next even period and the SDRAM edge after it
      if odd then
        cmd   <= C_NOP;
        drive <= '0';
        if rdy = '0' then
          ------------------------------------------------ initialisation
          if init_cnt /= INIT_WAIT then
            null;                                     -- NOPs, CKE high
          elsif istep /= 0 then
            istep <= istep - 1;
          else
            istep <= 3;                               -- 160 ns between steps
            case init_st is
              when 0 =>                               -- PRECHARGE ALL
                cmd <= C_PRE;
                a   <= (10 => '1', others => '0');
                init_st <= 1;
              when 1 to 8 =>                          -- AUTO REFRESH x 8
                cmd <= C_REF;
                init_st <= init_st + 1;
              when 9 =>                               -- LOAD MODE REGISTER
                cmd <= C_MRS;
                a   <= MODE;
                init_st <= 10;
              when others =>
                rdy <= '1';
            end case;
          end if;
        elsif phase = 3 then
          ------------------------------------------------ read
          cmd <= C_ACT;
          a   <= rd_addr(20 downto 8);
        elsif phase = 5 then
          cmd <= C_READ;
          a   <= "001" & "00" & ra(7 downto 0);       -- A10 = auto precharge
        elsif phase = W and wpend = '1' then
          ------------------------------------------------ write
          cmd <= C_ACT;
          a   <= wa(20 downto 8);
        elsif phase = W + 2 and wpend = '1' then
          cmd   <= C_WRIT;
          a     <= "001" & "00" & wa(7 downto 0);
          dout  <= wd;
          drive <= '1';
          wpend <= '0';
        elsif phase = W + 8 then
          ------------------------------------------------ refresh
          cmd <= C_REF;
        end if;
      end if;

      if init_cnt /= INIT_WAIT then
        init_cnt <= init_cnt + 1;
      end if;
      cke <= '1';
    end if;
  end process;
end architecture;
