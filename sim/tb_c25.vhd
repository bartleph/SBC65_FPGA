-- Testbench for the 10CL025 build (sbc65_c25_top): the real ROM, the SD
-- card model and the SDRAM model (which checks the SDRAM timing rules).
--  * the same DOS session as tb_ramdisk: the RAM disk (MO D R, MS, DI, ML,
--    MD), then a memory fill / dump in main RAM, then back to the SD card
--  * checks the VGA sync timing and captures one frame to vga.pgm
-- Uses a 2 MHz CPU and a fast baud rate so the simulation finishes sooner.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_c25 is
end entity;

architecture sim of tb_c25 is
  constant CLK_HZ  : natural := 50_000_000;
  constant BAUD    : natural := 2_500_000;          -- 20 clocks per bit
  constant BIT_T   : time := 400 ns;
  signal clk      : std_logic := '0';
  signal rst_n    : std_logic := '0';
  signal txd      : std_logic;
  signal rxd      : std_logic := '1';
  signal hs_n, vs_n : std_logic;
  signal vr, vb   : std_logic_vector(4 downto 0);
  signal vg       : std_logic_vector(5 downto 0);
  signal key0_n   : std_logic := '1';
  signal led_n    : std_logic;
  signal sd_sel_seen : boolean := false;
  signal kclk     : std_logic := '1';
  signal kdat     : std_logic := '1';
  -- SDRAM
  signal dclk, dcke, dcs_n, dras_n, dcas_n, dwe_n, dldqm, dudqm : std_logic;
  signal dba      : std_logic_vector(1 downto 0);
  signal daddr    : std_logic_vector(12 downto 0);
  signal ddq      : std_logic_vector(15 downto 0);
  signal sderr, sdwr, sdrd : natural;
  signal sd_cs, sd_clk, sd_mosi, sd_miso : std_logic;
  signal sd_cd    : std_logic := '0';
  signal nrd, nwr : natural := 0;
  signal stars    : natural := 0;
  signal done     : boolean := false;
  signal nup      : natural := 0;
  signal prompt   : boolean := false;
  signal first_c  : boolean := false;
  signal grab     : boolean := false;
  signal grabbed  : boolean := false;
  shared variable transcript : line;
  signal scl, sda : std_logic;
  signal rtc_sda  : std_logic := '1';
  type regs_t is array (0 to 18) of std_logic_vector(7 downto 0);
  signal regs : regs_t := (x"56", x"34", x"12", x"01", x"25", x"12", x"19", others => x"00");
