-- tb_c25_telnet: the 10CL025 build as a telnet server. The real ROM boots
-- to the DOS prompt; then this testbench, as the PC, pings it (answered by
-- the hardware, no program loaded), connects to port 23, and types a DOS
-- command in the "telnet window". The DOS's echo of it and its answer must
-- come back over the connection: so the console tap, the ACIA's second
-- input and the TCP engine all work together with the real CPU and DOS.
-- Every frame sent goes to c25_telnet_out.txt for tb_telnet.py to check.
-- Uses a 2 MHz CPU and a fast baud rate so the simulation finishes sooner.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_c25_telnet is
end entity;

architecture sim of tb_c25_telnet is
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
  type bytes_t is array (0 to 1599) of std_logic_vector(7 downto 0);
  shared variable last : bytes_t;          -- the frame being looked at
  shared variable last_len : natural;
  type q_t is array (0 to 15) of bytes_t;
  shared variable q : q_t;                 -- the frames sent, in order
  shared variable seen : natural := 0;     -- how many the testbench has taken

  constant PC_MAC : bytes_t := (x"00", x"11", x"22", x"33", x"44", x"55", others => x"00");
  constant PC_IP  : bytes_t := (x"C0", x"A8", x"00", x"0A", others => x"00");  -- 192.168.0.10
  constant ME_IP  : bytes_t := (x"C0", x"A8", x"00", x"41", others => x"00");  -- 192.168.0.65

  function crc4 (c : std_logic_vector(31 downto 0); d : std_logic_vector(3 downto 0))
    return std_logic_vector is
    variable r : std_logic_vector(31 downto 0) := c;
  begin
    for i in 0 to 3 loop
      if (r(0) xor d(i)) = '1' then
        r := ('0' & r(31 downto 1)) xor x"EDB88320";
      else
        r := '0' & r(31 downto 1);
      end if;
    end loop;
    return r;
  end function;

  -- internet checksum of f(o .. o+n-1) plus 'init', ready to store
  function cks (f : bytes_t; o, n : natural; init : natural) return natural is
    variable s : natural := init;
  begin
    for i in 0 to n - 1 loop
      if i mod 2 = 0 then s := s + 256 * to_integer(unsigned(f(o + i)));
      else s := s + to_integer(unsigned(f(o + i))); end if;
    end loop;
    while s > 65535 loop s := (s mod 65536) + s / 65536; end loop;
    return 65535 - s;
  end function;

  function b (n : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(n mod 256, 8));
  end function;

  function u32 (f : bytes_t; o : natural) return unsigned is
  begin
    return unsigned(f(o)) & unsigned(f(o + 1)) & unsigned(f(o + 2)) & unsigned(f(o + 3));
  end function;
  signal nframes : natural := 0;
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

  -- what the SBC sends: to 'last', and to c25_telnet_out.txt
  process
    file f : text open write_mode is "c25_telnet_out.txt";
    variable l : line;
    variable lo : std_logic_vector(3 downto 0);
    variable half : boolean;
    variable n : natural;
    variable fr : bytes_t;
  begin
    loop
      wait until rising_edge(eclk) and e_txen = '1';
      half := false;
      n := 0;
      while e_txen = '1' loop
        if not half then lo := e_txd; else
          fr(n) := e_txd & lo;
          hwrite(l, e_txd & lo);
          n := n + 1;
        end if;
        half := not half;
        wait until rising_edge(eclk);
      end loop;
      writeline(f, l);
      for i in 0 to n - 13 loop q(nframes mod 16)(i) := fr(i + 8); end loop;
      nframes <= nframes + 1;
    end loop;
  end process;

  stim : process
    variable fb : bytes_t;
    variable c : natural;
    variable iss, sack : unsigned(31 downto 0);
    variable seq : unsigned(31 downto 0) := x"000003E8";
    variable nf, dl : natural;
    variable ok : boolean;
    variable got : line;                 -- all the text that came over telnet
    variable l : line;
    variable errs : natural := 0;

    procedure check (msg : string; good : boolean) is
      variable l : line;
    begin
      write(l, msg);
      if good then write(l, string'(": ok")); else
        write(l, string'(": FAILED")); errs := errs + 1;
      end if;
      writeline(output, l);
    end procedure;

    procedure send_uart(c : character) is
      variable b : std_logic_vector(7 downto 0);
    begin
      b := std_logic_vector(to_unsigned(character'pos(c), 8));
      rxd <= '0'; wait for BIT_T;
      for i in 0 to 7 loop rxd <= b(i); wait for BIT_T; end loop;
      rxd <= '1'; wait for 300 us;
    end procedure;

    procedure send (n : natural) is
      variable crc : std_logic_vector(31 downto 0) := (others => '1');
      variable m : natural := n;
    begin
      if m < 60 then
        for i in n to 59 loop fb(i) := x"00"; end loop;
        m := 60;
      end if;
      for i in 0 to m - 1 loop
        crc := crc4(crc, fb(i)(3 downto 0));
        crc := crc4(crc, fb(i)(7 downto 4));
      end loop;
      crc := not crc;
      for i in 0 to 3 loop fb(m + i) := crc(8 * i + 7 downto 8 * i); end loop;
      wait until rising_edge(eclk);
      for i in 1 to 15 loop e_rxdv <= '1'; e_rxd <= "0101"; wait until rising_edge(eclk); end loop;
      e_rxd <= "1101"; wait until rising_edge(eclk);
      for i in 0 to m + 3 loop
        e_rxd <= fb(i)(3 downto 0); wait until rising_edge(eclk);
        e_rxd <= fb(i)(7 downto 4); wait until rising_edge(eclk);
      end loop;
      e_rxdv <= '0'; e_rxd <= "0000";
      for i in 1 to 30 loop wait until rising_edge(eclk); end loop;
    end procedure;

    procedure ip_hdr (p : natural; iplen : natural) is
      variable c : natural;
    begin
      fb(0) := x"02"; fb(1) := x"65"; fb(2) := x"02"; fb(3) := x"00"; fb(4) := x"00"; fb(5) := x"41";
      for i in 0 to 5 loop fb(6 + i) := PC_MAC(i); end loop;
      fb(12) := x"08"; fb(13) := x"00";
      fb(14) := x"45"; fb(15) := x"00"; fb(16) := b(iplen / 256); fb(17) := b(iplen);
      fb(18) := x"12"; fb(19) := x"34"; fb(20) := x"40"; fb(21) := x"00";
      fb(22) := x"80"; fb(23) := b(p); fb(24) := x"00"; fb(25) := x"00";
      for i in 0 to 3 loop fb(26 + i) := PC_IP(i); fb(30 + i) := ME_IP(i); end loop;
      c := cks(fb, 14, 20, 0);
      fb(24) := b(c / 256); fb(25) := b(c);
    end procedure;

    procedure tcp (sport : natural; flags : std_logic_vector(7 downto 0);
                   sq, ak : unsigned(31 downto 0); dlen : natural) is
      variable c, tl, ps : natural;
    begin
      tl := 20 + dlen;
      ip_hdr(6, 20 + tl);
      fb(34) := b(sport / 256); fb(35) := b(sport); fb(36) := x"00"; fb(37) := x"17";
      for i in 0 to 3 loop
        fb(38 + i) := std_logic_vector(sq(31 - 8 * i downto 24 - 8 * i));
        fb(42 + i) := std_logic_vector(ak(31 - 8 * i downto 24 - 8 * i));
      end loop;
      fb(46) := x"50"; fb(47) := flags;
      fb(48) := x"20"; fb(49) := x"00";
      fb(50) := x"00"; fb(51) := x"00"; fb(52) := x"00"; fb(53) := x"00";
      ps := 16#C0A8# + 16#000A# + 16#C0A8# + 16#0041# + 6 + tl;
      c := cks(fb, 34, tl, ps);
      fb(50) := b(c / 256); fb(51) := b(c);
      send(34 + tl);
    end procedure;

    procedure next_frame (t_us : natural; okk : out boolean) is
    begin
      if nframes = seen then
        wait until nframes /= seen for t_us * 1 us;
      end if;
      okk := nframes /= seen;
      if nframes /= seen then
        last := q(seen mod 16);
        seen := seen + 1;
      end if;
    end procedure;

    -- take the server's data segments for t_ms, acknowledging each one
    procedure collect (t_ms : natural) is
      variable t_end : time;
      variable okk : boolean;
    begin
      t_end := now + t_ms * 1 ms;
      while now < t_end loop
        next_frame(500, okk);
        if okk and last(23) = x"06" and (last(47) and x"08") = x"08" then
          dl := to_integer(unsigned(last(16)) & unsigned(last(17))) - 40;
          if u32(last, 38) = sack then
            for i in 0 to dl - 1 loop
              write(got, character'val(to_integer(unsigned(last(54 + i)))));
            end loop;
            sack := sack + dl;
          end if;
          tcp(50000, x"10", seq, sack, 0);
        end if;
      end loop;
    end procedure;

    impure function has (s : string) return boolean is
    begin
      if got = null then return false; end if;
      for i in got'low to got'high - s'length + 1 loop
        if got(i to i + s'length - 1) = s then return true; end if;
      end loop;
      return false;
    end function;

    constant CMD : string := "MD 4000 4007";
  begin
    wait until first_c for 1000 ms;
    wait for 200 us;
    send_uart('D');
    wait until stars = 1 for 900 ms;
    wait for 5 ms;
    report "at the DOS prompt: now over the network";

    -- ping, with nothing loaded: the hardware answers
    ip_hdr(1, 28 + 4);
    fb(34) := x"08"; fb(35) := x"00"; fb(36) := x"00"; fb(37) := x"00";
    fb(38) := x"AB"; fb(39) := x"CD"; fb(40) := x"00"; fb(41) := x"01";
    fb(42) := x"74"; fb(43) := x"65"; fb(44) := x"73"; fb(45) := x"74";
    c := cks(fb, 34, 12, 0); fb(36) := b(c / 256); fb(37) := b(c);
    send(46);
    next_frame(200, ok);
    check("ping answered (no program loaded)", ok and last(23) = x"01" and last(34) = x"00" and
          last(41) = x"01" and cks(last, 34, 12, 0) = 0);

    -- connect
    tcp(50000, x"02", seq, x"00000000", 0);
    next_frame(200, ok);
    iss := u32(last, 38);
    check("SYN ACK", ok and last(47) = x"12" and u32(last, 42) = seq + 1);
    seq := seq + 1;
    sack := iss + 1;
    tcp(50000, x"10", seq, sack, 0);
    collect(10);
    check("telnet options received", has(character'val(255) & character'val(251) & character'val(1)));

    -- type the command a key at a time, as Tera Term sends it (one segment
    -- per key), then RETURN as CR NUL. (Typed all at once, the DOS loses
    -- every other key: while echoing one it reads the next as its Ctrl-C
    -- check. The same happens when pasting into the serial port.)
    for i in CMD'range loop
      fb(54) := b(character'pos(CMD(i)));
      tcp(50000, x"18", seq, sack, 1);
      seq := seq + 1;
      collect(3);
    end loop;
    fb(54) := x"0D"; fb(55) := x"00";
    tcp(50000, x"18", seq, sack, 2);
    seq := seq + 2;
    collect(80);
    check("the DOS echoed the command over telnet", has(CMD));
    check("and its answer came back (the dump of $4000)", has("4000"));
    check("and the prompt", has("A*"));
    -- show what came
    write(l, string'("--- over telnet: "));
    writeline(output, l);
    for i in got'range loop
      if got(i) = LF then
        writeline(output, l);
      elsif got(i) >= ' ' and got(i) <= '~' then
        write(l, got(i));
      end if;
    end loop;
    writeline(output, l);
    -- the USB serial port saw it too (the transcript)
    if errs = 0 then
      report "ALL C25 TELNET CHECKS PASSED";
    else
      report integer'image(errs) & " C25 TELNET CHECKS FAILED" severity error;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
