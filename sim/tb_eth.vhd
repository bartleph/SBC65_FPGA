-- tb_eth.vhd - testbench for eth_mii.vhd
--   (the frames go to the CPU: $C0FF bit 1 is set first)
--   1. sends a short frame (padded to 60) and writes what went out on the
--      wire to tx_out.txt (tb_eth.py checks its checksum with zlib);
--      the wire is looped back, so the frame (a broadcast) also arrives
--   2. feeds in the frames in rx_frames.txt (made by tb_eth.py): good and
--      ours, bad checksum, someone else's, broadcast, one too many
--   3. decodes the MDIO set-up writes
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_eth is
end entity;

architecture sim of tb_eth is
  signal clk    : std_logic := '0';
  signal eclk   : std_logic := '0';
  signal cs, wr, rd : std_logic := '0';
  signal a, ra  : std_logic_vector(3 downto 0) := x"0";
  signal din    : std_logic_vector(7 downto 0) := x"00";
  signal dout   : std_logic_vector(7 downto 0);
  signal rx_dv, rx_er : std_logic := '0';
  signal rxd    : std_logic_vector(3 downto 0) := "0000";
  signal tx_en  : std_logic;
  signal txd    : std_logic_vector(3 downto 0);
  signal mdc, mdio, phy_rst_n : std_logic;
  signal loop_on : std_logic := '1';
  signal inj_dv : std_logic := '0';
  signal inj_d  : std_logic_vector(3 downto 0) := "0000";
  signal done   : boolean := false;
  signal errors : integer := 0;