begin
  clk <= not clk after 10 ns when not done;

  dut : entity work.sbc65_c25_top
    generic map (CLK_HZ => CLK_HZ, CPU_DIV => 24, BAUD => BAUD)
    port map (clk50 => clk, key0_n => key0_n, led_n => led_n,
              uart_txd => txd, uart_rxd => rxd,
              vga_hs_n => hs_n, vga_vs_n => vs_n,
              vga_r => vr, vga_g => vg, vga_b => vb,
              ps2_clk => kclk, ps2_data => kdat,
              dram_clk => dclk, dram_cke => dcke, dram_cs_n => dcs_n,
              dram_ras_n => dras_n, dram_cas_n => dcas_n, dram_we_n => dwe_n,
              dram_ba => dba, dram_addr => daddr, dram_ldqm => dldqm,
              dram_udqm => dudqm, dram_dq => ddq,
              sd_cs => sd_cs, sd_clk => sd_clk, sd_mosi => sd_mosi,
              sd_miso => sd_miso, sd_cd => sd_cd,
              i2c_scl => scl, i2c_sda => sda,
              eth_rx_clk => '0', eth_rx_dv => '0', eth_rx_er => '0',
              eth_rxd => "0000", eth_tx_clk => '0', eth_tx_en => open,
              eth_tx_er => open, eth_txd => open, eth_gtx_clk => open,
              eth_mdc => open, eth_mdio => open, eth_rst_n => open);

  -- the DS3231: pull-ups and a simple I2C slave at address $68
  scl <= 'H';
  sda <= 'H';
  sda <= '0' when rtc_sda = '0' else 'Z';
  rtc : process
    variable b : std_logic_vector(7 downto 0);
    variable st : natural;        -- 0 byte, 1 start, 2 stop
    variable ptr : natural := 0;
    variable mack : boolean;
    procedure get_byte is
      variable v : std_logic;
    begin
      st := 0;
      for i in 7 downto 0 loop
        wait until to_x01(scl) = '1';
        v := to_x01(sda);
        wait until to_x01(scl) = '0' or sda'event;
        if to_x01(scl) = '1' then
          if to_x01(sda) = '0' then st := 1; else st := 2; end if;
          return;
        end if;
        b(i) := v;
      end loop;
    end procedure;
    procedure ack is
    begin
      rtc_sda <= '0';
      wait until to_x01(scl) = '1';
      wait until to_x01(scl) = '0';
      rtc_sda <= '1';
    end procedure;
  begin
    wait until to_x01(sda) = '0' and to_x01(scl) = '1';     -- START
    loop
      get_byte;
      exit when st = 2;
      next when st = 1;
      exit when b(7 downto 1) /= "1101000";
      ack;
      if b(0) = '0' then                                    -- write
        get_byte;
        exit when st = 2;
        next when st = 1;
        ptr := to_integer(unsigned(b));
        ack;
        loop
          get_byte;
          exit when st /= 0;
          regs(ptr) <= b;
          report "RTC reg " & integer'image(ptr) & " = " & integer'image(to_integer(unsigned(b)));
          ptr := ptr + 1;
          ack;
        end loop;
        exit when st = 2;
        -- st = 1: a repeated start, read the address again
      else                                                  -- read
        loop
          for i in 7 downto 0 loop
            rtc_sda <= regs(ptr)(i);
            wait until to_x01(scl) = '1';
            wait until to_x01(scl) = '0';
          end loop;
          rtc_sda <= '1';
          wait until to_x01(scl) = '1';
          mack := to_x01(sda) = '0';
          wait until to_x01(scl) = '0';
          ptr := ptr + 1;
          exit when not mack;
        end loop;
        exit;
      end if;
    end loop;
  end process;

  card : entity work.sd_model
    generic map (IMAGE => "card.img", BLOCKS => 5248)
    port map (cs => sd_cs, sclk => sd_clk, mosi => sd_mosi, miso => sd_miso,
              nreads => nrd, nwrites => nwr);

  mem : entity work.sdram_model
    port map (clk => dclk, cke => dcke, cs_n => dcs_n, ras_n => dras_n,
              cas_n => dcas_n, we_n => dwe_n, ba => dba, addr => daddr,
              ldqm => dldqm, udqm => dudqm, dq => ddq,
              nerr => sderr, nwr => sdwr, nrd => sdrd);

  -- the SD card LED follows the card select
  process (led_n)
  begin
    if led_n = '0' then sd_sel_seen <= true; end if;
    assert led_n = sd_cs or sd_cs = 'Z' report "LED does not follow CS" severity error;
  end process;

  -- decode serial TX
  rx_mon : process
    variable b : std_logic_vector(7 downto 0);
    variable colons : natural := 0;
  begin
    wait until txd = '0';
    wait for BIT_T * 1.5;
    for i in 0 to 7 loop
      b(i) := txd;
      wait for BIT_T;
    end loop;
    assert txd = '1' report "framing error on TX" severity error;
    if b = x"2A" then stars <= stars + 1; end if;  -- '*' = DOS prompt
    if b = x"3A" then
      colons := colons + 1;
      if colons = 1 then first_c <= true; end if;
      if colons = 5 then prompt <= true; end if;   -- F10 reset re-prints 1 colon
    end if;
    if b = x"0A" then
      writeline(output, transcript);
    elsif b /= x"0D" then
      write(transcript, character'val(to_integer(unsigned(b))));
    end if;
  end process;

  -- VGA sync timing: line 32 us (1600 clocks), sync 3.84 us; frame
  -- 525 lines, vertical sync 2 lines
  hmon : process
    variable t0, t1, tp : time := 0 ns;
    variable n : natural := 0;
  begin
    wait until falling_edge(hs_n);
    t0 := now;
    wait until rising_edge(hs_n);
    t1 := now;
    if n = 100 then
      assert t1 - t0 = 3840 ns report "hsync width " & time'image(t1 - t0) severity error;
      assert t0 - tp = 32 us report "line period " & time'image(t0 - tp) severity error;
      report "VGA: hsync " & time'image(t1 - t0) & ", line " & time'image(t0 - tp);
    end if;
    tp := t0;
    n := n + 1;
  end process;
  vmon : process
    variable t0, t1, tp : time := 0 ns;
    variable n : natural := 0;
  begin
    wait until falling_edge(vs_n);
    t0 := now;
    wait until rising_edge(vs_n);
    t1 := now;
    if n = 2 then
      assert t1 - t0 = 64 us report "vsync width " & time'image(t1 - t0) severity error;
      assert t0 - tp = 16800 us report "frame period " & time'image(t0 - tp) severity error;
      report "VGA: vsync " & time'image(t1 - t0) & ", frame " & time'image(t0 - tp);
    end if;
    tp := t0;
    n := n + 1;
  end process;

  -- frame grabber: 640 x 480, one sample per pixel (green, 0-63)
  grabber : process
    file f : text;
    variable l : line;
  begin
    wait until grab;
    wait until rising_edge(vs_n);
    -- 33 back-porch lines, then the picture
    for i in 1 to 33 loop wait until rising_edge(hs_n); end loop;
    file_open(f, "vga.pgm", write_mode);
    write(l, string'("P2 640 480 63")); writeline(f, l);
    for y in 0 to 479 loop
      wait until rising_edge(hs_n);
      wait for 48 * 40 ns;                 -- 48 px back porch
      wait for 20 ns;                      -- middle of the pixel
      for x in 0 to 639 loop
        write(l, integer'image(to_integer(unsigned(vg))));
        write(l, string'(" "));
        wait for 40 ns;
      end loop;
      writeline(f, l);
    end loop;
    file_close(f);
    grabbed <= true;
    wait;
  end process;

  stim : process
    procedure send(c : character) is
      variable b : std_logic_vector(7 downto 0);
    begin
      b := std_logic_vector(to_unsigned(character'pos(c), 8));
      rxd <= '0'; wait for BIT_T;
      for i in 0 to 7 loop rxd <= b(i); wait for BIT_T; end loop;
      rxd <= '1'; wait for 300 us;
    end procedure;
    procedure typeln(t : string) is
    begin
      for i in t'range loop send(t(i)); end loop;
      send(CR);
    end procedure;
  begin
    wait until first_c for 1000 ms;        -- "Choose:" (no MENU file: the ROM table)
    wait for 200 us;
    send('D');
    wait until stars = 1 for 900 ms;
    wait for 200 us;
    typeln("MO D R");
    wait until stars = 2 for 900 ms;
    wait for 200 us;
    typeln("SE D");
    wait until stars = 3 for 900 ms;
    wait for 200 us;
    typeln("MF 4000 41FF 5A");
    wait until stars = 4 for 900 ms;
    wait for 200 us;
    typeln("MS 4000 41FF T");
    wait until stars = 5 for 900 ms;
    wait for 200 us;
    typeln("DI");
    wait until stars = 6 for 900 ms;
    wait for 200 us;
    typeln("MF 4000 41FF 00");
    wait until stars = 7 for 900 ms;
    wait for 200 us;
    typeln("ML T");
    wait until stars = 8 for 900 ms;
    wait for 200 us;
    typeln("MD 4000 400F");
    wait until stars = 9 for 900 ms;
    wait for 200 us;
    typeln("MO D 3");
    wait until stars = 10 for 900 ms;
    wait for 200 us;
    typeln("DI");
    wait until stars = 11 for 900 ms;
    wait for 200 us;
    typeln("MF 4000 7FFF A5");
    wait until stars = 12 for 1000 ms;
    wait for 200 us;
    typeln("MD 7FF0 8007");
    wait until stars = 13 for 900 ms;
    wait for 200 us;
    grab <= true;
    wait until grabbed for 100 ms;
    report "SDRAM: " & integer'image(sdwr) & " writes, " & integer'image(sdrd) &
           " reads, " & integer'image(sderr) & " timing errors";
    assert sd_sel_seen report "SD card LED never lit" severity error;
    done <= true;
    wait;
  end process;
end architecture;
