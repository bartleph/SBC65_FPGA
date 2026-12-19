-- ============================================================================
-- sbc65_c25_top.vhd  -  65C02 SBC on the QMTECH Cyclone 10 LP 10CL025 core
-- board with the QMTECH daughter board (CP2102 USB serial, VGA, MicroSD).
--
-- The same computer as sbc65_top.vhd (the 10CL006 board); see the memory
-- map there. What is different here:
--
--   RAM        the core board's 32 MB SDRAM (sdram_ctl.vhd) instead of the
--              AS6C1008: $0000-$BFFF is SDRAM bytes $00000-$0BFFF, and the
--              RAM disk port ($C0C0-$C0C2) reaches bytes $10000-$1FFFF,
--              just as the SRAM's upper 64K. Needs CPU_DIV >= 24.
--   Screen     VGA 640 x 480 (vdu_vga.vhd) instead of composite, with the
--              ANSI colours (ESC [ 31 m etc., see terminal.vhd). F9 picks
--              the default text colour: white, green, amber. Always 32 rows.
--   Console    the daughter board's CP2102 USB serial port.
--   SD card    the daughter board's MicroSD slot (same VIA port B bits).
--   Keyboard   PS/2 and the DS3231 clock on the PMOD socket J11.
--   Reset      F10, the core board's KEY0 button, or a break from Tera Term
--              (Alt+B): over telnet (IAC BRK) or on the USB serial line
--              (held low for 20 ms).
--   LED        core board D1 lights while the SD card is selected. The
--              daughter board's LEDs, keys and 7-segment display are not
--              used (their pins are left as inputs, so they stay dark).
--   Ethernet   the daughter board's RTL8211EG, 10/100 Mbit/s, at
--              $C0F0-$C0FF (eth_mii.vhd), with a telnet server in hardware:
--              the console also goes over the network (port 23).

--
-- M9K use: 28 ROM (3 x 8K + 4K) + 4 screen + 4 colour + 2 character set
--          + 16 graphics + 7 Ethernet (eth_mii.vhd) = 65 of 66 (as Quartus
--          counts them).
--
-- CPU core: cpu65c02_true_cycle by Jens Gutschmidt (OpenCores, GPL v3),
-- compiled into VHDL library "r65c02_tc".
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;


library r65c02_tc;

entity sbc65_c25_top is
  generic (
    CLK_HZ  : natural := 50_000_000;
    CPU_DIV : natural := 50;        -- even, >= 24: 50 -> 1 MHz, 24 -> ~2 MHz
    BAUD    : natural := 19200;
    SDRAM_INIT : natural := 20000   -- clocks before the SDRAM is set up
  );
  port (
    clk50    : in  std_logic;
    key0_n   : in  std_logic;       -- core board KEY0: reset
    led_n    : out std_logic;       -- core board LED D1: SD card selected
    uart_txd : out std_logic;       -- to the CP2102 (its RXD)
    uart_rxd : in  std_logic;       -- from the CP2102 (its TXD)
    -- VGA
    vga_hs_n : out std_logic;
    vga_vs_n : out std_logic;
    vga_r    : out std_logic_vector(4 downto 0);
    vga_g    : out std_logic_vector(5 downto 0);
    vga_b    : out std_logic_vector(4 downto 0);
    ps2_clk  : inout std_logic;     -- keyboard clock, open-drain
    ps2_data : inout std_logic;     -- keyboard data, open-drain
    -- SDRAM W9825G6KH
    dram_clk   : out   std_logic;
    dram_cke   : out   std_logic;
    dram_cs_n  : out   std_logic;
    dram_ras_n : out   std_logic;
    dram_cas_n : out   std_logic;
    dram_we_n  : out   std_logic;
    dram_ba    : out   std_logic_vector(1 downto 0);
    dram_addr  : out   std_logic_vector(12 downto 0);
    dram_ldqm  : out   std_logic;
    dram_udqm  : out   std_logic;
    dram_dq    : inout std_logic_vector(15 downto 0);
    -- SD card module on VIA port B
    sd_cs     : out   std_logic;     -- PB2
    sd_clk    : out   std_logic;     -- PB0
    sd_mosi   : out   std_logic;     -- PB1  (module pin DI)
    sd_miso   : in    std_logic;     -- PB7  (module pin DO)
    sd_cd     : in    std_logic;     -- PB6  (card detect)
    -- DS3231 clock module (I2C, open-drain)
    i2c_scl   : inout std_logic;
    i2c_sda   : inout std_logic;
    -- Ethernet PHY RTL8211EG (MII: the low four data bits only)
    eth_rx_clk : in    std_logic;
    eth_rx_dv  : in    std_logic;
    eth_rx_er  : in    std_logic;
    eth_rxd    : in    std_logic_vector(3 downto 0);
    eth_tx_clk : in    std_logic;
    eth_tx_en  : out   std_logic;
    eth_tx_er  : out   std_logic;
    eth_txd    : out   std_logic_vector(3 downto 0);
    eth_gtx_clk: out   std_logic;
    eth_mdc    : out   std_logic;
    eth_mdio   : inout std_logic;
    eth_rst_n  : out   std_logic
  );
end entity;

architecture rtl of sbc65_c25_top is


  -- clock / strobes
  signal div_cnt   : natural range 0 to CPU_DIV - 1 := 0;
  signal cpu_clk   : std_logic := '0';
  signal bus_stb   : std_logic := '0';     -- mid-cycle strobe
  signal bus_stb_d : std_logic := '0';     -- one clock later (data mux)
  signal bus_stb_d2: std_logic := '0';     -- two clocks later (screen reads)

  -- reset
  signal por_cnt   : unsigned(19 downto 0) := (others => '0');  -- ~21 ms
  signal rst       : std_logic := '1';
  signal rst_n     : std_logic := '0';
  signal por_done  : std_logic := '0';     -- power-on reset finished
  signal kb_reset  : std_logic;            -- F10 pressed
  signal kb_mode   : std_logic;            -- F9 pressed
  signal ntsc      : std_logic := '0';     -- terminal: always 32 rows
  signal colour    : unsigned(1 downto 0) := "00";  -- VGA text colour (F9)
  signal key_s     : std_logic_vector(2 downto 0) := "111";
  signal key_reset : std_logic := '0';
  signal sd_ready  : std_logic;
  signal rst_por   : std_logic := '1';     -- power-on only (keyboard logic)

  -- CPU bus
  signal cpu_a     : std_logic_vector(15 downto 0);
  signal cpu_do    : std_logic_vector(7 downto 0);
  signal cpu_di    : std_logic_vector(7 downto 0) := x"FF";
  signal cpu_wr    : std_logic;
  signal cpu_sync  : std_logic;   -- opcode fetch (for simulation traces)
  signal cpu_rd_n  : std_logic;            -- '1' = read (6502 R/W style)
  signal cpu_irq_n : std_logic;
  signal a_l       : std_logic_vector(15 downto 0) := (others => '0');

  -- selects
  type sel_t is (S_SRAM, S_ACIA, S_BANK, S_VIA, S_ROMA, S_ROMX, S_ROMC, S_ROMD, S_ROME,
                 S_VID, S_KBD, S_I2C, S_RDSK, S_SCRP, S_GFX, S_ETH, S_NONE);
  signal fbank : std_logic := '0';          -- 1: Forth ROM at $A000-$BFFF
  signal xbank : std_logic := '0';          -- 1: extension ROM at $A000-$BFFF
  signal osi   : std_logic := '0';          -- 1: OSI mode
  signal kbinv : std_logic := '0';          -- OSI keyboard polarity
  signal in_dx : std_logic := '0';          -- a DOSX command is running
  signal osi_d : std_logic;                 -- this access goes to the OSI devices
  signal sel, sel_l : sel_t;

  -- memories
  signal roma_q, romcd_q, rome_q, romx_q : std_logic_vector(7 downto 0);

  -- screen read-back port $C0D0-$C0D7 (the ROM's full-screen editor)
  signal sp_col    : unsigned(6 downto 0) := (others => '0');
  signal sp_row    : unsigned(4 downto 0) := (others => '0');

  -- graphics $C0E0-$C0EF (gfx_plot.vhd)
  signal gmode     : std_logic_vector(1 downto 0);
  signal gpal      : std_logic_vector(15 downto 0);
  signal g_wr      : std_logic;
  signal g_q       : std_logic_vector(7 downto 0);
  signal gw_addr   : std_logic_vector(13 downto 0);
  signal gw_we     : std_logic;
  signal gw_din    : std_logic_vector(7 downto 0);
  signal gw_q      : std_logic_vector(7 downto 0);
  signal gv_addr   : std_logic_vector(13 downto 0);
  signal gv_q      : std_logic_vector(7 downto 0);

  -- Ethernet $C0F0-$C0FF (eth_mii.vhd)
  signal e_wr, e_rd, e_cs : std_logic;
  signal tn_valid, tn_ack, tn_break : std_logic;
  signal ser_s     : std_logic_vector(2 downto 0) := "111";
  signal ser_low   : unsigned(21 downto 0) := (others => '0');
  signal ser_break : std_logic := '0';
  signal tn_data   : std_logic_vector(7 downto 0);
  signal ext_valid, ext_ack : std_logic;
  signal ext_kb    : std_logic := '0';
  signal ext_data  : std_logic_vector(7 downto 0);
  signal e_q       : std_logic_vector(7 downto 0);

  -- SDRAM interface
  signal sr_a      : std_logic_vector(20 downto 0);
  signal sr_q      : std_logic_vector(7 downto 0);
  signal sr_wreq   : std_logic;

  -- minimal VIA (port B only)
  signal via_orb   : std_logic_vector(7 downto 0) := (others => '0');
  signal via_ddrb  : std_logic_vector(7 downto 0) := (others => '0');
  signal via_pins  : std_logic_vector(7 downto 0);
  signal via_irb   : std_logic_vector(7 downto 0);
  signal miso_s, cd_s : std_logic_vector(1 downto 0) := "11";

  -- I2C (clock module)
  signal i2c_w     : std_logic_vector(1 downto 0) := "11";
  signal scl_s, sda_s : std_logic_vector(1 downto 0) := "11";

  -- RAM disk port (the SRAM's upper 64K)
  signal rd_ptr    : unsigned(15 downto 0) := (others => '0');
  signal rd_inc    : std_logic := '0';
  signal rd_data   : std_logic;             -- this cycle is $C0C2

  -- terminal / screen
  signal tap_valid : std_logic;
  signal tap_data  : std_logic_vector(7 downto 0);
  signal t_we      : std_logic;
  signal t_addr    : std_logic_vector(11 downto 0);
  signal t_din     : std_logic_vector(7 downto 0);
  signal t_attr    : std_logic_vector(7 downto 0);
  signal attr_we   : std_logic;
  signal attr_q    : std_logic_vector(7 downto 0);
  signal t_top, t_row : unsigned(4 downto 0);
  signal t_col     : unsigned(6 downto 0);

  -- VDU / keyboard
  signal vdu_addr  : std_logic_vector(11 downto 0);
  -- CPU access to the screen RAM (OSI mode): it takes port A for the clock
  -- after the strobe, while the terminal is held for that clock
  signal t_hold    : std_logic;
  signal v_acc     : std_logic := '0';
  signal v_we      : std_logic := '0';
  signal v_addr    : std_logic_vector(11 downto 0) := (others => '0');
  signal v_din     : std_logic_vector(7 downto 0) := (others => '0');
  signal scr_we    : std_logic;
  signal scr_addr  : std_logic_vector(11 downto 0);
  signal scr_din   : std_logic_vector(7 downto 0);
  signal scr_qa    : std_logic_vector(7 downto 0);
  -- OSI keyboard
  signal sc_valid, sc_ext, sc_brk, caps_on : std_logic;
  signal sc_code   : std_logic_vector(7 downto 0);
  signal okb_wr    : std_logic;
  signal okb_q     : std_logic_vector(7 downto 0);
  signal okb_code  : std_logic_vector(7 downto 0);   -- diagnostics
  signal cur_on    : std_logic;                -- no cursor in OSI mode
  signal vdu_q     : std_logic_vector(7 downto 0);
  signal kb_valid  : std_logic;
  signal kb_data   : std_logic_vector(7 downto 0);
  signal kb_ack    : std_logic;

  -- ACIA
  signal acia_stb  : std_logic;
  signal acia_q    : std_logic_vector(7 downto 0);

begin

  assert CPU_DIV >= 24 and CPU_DIV mod 2 = 0
    report "CPU_DIV must be even and at least 24 (2 MHz max with the SDRAM)"
    severity failure;

  -- KEY0 resets like F10 (synchronised; the button has a pull-up)
  process (clk50)
  begin
    if rising_edge(clk50) then
      key_s     <= key_s(1 downto 0) & key0_n;
      key_reset <= not key_s(2);
    end if;
  end process;

  -- a break on the USB serial line (Tera Term Alt+B): the line held low
  -- for 20 ms resets once (a line that stays low resets only once)
  process (clk50)
  begin
    if rising_edge(clk50) then
      ser_s <= ser_s(1 downto 0) & uart_rxd;
      ser_break <= '0';
      if ser_s(2) = '1' then
        ser_low <= (others => '0');
      elsif ser_low /= 1_000_000 then
        ser_low <= ser_low + 1;
        if ser_low = 999_999 then
          ser_break <= '1';
        end if;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- reset
  process (clk50)
  begin
    if rising_edge(clk50) then
      -- ~21 ms reset at power-on, and again whenever F10 or KEY0 is
      -- pressed or Tera Term sends a break; never before the SDRAM is ready
      if kb_reset = '1' or key_reset = '1' or tn_break = '1' or
         ser_break = '1' or sd_ready = '0' then
        por_cnt <= (others => '0');
        rst     <= '1';
      elsif por_cnt /= (por_cnt'range => '1') then
        por_cnt <= por_cnt + 1;
        rst     <= '1';
      else
        rst      <= '0';
        por_done <= '1';
      end if;
      rst_por <= not por_done;
    end if;
  end process;

  ---------------------------------------------------------------- CPU clock
  -- cpu_clk rises when div_cnt wraps to 0, falls at CPU_DIV/2.
  -- bus_stb fires in the same 50 MHz cycle as the falling edge.
  process (clk50)
  begin
    if rising_edge(clk50) then
      bus_stb   <= '0';
      bus_stb_d <= bus_stb;
      bus_stb_d2 <= bus_stb_d;
      if div_cnt = CPU_DIV - 1 then
        div_cnt <= 0;
        cpu_clk <= '1';
        rst_n   <= not rst;          -- reset changes only on a CPU clock edge
      else
        div_cnt <= div_cnt + 1;
      end if;
      if div_cnt = CPU_DIV/2 - 1 then
        cpu_clk <= '0';
        bus_stb <= '1';
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- CPU
  u_cpu : entity r65c02_tc.r65c02_tc
    port map (
      clk_clk_i   => cpu_clk,
      d_i         => cpu_di,
      irq_n_i     => cpu_irq_n,
      nmi_n_i     => '1',
      rdy_i       => '1',
      rst_rst_n_i => rst_n,
      so_n_i      => '1',
      a_o         => cpu_a,
      d_o         => cpu_do,
      rd_o        => open,
      sync_o      => cpu_sync,
      wr_n_o      => open,
      wr_o        => cpu_wr
    );

  cpu_rd_n <= not cpu_wr;

  ---------------------------------------------------------------- decode
  -- OSI mode: $D000-$DFFF is the screen / keyboard for code run from RAM.
  -- Instruction fetches there, and everything while a DOSX command is
  -- running (in_dx), still see the DOSX ROM.
  osi_d <= '1' when osi = '1' and cpu_sync = '0' and in_dx = '0' else '0';
  sel <= S_ROMX when cpu_a(15 downto 12) = x"D" and xbank = '1' else
         S_VID  when osi_d = '1' and cpu_a(15 downto 11) = "11010" else
         S_KBD  when osi_d = '1' and cpu_a(15 downto 11) = "11011" else
         S_SRAM when cpu_a(15) = '0' or cpu_a(15 downto 13) = "100" else
         S_SRAM when cpu_a(15 downto 13) = "101" and fbank = '0' else
         S_ROMA when cpu_a(15 downto 13) = "101"  else
         S_ACIA when cpu_a(15 downto 4) = x"C08" else
         S_VIA  when cpu_a(15 downto 4) = x"C09" else
         S_BANK when cpu_a(15 downto 4) = x"C0A" else
         S_I2C  when cpu_a(15 downto 4) = x"C0B" else
         S_RDSK when cpu_a(15 downto 4) = x"C0C" else
         S_SCRP when cpu_a(15 downto 4) = x"C0D" else
         S_GFX  when cpu_a(15 downto 4) = x"C0E" else
         S_ETH  when cpu_a(15 downto 4) = x"C0F" else
         S_ROMC when cpu_a(15 downto 12) = "1100" and cpu_a(11 downto 8) /= "0000" else
         S_ROMD when cpu_a(15 downto 12) = "1101" else
         S_ROME when cpu_a(15 downto 13) = "111"  else
         S_NONE;

  acia_stb <= bus_stb when sel = S_ACIA else '0';

  ---------------------------------------------------------------- ROM
  -- clocked every 50 MHz cycle with the CPU address; the output is picked
  -- up by the read mux one clock after the strobe.
  u_roma : entity work.romblk_a
    port map (clk => clk50, addr => cpu_a(12 downto 0), dout => roma_q);
  u_romcd : entity work.romblk_cd
    port map (clk => clk50, addr => cpu_a(12 downto 0), dout => romcd_q);
  u_rome : entity work.romblk_e
    port map (clk => clk50, addr => cpu_a(12 downto 0), dout => rome_q);
  -- the extension ROM: $D000-$DFFF (over the DOSX ROM) when bank latch
  -- bit 3 is set (the 10CL025 only; it is $8000-$8FFF of ROM_FPGA48.bin).
  -- Not over RAM, so its code can use BASIC and BASIC's variables.
  u_romx : entity work.romblk_x
    port map (clk => clk50, addr => cpu_a(11 downto 0), dout => romx_q);

  process (clk50)
  begin
    if rising_edge(clk50) then
      if bus_stb = '1' then
        a_l   <= cpu_a;
        sel_l <= sel;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- SDRAM
  -- Every CPU cycle reads the byte at the CPU address (or the RAM disk
  -- byte) before the mid-cycle strobe; a write at the strobe is done after
  -- it. See sdram_ctl.vhd for the timetable.
  rd_data <= '1' when sel = S_RDSK and cpu_a(1 downto 0) = "10" else '0';

  sr_a <= "00001" & std_logic_vector(rd_ptr) when rd_data = '1' else
          "00000" & cpu_a;
  sr_wreq <= '1' when bus_stb = '1' and cpu_wr = '1' and
                      (sel = S_SRAM or rd_data = '1') else '0';

  u_sdram : entity work.sdram_ctl
    generic map (CPU_DIV => CPU_DIV, INIT_WAIT => SDRAM_INIT)
    port map (
      clk => clk50, phase => div_cnt, ready => sd_ready,
      rd_addr => sr_a, q => sr_q,
      wr_req => sr_wreq, wr_addr => sr_a, wr_data => cpu_do,
      dram_clk => dram_clk, dram_cke => dram_cke, dram_cs_n => dram_cs_n,
      dram_ras_n => dram_ras_n, dram_cas_n => dram_cas_n, dram_we_n => dram_we_n,
      dram_ba => dram_ba, dram_addr => dram_addr,
      dram_ldqm => dram_ldqm, dram_udqm => dram_udqm, dram_dq => dram_dq);

  -- RAM disk pointer: set by writes to $C0C0/$C0C1, moved on after each
  -- access to $C0C2 (at the end of the cycle, after the SDRAM has used it)
  process (clk50)
  begin
    if rising_edge(clk50) then
      if bus_stb = '1' and sel = S_RDSK then
        if cpu_a(1 downto 0) = "10" then
          rd_inc <= '1';
        elsif cpu_wr = '1' and cpu_a(1 downto 0) = "00" then
          rd_ptr(7 downto 0) <= unsigned(cpu_do);
        elsif cpu_wr = '1' and cpu_a(1 downto 0) = "01" then
          rd_ptr(15 downto 8) <= unsigned(cpu_do);
        end if;
      end if;
      if div_cnt = CPU_DIV - 1 and rd_inc = '1' then
        rd_ptr <= rd_ptr + 1;
        rd_inc <= '0';
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- VIA
  -- Port B pins: a bit set as output (DDRB=1) drives ORB; as input the
  -- output pins idle high (so CS is deselected after reset).
  via_pins(0) <= via_orb(0) when via_ddrb(0) = '1' else '1';
  via_pins(1) <= via_orb(1) when via_ddrb(1) = '1' else '1';
  via_pins(2) <= via_orb(2) when via_ddrb(2) = '1' else '1';
  via_pins(5 downto 3) <= (others => '1');
  via_pins(6) <= cd_s(1);
  via_pins(7) <= miso_s(1);
  sd_clk  <= via_pins(0);
  sd_mosi <= via_pins(1);
  sd_cs   <= via_pins(2);
  led_n   <= via_pins(2);              -- LED on while the card is selected

  ---------------------------------------------------------------- I2C
  -- open-drain: a 0 pulls the line low, a 1 lets it float high
  i2c_scl <= '0' when i2c_w(0) = '0' else 'Z';
  i2c_sda <= '0' when i2c_w(1) = '0' else 'Z';

  -- IRB: output bits read back ORB, input bits read the pins (6522 rule)
  gen_irb : for i in 0 to 7 generate
    via_irb(i) <= via_orb(i) when via_ddrb(i) = '1' else via_pins(i);
  end generate;

  process (clk50)
  begin
    if rising_edge(clk50) then
      miso_s <= miso_s(0) & sd_miso;
      cd_s   <= cd_s(0) & sd_cd;
      scl_s  <= scl_s(0) & to_x01(i2c_scl);
      sda_s  <= sda_s(0) & to_x01(i2c_sda);
      if bus_stb = '1' and sel = S_I2C and cpu_wr = '1' then
        i2c_w <= cpu_do(1 downto 0);
      end if;
      if bus_stb = '1' and sel = S_BANK and cpu_wr = '1' then
        fbank <= cpu_do(0);
        osi   <= cpu_do(1);
        kbinv <= cpu_do(2);
        xbank <= cpu_do(3);
      end if;
      -- screen port: $C0D2 = column, $C0D3 = row (as seen on the screen) of
      -- the next $C0D4 read, which then moves the column on by one
      if bus_stb = '1' and sel = S_SCRP then
        if cpu_wr = '1' and cpu_a(3 downto 0) = x"2" then
          sp_col <= unsigned(cpu_do(6 downto 0));
        elsif cpu_wr = '1' and cpu_a(3 downto 0) = x"3" then
          sp_row <= unsigned(cpu_do(4 downto 0));
        elsif cpu_wr = '0' and cpu_a(3 downto 0) = x"4" then
          sp_col <= sp_col + 1;
        end if;
      end if;
      -- DOS command in progress? Code run from $D000-$DFFF (DOSX) sets this,
      -- code run from RAM ($0000-$BFFF: BASIC, user programs) clears it.
      -- While it is set, $D000-$DFFF is the DOSX ROM even for the $E000 ROM
      -- routines that DOSX calls (e.g. PRINT reading DOSX's message text).
      if bus_stb = '1' and cpu_sync = '1' then
        if cpu_a(15 downto 12) = x"D" then
          in_dx <= '1';
        elsif cpu_a(15 downto 14) /= "11" then
          in_dx <= '0';
        end if;
      end if;
      if bus_stb = '1' and sel = S_VIA and cpu_wr = '1' then
        case cpu_a(3 downto 0) is
          when x"0"   => via_orb  <= cpu_do;
          when x"2"   => via_ddrb <= cpu_do;
          when others => null;
        end case;
      end if;
      if rst = '1' then
        fbank    <= '0';
        osi      <= '0';
        kbinv    <= '0';
        xbank    <= '0';
        sp_col   <= (others => '0');
        sp_row   <= (others => '0');
        via_orb  <= (others => '0');
        via_ddrb <= (others => '0');
        i2c_w    <= "11";
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- ACIA
  -- its second input: the PS/2 keyboard, or else what is typed over telnet.
  -- The ACIA acknowledges one clock after it takes the byte, so the
  -- acknowledgement goes to the source it was taken from then.
  ext_valid <= kb_valid or tn_valid;
  ext_data  <= kb_data when kb_valid = '1' else tn_data;
  kb_ack    <= ext_ack and ext_kb;
  tn_ack    <= ext_ack and not ext_kb;
  process (clk50)
  begin
    if rising_edge(clk50) then
      ext_kb <= kb_valid;
    end if;
  end process;

  u_acia : entity work.acia6850
    generic map (CLK_HZ => CLK_HZ, BAUD => BAUD)
    port map (
      clk    => clk50,
      rst    => rst,
      cs_stb => acia_stb,
      rs     => cpu_a(0),
      rw     => cpu_rd_n,
      din    => cpu_do,
      dout   => acia_q,
      irq_n  => cpu_irq_n,
      txd    => uart_txd,
      rxd    => uart_rxd,
      ext_valid => ext_valid,
      ext_data  => ext_data,
      ext_ack   => ext_ack,
      tap_valid => tap_valid,
      tap_data  => tap_data
    );

  -- F9 steps the text colour: white, green, amber (kept over a reset)
  process (clk50)
  begin
    if rising_edge(clk50) then
      if kb_mode = '1' then
        if colour = 2 then colour <= "00"; else colour <= colour + 1; end if;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- terminal
  u_term : entity work.terminal
    generic map (COLOUR => true)
    port map (
      clk      => clk50,
      rst      => rst,
      in_valid => tap_valid,
      in_data  => tap_data,
      ram_we   => t_we,
      ram_addr => t_addr,
      ram_din  => t_din,
      ram_attr => t_attr,
      top_row  => t_top,
      cur_row  => t_row,
      cur_col  => t_col,
      ntsc     => ntsc,
      osi      => osi,
      hold     => t_hold
    );

  ---------------------------------------------------------------- screen RAM
  -- OSI address $D000 + row*64 + col is screen row "row" as you see it; the
  -- terminal scrolls by moving top_row, so the RAM row is row + top_row.
  -- The screen port's $C0D4 read uses port A the same way.
  t_hold <= '1' when bus_stb = '1' and (sel = S_VID or
                     (sel = S_SCRP and cpu_wr = '0' and cpu_a(3 downto 0) = x"4"))
            else '0';

  process (clk50)
  begin
    if rising_edge(clk50) then
      v_acc <= t_hold;
      if t_hold = '1' and sel = S_SCRP then
        v_we   <= '0';
        v_addr <= std_logic_vector(sp_row + t_top) & std_logic_vector(sp_col);
      elsif t_hold = '1' then
        v_we   <= cpu_wr;
        v_addr <= std_logic_vector(unsigned(cpu_a(10 downto 6)) + t_top) &
                  '0' & cpu_a(5 downto 0);
        v_din  <= cpu_do;
      end if;
    end if;
  end process;

  scr_we   <= v_we   when v_acc = '1' else t_we;
  scr_addr <= v_addr when v_acc = '1' else t_addr;
  scr_din  <= v_din  when v_acc = '1' else t_din;

  u_scr : entity work.tdpram
    generic map (ABITS => 12)
    port map (clk => clk50,
              we_a => scr_we, addr_a => scr_addr, din_a => scr_din, dout_a => scr_qa,
              addr_b => vdu_addr, dout_b => vdu_q);

  ---------------------------------------------------------------- colour
  -- one attribute byte per screen cell, written by the terminal with each
  -- character (the CPU's own screen writes in OSI mode leave it alone)
  attr_we <= t_we when v_acc = '0' else '0';

  ---------------------------------------------------------------- graphics
  g_wr <= '1' when bus_stb = '1' and sel = S_GFX and cpu_wr = '1' else '0';

  u_plot : entity work.gfx_plot
    port map (clk => clk50, rst => rst, wr => g_wr, a => cpu_a(3 downto 0),
              din => cpu_do, ra => a_l(3 downto 0), dout => g_q,
              m_addr => gw_addr, m_we => gw_we, m_din => gw_din, m_q => gw_q,
              gmode => gmode, gpal => gpal);

  u_gfx : entity work.tdpram
    generic map (ABITS => 14, INIT => x"00")
    port map (clk => clk50,
              we_a => gw_we, addr_a => gw_addr, din_a => gw_din, dout_a => gw_q,
              addr_b => gv_addr, dout_b => gv_q);

  u_attr : entity work.tdpram
    generic map (ABITS => 12)
    port map (clk => clk50,
              we_a => attr_we, addr_a => t_addr, din_a => t_attr, dout_a => open,
              addr_b => vdu_addr, dout_b => attr_q);

  ---------------------------------------------------------------- Ethernet
  -- writes at the strobe; reads (and the data port's step) one clock
  -- later, when the read mux takes the byte
  e_wr <= '1' when bus_stb = '1' and sel = S_ETH and cpu_wr = '1' else '0';
  e_rd <= '1' when bus_stb_d = '1' and sel_l = S_ETH and cpu_wr = '0' else '0';
  eth_tx_er   <= '0';
  eth_gtx_clk <= '0';

  e_cs <= '1' when bus_stb = '1' and sel = S_ETH else '0';

  u_eth : entity work.eth_mii
    port map (clk => clk50, rst => rst, cs => e_cs, wr => e_wr, a => cpu_a(3 downto 0),
              din => cpu_do, rd => e_rd, ra => a_l(3 downto 0), dout => e_q,
              con_valid => tap_valid, con_data => tap_data,
              tn_valid => tn_valid, tn_data => tn_data, tn_ack => tn_ack,
              tn_break => tn_break,
              rx_clk => eth_rx_clk, rx_dv => eth_rx_dv, rx_er => eth_rx_er,
              rxd => eth_rxd, tx_clk => eth_tx_clk, tx_en => eth_tx_en,
              txd => eth_txd, mdc => eth_mdc, mdio => eth_mdio,
              phy_rst_n => eth_rst_n);

  ---------------------------------------------------------------- VDU
  cur_on <= not osi;

  u_vdu : entity work.vdu_vga
    port map (
      clk      => clk50,
      scr_addr => vdu_addr,
      scr_q    => vdu_q,
      attr_q   => attr_q,
      top_row  => t_top,
      cur_row  => t_row,
      cur_col  => t_col,
      cur_on   => cur_on,
      osi      => osi,
      colour   => colour,
      gfx_addr => gv_addr,
      gfx_q    => gv_q,
      gmode    => gmode,
      gpal     => gpal,
      hsync_n  => vga_hs_n,
      vsync_n  => vga_vs_n,
      red      => vga_r,
      green    => vga_g,
      blue     => vga_b
    );

  ---------------------------------------------------------------- keyboard
  u_kbd : entity work.ps2_kbd
    port map (
      clk      => clk50,
      rst      => rst_por,
      ps2_clk  => ps2_clk,
      ps2_data => ps2_data,
      valid    => kb_valid,
      data     => kb_data,
      ack      => kb_ack,
      reset_key => kb_reset,
      mode_key  => kb_mode,
      sc_valid  => sc_valid,
      sc_code   => sc_code,
      sc_ext    => sc_ext,
      sc_brk    => sc_brk,
      caps_on   => caps_on,
      dbg_edges => open,                  -- diagnostics not used (saves logic)
      dbg_last  => open,
      dbg_good  => open
    );

  ---------------------------------------------------------------- OSI keyboard
  okb_wr <= '1' when bus_stb = '1' and sel = S_KBD and cpu_wr = '1' else '0';

  u_okb : entity work.osi_kbd
    port map (
      clk      => clk50,
      rst      => rst,
      sc_valid => sc_valid,
      sc_code  => sc_code,
      sc_ext   => sc_ext,
      sc_brk   => sc_brk,
      caps_on  => caps_on,
      wr_stb   => okb_wr,
      din      => cpu_do,
      inv      => kbinv,
      dout     => okb_q,
      last_code => okb_code
    );

  ---------------------------------------------------------------- read mux
  -- Captured one 50 MHz clock after the strobe, i.e. ~half a CPU cycle
  -- before the CPU samples it. The ACIA status is captured here too, before
  -- the read side-effect (clearing RDRF) is visible.
  process (clk50)
  begin
    if rising_edge(clk50) then
      if bus_stb = '1' and sel = S_ACIA then
        cpu_di <= acia_q;
      elsif bus_stb_d = '1' then
        case sel_l is
          when S_SRAM => cpu_di <= sr_q;
          when S_BANK => cpu_di <= "1111" & xbank & kbinv & osi & fbank;
          when S_GFX  => cpu_di <= g_q;
          when S_ETH  => cpu_di <= e_q;
          when S_SCRP =>
            case a_l(3 downto 0) is
              when x"0"   => cpu_di <= '0' & std_logic_vector(t_col);   -- cursor column
              when x"1"   => cpu_di <= "000" & std_logic_vector(t_row); -- cursor row
              when x"2"   => cpu_di <= '0' & std_logic_vector(sp_col);
              when x"3"   => cpu_di <= "000" & std_logic_vector(sp_row);
              when x"4"   => null;                -- the screen, one clock later
              when x"7"   => cpu_di <= x"A5";     -- "the port is here"
              when others => cpu_di <= x"FF";
            end case;
          when S_I2C  => cpu_di <= "111111" & sda_s(1) & scl_s(1);
          when S_RDSK =>
            case a_l(1 downto 0) is
              when "00"   => cpu_di <= std_logic_vector(rd_ptr(7 downto 0));
              when "01"   => cpu_di <= std_logic_vector(rd_ptr(15 downto 8));
              when "10"   => cpu_di <= sr_q;
              when others => cpu_di <= x"FF";
            end case;
          when S_KBD  =>
            if cpu_a(0) = '1' then
              cpu_di <= okb_code;            -- $DF01: diagnostics
            else
              cpu_di <= okb_q;
            end if;
          when S_VID  => null;               -- picked up one clock later
          when S_VIA  =>
            case a_l(3 downto 0) is
              when x"0"   => cpu_di <= via_irb;
              when x"2"   => cpu_di <= via_ddrb;
              when others => cpu_di <= x"FF";
            end case;
          when S_ROMA => cpu_di <= roma_q;
          when S_ROMX => cpu_di <= romx_q;
          when S_ROMC => cpu_di <= romcd_q;
          when S_ROMD => cpu_di <= romcd_q;
          when S_ROME => cpu_di <= rome_q;
          when S_ACIA => null;               -- already captured
          when others => cpu_di <= x"FF";
        end case;
      end if;
      -- screen RAM (OSI mode): port A was used the clock after the strobe,
      -- so its data is ready one clock later than the rest
      if bus_stb_d2 = '1' and (sel_l = S_VID or
                               (sel_l = S_SCRP and a_l(3 downto 0) = x"4")) then
        cpu_di <= scr_qa;
      end if;
    end if;
  end process;

end architecture;