begin
  clk  <= not clk after 10 ns when not done;    -- 50 MHz
  eclk <= not eclk after 20 ns when not done;   -- 25 MHz (TXCLK = RXCLK)
  mdio <= 'H';

  -- the PHY: its RX lines follow our TX (loopback) or the injector
  process (eclk)
  begin
    if rising_edge(eclk) then
      if loop_on = '1' then
        rx_dv <= tx_en; rxd <= txd;
      else
        rx_dv <= inj_dv; rxd <= inj_d;
      end if;
    end if;
  end process;

  dut : entity work.eth_mii
    generic map (RST_BITS => 4, WAIT_BITS => 6, MDC_BITS => 1)
    port map (clk => clk, rst => '0', cs => cs, wr => wr, a => a, din => din,
              rd => rd, ra => ra, dout => dout,
              con_valid => '0', con_data => x"00", tn_valid => open,
              tn_data => open, tn_ack => '0',
              rx_clk => eclk, rx_dv => rx_dv, rx_er => rx_er, rxd => rxd,
              tx_clk => eclk, tx_en => tx_en, txd => txd,
              mdc => mdc, mdio => mdio, phy_rst_n => phy_rst_n);

  -- record what goes out on the wire
  process
    file f : text open write_mode is "tx_out.txt";
    variable l : line;
    variable lo : std_logic_vector(3 downto 0);
    variable half : boolean;
  begin
    wait until rising_edge(eclk) and tx_en = '1';
    half := false;
    while tx_en = '1' loop
      if not half then lo := txd; else
        hwrite(l, txd & lo);
      end if;
      half := not half;
      wait until rising_edge(eclk);
    end loop;
    writeline(f, l);
    wait;
  end process;

  -- MDIO: take MDIO on MDC rising edges, print the writes
  process
    variable bits : std_logic_vector(63 downto 0);
    variable n : integer := 0;
    variable l : line;
  begin
    while n < 64 * 4 loop
      wait until rising_edge(mdc);
      bits := bits(62 downto 0) & to_x01(mdio);
      n := n + 1;
      if n mod 64 = 0 then
        write(l, string'("MDIO: phy "));
        write(l, to_integer(unsigned(bits(27 downto 23))));
        write(l, string'(" reg "));
        write(l, to_integer(unsigned(bits(22 downto 18))));
        write(l, string'(" data "));
        hwrite(l, bits(15 downto 0));
        if bits(63 downto 28) /= x"FFFFFFFF5" then
          write(l, string'("  BAD FRAME"));
        end if;
        writeline(output, l);
      end if;
    end loop;
    wait;
  end process;

  stim : process
    variable l : line;
    file ff : text;
    variable fl : line;
    variable ch : character;
    variable bytes : integer;
    type byte_arr is array (0 to 2047) of std_logic_vector(7 downto 0);
    variable fb : byte_arr;
    variable flen : integer;
    variable v : std_logic_vector(7 downto 0);
    variable st : std_logic_vector(7 downto 0);
    variable len : integer;

    procedure wreg (r : integer; d : integer) is
    begin
      wait until rising_edge(clk);
      a <= std_logic_vector(to_unsigned(r, 4)); din <= std_logic_vector(to_unsigned(d, 8));
      wr <= '1'; cs <= '1';
      wait until rising_edge(clk);
      wr <= '0'; cs <= '0';
    end procedure;

    procedure rreg (r : integer; d : out std_logic_vector(7 downto 0)) is
    begin
      wait until rising_edge(clk);
      ra <= std_logic_vector(to_unsigned(r, 4)); cs <= '1';
      wait until rising_edge(clk);
      cs <= '0';
      rd <= '1';
      wait for 5 ns;             -- (as the top level: the data is taken at
      d := dout;                 --  the end of this clock, with the side effects)
      wait until rising_edge(clk);
      rd <= '0';
    end procedure;

    procedure check (msg : string; ok : boolean) is
      variable l : line;
    begin
      write(l, msg);
      if ok then write(l, string'(": ok")); else
        write(l, string'(": FAILED")); errors <= errors + 1;
      end if;
      writeline(output, l);
    end procedure;

    function hexval (c : character) return integer is
    begin
      if c >= '0' and c <= '9' then return character'pos(c) - 48; end if;
      return character'pos(c) - 87;
    end function;

    -- read one received frame, compare with fb(0..n-1)
    procedure read_frame (n : integer; msg : string) is
      variable good : boolean := true;
    begin
      rreg(4, v); len := to_integer(unsigned(v));
      rreg(5, v); len := len + 256 * to_integer(unsigned(v));
      check(msg & " length " & integer'image(len), len = n);
      wreg(1, 0); wreg(2, 0);
      for i in 0 to n - 1 loop
        rreg(3, v);
        if v /= fb(i) then good := false; end if;
      end loop;
      check(msg & " data", good);
      wreg(0, 1);                               -- finished with it
    end procedure;

    procedure inject (lineno : integer) is
      variable d : std_logic_vector(7 downto 0);
    begin
      -- fb(0 .. flen-1) = the frame without its checksum
      for i in 1 to 15 loop
        wait until rising_edge(eclk); inj_dv <= '1'; inj_d <= "0101";
      end loop;
      wait until rising_edge(eclk); inj_d <= "1101";
      for i in 0 to bytes - 1 loop
        wait until rising_edge(eclk); inj_d <= fb(i)(3 downto 0);
        wait until rising_edge(eclk); inj_d <= fb(i)(7 downto 4);
      end loop;
      wait until rising_edge(eclk); inj_dv <= '0';
      for i in 1 to 30 loop wait until rising_edge(eclk); end loop;
      wait for 10 us;                          -- (the engine looks at it first)
    end procedure;

  begin
    wait for 1 us;
    -- MAC address readback and ID
    rreg(15, v); check("ID $45", v = x"45");
    rreg(9, v);  check("MAC byte 0 = 02", v = x"02");
    wreg(15, 2);                                 -- frames to the CPU, please

    ---------------------------------------------------------- 1. send
    -- frame: broadcast, src 02:65:02:00:00:01, type 0800, 6 bytes payload
    wreg(1, 0); wreg(2, 16#80#);
    for i in 0 to 5 loop fb(i) := x"FF"; end loop;
    fb(6) := x"02"; fb(7) := x"65"; fb(8) := x"02"; fb(9) := x"00"; fb(10) := x"00"; fb(11) := x"41";
    fb(12) := x"08"; fb(13) := x"00";
    for i in 14 to 19 loop fb(i) := std_logic_vector(to_unsigned(i * 7, 8)); end loop;
    for i in 20 to 59 loop fb(i) := x"00"; end loop;
    for i in 0 to 19 loop wreg(3, to_integer(unsigned(fb(i)))); end loop;
    wreg(6, 20); wreg(7, 0);
    wreg(0, 2);                                  -- send
    rreg(0, st); check("sending flag set", st(1) = '1');
    for i in 1 to 400 loop
      rreg(0, st);
      exit when st(1) = '0';
    end loop;
    check("sending finished", st(1) = '0');
    -- the looped-back frame (broadcast) has arrived?
    for i in 1 to 50 loop rreg(0, st); exit when st(0) = '1'; end loop;
    check("looped frame received", st(0) = '1');
    read_frame(60, "looped frame");
    rreg(0, st); check("no frame waiting now", st(0) = '0');

    ---------------------------------------------------------- 2. receive
    loop_on <= '0';
    file_open(ff, "rx_frames.txt", read_mode);
    for k in 1 to 5 loop
      readline(ff, fl);
      bytes := fl'length / 2;
      for i in 0 to bytes - 1 loop
        read(fl, ch); v(7 downto 4) := std_logic_vector(to_unsigned(hexval(ch), 4));
        read(fl, ch); v(3 downto 0) := std_logic_vector(to_unsigned(hexval(ch), 4));
        fb(i) := v;
      end loop;
      flen := bytes - 4;
      inject(k);
      rreg(0, st);
      case k is
        when 1 => check("frame 1 (ours) kept", st(0) = '1');
                  read_frame(flen, "frame 1");
        when 2 => check("frame 2 (bad checksum) dropped", st(0) = '0');
        when 3 => check("frame 3 (not ours) dropped", st(0) = '0');
        when 4 => check("frame 4 (broadcast) kept", st(0) = '1');
                  -- leave it: slot 1 of 2 used
        when others => null;
      end case;
    end loop;
    file_close(ff);
    -- frame 5 went into the second slot; send frame 5 again: both full
    file_open(ff, "rx_frames.txt", read_mode);
    for k in 1 to 5 loop readline(ff, fl); end loop;
    bytes := fl'length / 2;
    for i in 0 to bytes - 1 loop
      read(fl, ch); v(7 downto 4) := std_logic_vector(to_unsigned(hexval(ch), 4));
      read(fl, ch); v(3 downto 0) := std_logic_vector(to_unsigned(hexval(ch), 4));
      fb(i) := v;
    end loop;
    inject(6);
    rreg(0, st); check("lost flag set when both slots full", st(3) = '1');
    rreg(0, st); check("lost flag cleared by reading", st(3) = '0');
    -- slot order: frame 4 first, then frame 5
    rreg(4, v); len := to_integer(unsigned(v)); rreg(5, v);
    len := len + 256 * to_integer(unsigned(v));
    check("first waiting is frame 4 (164 bytes)", len = 164);
    wreg(0, 1);
    read_frame(60, "frame 5");
    rreg(0, st); check("all read", st(0) = '0');

    ---------------------------------------------------------- 3. MDIO
    for i in 1 to 100 loop
      rreg(0, st); exit when st(2) = '1';
      wait for 10 us;
    end loop;
    check("PHY set-up done", st(2) = '1');
    check("PHY out of reset", phy_rst_n = '1');

    if errors = 0 then
      report "ALL ETHERNET TESTS PASSED";
    else
      report integer'image(errors) & " ETHERNET TESTS FAILED" severity error;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
