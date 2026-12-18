-- tb_c25_net: the 10CL025 build on the network. The real ROM and DOS load
-- NET65 from the card (MR NET65, card image made by net_sys.py), then a
-- pretend PHY feeds in the frames in net_in.txt (an ARP question and pings,
-- made by net_sys.py) and writes what the SBC sends to net_out.txt, which
-- net_sys.py checks. So this runs NET65's code on the real 65C02 core
-- against eth_mii.vhd.
-- Uses a 2 MHz CPU and a fast baud rate so the simulation finishes sooner.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_c25_net is
end entity;

architecture sim of tb_c25_net is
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
  -- the PHY side
  signal eclk     : std_logic := '0';
  signal e_rxdv   : std_logic := '0';
  signal e_rxd    : std_logic_vector(3 downto 0) := "0000";
  signal e_txen   : std_logic;
  signal e_txd    : std_logic_vector(3 downto 0);
  signal e_mdio   : std_logic;
  signal menu_seen : boolean := false;
  signal ask_seen  : boolean := false;
  signal ntx      : natural := 0;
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
              eth_rx_clk => eclk, eth_rx_dv => e_rxdv, eth_rx_er => '0',
              eth_rxd => e_rxd, eth_tx_clk => eclk, eth_tx_en => e_txen,
              eth_tx_er => open, eth_txd => e_txd, eth_gtx_clk => open,
              eth_mdc => open, eth_mdio => e_mdio, eth_rst_n => open);
  eclk   <= not eclk after 20 ns when not done;   -- 25 MHz: 100 Mbit/s
  e_mdio <= 'H';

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
    generic map (IMAGE => "netcard.img", BLOCKS => 5248)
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
    variable last4 : std_logic_vector(31 downto 0) := (others => '0');
  begin
    wait until txd = '0';
    wait for BIT_T * 1.5;
    for i in 0 to 7 loop
      b(i) := txd;
      wait for BIT_T;
    end loop;
    assert txd = '1' report "framing error on TX" severity error;
    if b = x"2A" then stars <= stars + 1; end if;  -- '*' = DOS prompt
    last4 := last4(23 downto 0) & b;
    if last4 = x"51554954" then menu_seen <= true; end if;   -- "QUIT"
    if last4(23 downto 0) = x"293A20" then ask_seen <= true; end if; -- "): "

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

  -- what the SBC sends: one frame per line (no preamble, no checksum
  -- check here: net_sys.py does that)
  txcap : process
    file f : text open write_mode is "net_out.txt";
    variable l : line;
    variable lo : std_logic_vector(3 downto 0);
    variable half : boolean;
  begin
    loop
      wait until rising_edge(eclk) and e_txen = '1';
      half := false;
      while e_txen = '1' loop
        if not half then lo := e_txd; else hwrite(l, e_txd & lo); end if;
        half := not half;
        wait until rising_edge(eclk);
      end loop;
      writeline(f, l);
      ntx <= ntx + 1;
    end loop;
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
    file ff : text;
    variable fl : line;
    variable ch : character;
    variable v : std_logic_vector(7 downto 0);
    variable n, k : natural;
    function hexval (c : character) return natural is
    begin
      if c >= '0' and c <= '9' then return character'pos(c) - 48; end if;
      return character'pos(c) - 87;
    end function;
  begin
    wait until first_c for 1000 ms;
    wait for 200 us;
    send('D');
    wait until stars = 1 for 900 ms;
    wait for 30 ms;                         -- (the DOS drops keys typed at once)
    typeln("MR NET65");
    wait until ask_seen for 3000 ms;        -- its address question
    assert ask_seen report "NET65 did not start" severity failure;
    wait for 1 ms;
    send(CR);                               -- keep 192.168.0.65
    wait until menu_seen for 900 ms;
    assert menu_seen report "NET65 menu not seen" severity failure;
    wait for 2 ms;
    -- feed in the frames (preamble, SFD, the bytes with their checksum)
    file_open(ff, "net_in.txt", read_mode);
    k := 0;
    while not endfile(ff) loop
      readline(ff, fl);
      n := fl'length / 2;
      wait until rising_edge(eclk);
      for i in 1 to 15 loop e_rxdv <= '1'; e_rxd <= "0101"; wait until rising_edge(eclk); end loop;
      e_rxd <= "1101"; wait until rising_edge(eclk);
      for i in 0 to n - 1 loop
        read(fl, ch); v(7 downto 4) := std_logic_vector(to_unsigned(hexval(ch), 4));
        read(fl, ch); v(3 downto 0) := std_logic_vector(to_unsigned(hexval(ch), 4));
        e_rxd <= v(3 downto 0); wait until rising_edge(eclk);
        e_rxd <= v(7 downto 4); wait until rising_edge(eclk);
      end loop;
      e_rxdv <= '0'; e_rxd <= "0000";
      k := k + 1;
      wait until ntx = k for 30 ms;         -- its answer
      report "frame " & integer'image(k) & " in, " & integer'image(ntx) & " out";
      wait for 3 ms;
    end loop;
    file_close(ff);
    wait for 5 ms;
    report "NET SYSTEM TEST: " & integer'image(k) & " frames in, " &
           integer'image(ntx) & " frames out (net_sys.py check)";
    done <= true;
    wait;
  end process;
end architecture;
