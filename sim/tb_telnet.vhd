-- tb_telnet.vhd - the telnet engine in eth_mii.vhd, with this testbench as
-- the PC: it builds real frames (Ethernet CRC, IP and TCP checksums worked
-- out here) and reads what the engine sends back. Every frame sent is also
-- written to telnet_out.txt, and tb_telnet.py checks all their checksums
-- separately (with zlib and its own sums).
--   ARP and ping answered by the hardware; nothing reaches the CPU while it
--   has not asked for frames; connect (SYN with an MSS option); the telnet
--   options sent first; console output sent; typed data (with telnet option
--   talk and CR LF) arrives at the console as plain bytes; data not
--   acknowledged is sent again; a lot of output in 512-byte segments; a stray segment gets a reset; the client
--   closes (FIN); a new connection after that.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_telnet is
end entity;

architecture sim of tb_telnet is
  signal clk    : std_logic := '0';
  signal eclk   : std_logic := '0';
  signal cs, wr, rd : std_logic := '0';
  signal a, ra  : std_logic_vector(3 downto 0) := x"0";
  signal din    : std_logic_vector(7 downto 0) := x"00";
  signal dout   : std_logic_vector(7 downto 0);
  signal con_valid : std_logic := '0';
  signal con_data  : std_logic_vector(7 downto 0) := x"00";
  signal tn_valid  : std_logic;
  signal tn_data   : std_logic_vector(7 downto 0);
  signal tn_ack    : std_logic := '0';
  signal tn_break  : std_logic;
  signal breaks    : natural := 0;
  signal rx_dv  : std_logic := '0';
  signal rxd    : std_logic_vector(3 downto 0) := "0000";
  signal tx_en  : std_logic;
  signal txd    : std_logic_vector(3 downto 0);
  signal mdc, mdio, phy_rst_n : std_logic;
  signal done   : boolean := false;
  signal errors : integer := 0;
  signal nframes : natural := 0;

  type bytes_t is array (0 to 1599) of std_logic_vector(7 downto 0);
  shared variable last : bytes_t;          -- the frame being looked at
  shared variable last_len : natural;
  type q_t is array (0 to 15) of bytes_t;
  shared variable q : q_t;                 -- the frames sent, in order
  shared variable seen : natural := 0;     -- how many the testbench has taken
  shared variable typed : line;            -- what reached the console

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
begin
  clk  <= not clk after 10 ns when not done;    -- 50 MHz
  eclk <= not eclk after 20 ns when not done;   -- 25 MHz
  mdio <= 'H';

  dut : entity work.eth_mii
    generic map (RST_BITS => 4, WAIT_BITS => 6, MDC_BITS => 1,
                 RTO_BITS => 15, CO_BITS => 10)
    port map (clk => clk, rst => '0', cs => cs, wr => wr, a => a, din => din,
              rd => rd, ra => ra, dout => dout,
              con_valid => con_valid, con_data => con_data,
              tn_valid => tn_valid, tn_data => tn_data, tn_ack => tn_ack,
              tn_break => tn_break,
              rx_clk => eclk, rx_dv => rx_dv, rx_er => '0', rxd => rxd,
              tx_clk => eclk, tx_en => tx_en, txd => txd,
              mdc => mdc, mdio => mdio, phy_rst_n => phy_rst_n);

  -- the console takes every typed byte at once
  process (clk)
  begin
    if rising_edge(clk) then
      if tn_break = '1' then breaks <= breaks + 1; end if;
      tn_ack <= '0';
      if tn_valid = '1' and tn_ack = '0' then
        tn_ack <= '1';
        write(typed, character'val(to_integer(unsigned(tn_data))));
      end if;
    end if;
  end process;

  -- what the engine sends: to 'last', and to telnet_out.txt
  process
    file f : text open write_mode is "telnet_out.txt";
    variable l : line;
    variable lo : std_logic_vector(3 downto 0);
    variable half : boolean;
    variable n : natural;
    variable fr : bytes_t;
  begin
    loop
      wait until rising_edge(eclk) and tx_en = '1';
      half := false;
      n := 0;
      while tx_en = '1' loop
        if not half then lo := txd; else
          fr(n) := txd & lo;
          hwrite(l, txd & lo);
          n := n + 1;
        end if;
        half := not half;
        wait until rising_edge(eclk);
      end loop;
      writeline(f, l);
      -- drop the preamble (8) and the checksum (4)
      for i in 0 to n - 13 loop q(nframes mod 16)(i) := fr(i + 8); end loop;
      nframes <= nframes + 1;
    end loop;
  end process;

  stim : process
    variable fb : bytes_t;
    variable v : std_logic_vector(7 downto 0);
    variable st : std_logic_vector(7 downto 0);
    variable c : natural;
    variable iss, sack : unsigned(31 downto 0);
    variable seq : unsigned(31 downto 0) := x"000003E8";   -- the PC's: 1000
    variable nf : natural;
    variable ok, okb : boolean;
    variable l : line;
    variable dl, maxseg : natural := 0;

    procedure check (msg : string; good : boolean) is
      variable l : line;
    begin
      write(l, msg);
      if good then write(l, string'(": ok")); else
        write(l, string'(": FAILED")); errors <= errors + 1;
      end if;
      writeline(output, l);
    end procedure;

    procedure wreg (r : integer; d : integer) is
    begin
      wait until rising_edge(clk);
      a <= std_logic_vector(to_unsigned(r, 4)); din <= b(d);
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

    -- send fb(0 .. n-1) on the wire, with its CRC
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
      for i in 1 to 15 loop rx_dv <= '1'; rxd <= "0101"; wait until rising_edge(eclk); end loop;
      rxd <= "1101"; wait until rising_edge(eclk);
      for i in 0 to m + 3 loop
        rxd <= fb(i)(3 downto 0); wait until rising_edge(eclk);
        rxd <= fb(i)(7 downto 4); wait until rising_edge(eclk);
      end loop;
      rx_dv <= '0'; rxd <= "0000";
      for i in 1 to 30 loop wait until rising_edge(eclk); end loop;
    end procedure;

    -- Ethernet + IP header for the PC -> SBC, protocol p, IP length iplen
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

    -- a TCP segment from port 'sport' with flags, data in fb(54 + opt ..)
    procedure tcp (sport : natural; flags : std_logic_vector(7 downto 0);
                   sq, ak : unsigned(31 downto 0); dlen : natural; opt : natural := 0) is
      variable c, tl, ps : natural;
    begin
      tl := 20 + opt + dlen;
      ip_hdr(6, 20 + tl);
      fb(34) := b(sport / 256); fb(35) := b(sport); fb(36) := x"00"; fb(37) := x"17";
      for i in 0 to 3 loop
        fb(38 + i) := std_logic_vector(sq(31 - 8 * i downto 24 - 8 * i));
        fb(42 + i) := std_logic_vector(ak(31 - 8 * i downto 24 - 8 * i));
      end loop;
      fb(46) := b((5 + opt / 4) * 16); fb(47) := flags;
      fb(48) := x"20"; fb(49) := x"00";                 -- window 8192
      fb(50) := x"00"; fb(51) := x"00"; fb(52) := x"00"; fb(53) := x"00";
      if opt = 4 then
        fb(54) := x"02"; fb(55) := x"04"; fb(56) := x"05"; fb(57) := x"B4";   -- MSS 1460
      end if;
      ps := 16#C0A8# + 16#000A# + 16#C0A8# + 16#0041# + 6 + tl;
      c := cks(fb, 34, tl, ps);
      fb(50) := b(c / 256); fb(51) := b(c);
      send(34 + tl);
    end procedure;

    -- the engine's next frame, into 'last' (waiting up to t_us microseconds)
    procedure next_frame (t_us : natural; got : out boolean) is
    begin
      if nframes = seen then
        wait until nframes /= seen for t_us * 1 us;
      end if;
      got := nframes /= seen;
      if nframes /= seen then
        last := q(seen mod 16);
        seen := seen + 1;
      end if;
    end procedure;

    impure function flags_are (f : std_logic_vector(7 downto 0)) return boolean is
    begin
      return last(12) = x"08" and last(13) = x"00" and last(23) = x"06" and last(47) = f;
    end function;

    impure function data_is (s : string) return boolean is
      variable dl : natural;
    begin
      dl := to_integer(unsigned(last(16)) & unsigned(last(17))) - 40;
      if dl /= s'length then return false; end if;
      for i in 0 to dl - 1 loop
        if last(54 + i) /= b(character'pos(s(s'low + i))) then return false; end if;
      end loop;
      return true;
    end function;

    procedure say (s : string) is      -- the CPU prints s on the console
    begin
      for i in s'range loop
        wait until rising_edge(clk);
        con_valid <= '1'; con_data <= b(character'pos(s(i)));
        wait until rising_edge(clk);
        con_valid <= '0';
        for k in 1 to 20 loop wait until rising_edge(clk); end loop;
      end loop;
    end procedure;

  begin
    wait for 2 us;

    ---------------------------------------------------------- ARP and ping
    fb(0 to 5) := (others => x"FF");
    for i in 0 to 5 loop fb(6 + i) := PC_MAC(i); fb(22 + i) := PC_MAC(i); fb(32 + i) := x"00"; end loop;
    fb(12) := x"08"; fb(13) := x"06";
    fb(14) := x"00"; fb(15) := x"01"; fb(16) := x"08"; fb(17) := x"00";
    fb(18) := x"06"; fb(19) := x"04"; fb(20) := x"00"; fb(21) := x"01";
    for i in 0 to 3 loop fb(28 + i) := PC_IP(i); fb(38 + i) := ME_IP(i); end loop;
    send(42);
    next_frame(50, ok);
    check("ARP answered by the hardware", ok and last(12) = x"08" and last(13) = x"06" and
          last(21) = x"02" and last(0) = x"00" and last(5) = x"55" and last(27) = x"41" and
          last(31) = x"41" and last(41) = x"0A");
    rreg(0, st);
    check("  ...and not given to the CPU", st(0) = '0');

    ip_hdr(1, 28 + 5);
    fb(34) := x"08"; fb(35) := x"00"; fb(36) := x"00"; fb(37) := x"00";
    fb(38) := x"AB"; fb(39) := x"CD"; fb(40) := x"00"; fb(41) := x"07";
    fb(42) := x"68"; fb(43) := x"65"; fb(44) := x"6C"; fb(45) := x"6C"; fb(46) := x"6F";
    c := cks(fb, 34, 13, 0); fb(36) := b(c / 256); fb(37) := b(c);
    send(47);
    next_frame(100, ok);
    check("ping answered by the hardware", ok and last(23) = x"01" and last(34) = x"00" and
          last(41) = x"07" and last(46) = x"6F" and last(33) = x"0A" and last(29) = x"41" and
          cks(last, 34, 13, 0) = 0 and cks(last, 14, 20, 0) = 0);

    -- the biggest ping (1472 bytes of data: a 1514-byte frame)
    ip_hdr(1, 1500);
    fb(34) := x"08"; fb(35) := x"00"; fb(36) := x"00"; fb(37) := x"00";
    fb(38) := x"AB"; fb(39) := x"CD"; fb(40) := x"00"; fb(41) := x"08";
    for i in 42 to 1513 loop fb(i) := b(i * 7); end loop;
    c := cks(fb, 34, 1480, 0); fb(36) := b(c / 256); fb(37) := b(c);
    send(1514);
    next_frame(300, ok);
    check("the biggest ping answered", ok and last(23) = x"01" and last(34) = x"00" and
          last(1513) = b(1513 * 7) and cks(last, 34, 1480, 0) = 0);

    -- a broadcast the CPU has not asked for: dropped
    fb(0 to 5) := (others => x"FF"); fb(12) := x"08"; fb(13) := x"99";
    send(60);
    wait for 5 us;
    rreg(0, st);
    check("a frame for the CPU is dropped while it has not asked", st(0) = '0');
    wreg(15, 2);                                     -- now it asks
    send(60);
    wait for 5 us;
    rreg(0, st);
    check("  ...and given to it when it has", st(0) = '1');
    -- the CPU stops asking with frames still waiting (both slots full):
    -- they must go, or the hardware hears nothing more (no ARP, ping, telnet)
    send(60);
    wait for 5 us;
    wreg(15, 0);
    wait for 1 us;
    rreg(0, st);
    check("frames still waiting go when the CPU stops asking", st(0) = '0');
    ip_hdr(1, 28 + 5);
    fb(34) := x"08"; fb(35) := x"00"; fb(36) := x"00"; fb(37) := x"00";
    fb(38) := x"AB"; fb(39) := x"CD"; fb(40) := x"00"; fb(41) := x"09";
    fb(42) := x"68"; fb(43) := x"65"; fb(44) := x"6C"; fb(45) := x"6C"; fb(46) := x"6F";
    c := cks(fb, 34, 13, 0); fb(36) := b(c / 256); fb(37) := b(c);
    send(47);
    next_frame(100, ok);
    check("  ...and a ping after them is answered", ok and last(23) = x"01" and last(34) = x"00" and
          last(41) = x"09");

    ---------------------------------------------------------- connect
    fb(54) := x"00";
    tcp(50000, x"02", seq, x"00000000", 0, 4);       -- SYN, with an MSS option
    next_frame(100, ok);
    iss := u32(last, 38);
    check("SYN: answered SYN ACK", ok and flags_are(x"12") and u32(last, 42) = seq + 1 and
          last(36) = x"C3" and last(37) = x"50" and last(35) = x"17");
    seq := seq + 1;
    sack := iss + 1;
    tcp(50000, x"10", seq, sack, 0);                 -- ACK: connected
    wait for 2 us;
    wreg(15, 16#80#); rreg(13, st); wreg(15, 0);
    check("connected (status bit)", st(0) = '1');
    next_frame(200, ok);
    check("telnet options first: WILL ECHO, WILL SGA, WILL BINARY, DO BINARY", ok and flags_are(x"18") and
          u32(last, 38) = sack and data_is(character'val(255) & character'val(251) & character'val(1) &
                                           character'val(255) & character'val(251) & character'val(3) &
                                           character'val(255) & character'val(251) & character'val(0) &
                                           character'val(255) & character'val(253) & character'val(0)));
    sack := sack + 12;
    tcp(50000, x"10", seq, sack, 0);

    ---------------------------------------------------------- console output
    say("A*HELLO" & CR & LF & character'val(255));
    next_frame(500, ok);
    check("console output sent: CR as CR NUL (not binary), $FF as IAC IAC", ok and flags_are(x"18") and
          u32(last, 38) = sack and
          data_is("A*HELLO" & CR & NUL & LF & character'val(255) & character'val(255)));
    sack := sack + 12;
    tcp(50000, x"10", seq, sack, 0);

    ---------------------------------------------------------- typing
    -- IAC DO ECHO, IAC WILL NAWS, a subnegotiation, then "AB" CR LF, "C" CR NUL
    fb(54) := x"FF"; fb(55) := x"FD"; fb(56) := x"01";
    fb(57) := x"FF"; fb(58) := x"FB"; fb(59) := x"1F";
    fb(60) := x"FF"; fb(61) := x"FA"; fb(62) := x"1F"; fb(63) := x"00"; fb(64) := x"50";
    fb(65) := x"FF"; fb(66) := x"F0";
    fb(67) := x"41"; fb(68) := x"42"; fb(69) := x"0D"; fb(70) := x"0A";
    fb(71) := x"43"; fb(72) := x"0D"; fb(73) := x"00"; fb(74) := x"FF"; fb(75) := x"FF";
    tcp(50000, x"18", seq, sack, 22);
    next_frame(200, ok);
    seq := seq + 22;
    check("typed data acknowledged", ok and flags_are(x"10") and u32(last, 42) = seq);
    wait for 2 us;
    check("typed bytes reach the console: A B CR C CR $FF", typed.all = "AB" & CR & "C" & CR & character'val(255));
    write(l, string'("  (console got " & integer'image(typed'length) & " bytes)"));
    writeline(output, l);

    -- the same segment again (a resend): acknowledged, not typed twice
    deallocate(typed);
    seq := seq - 22;
    tcp(50000, x"18", seq, sack, 22);
    next_frame(200, ok);
    seq := seq + 22;
    wait for 2 us;
    check("a repeated segment is not typed twice", ok and u32(last, 42) = seq and typed = null);

    check("typing (with $FF $FF) is no break", breaks = 0);

    ---------------------------------------------------------- break
    fb(54) := x"FF"; fb(55) := x"F3";              -- IAC BRK (Tera Term Alt+B)
    tcp(50000, x"18", seq, sack, 2);
    next_frame(200, ok);
    seq := seq + 2;
    wait for 2 us;
    check("IAC BRK: one reset pulse, nothing typed", breaks = 1 and typed = null and
          ok and u32(last, 42) = seq);

    ---------------------------------------------------------- binary (XMODEM)
    -- the client agrees: IAC WILL BINARY, IAC DO BINARY; then bytes that
    -- telnet would change: CR NUL, CR LF, IAC IAC
    fb(54) := x"FF"; fb(55) := x"FB"; fb(56) := x"00";
    fb(57) := x"FF"; fb(58) := x"FD"; fb(59) := x"00";
    fb(60) := x"41"; fb(61) := x"0D"; fb(62) := x"00"; fb(63) := x"42";
    fb(64) := x"0D"; fb(65) := x"0A"; fb(66) := x"FF"; fb(67) := x"FF"; fb(68) := x"01";
    deallocate(typed);
    tcp(50000, x"18", seq, sack, 15);
    next_frame(200, ok);
    seq := seq + 15;
    wait for 2 us;
    check("binary: typed bytes pass as they are (A CR NUL B CR LF $FF $01)",
          typed.all = "A" & CR & NUL & "B" & CR & LF & character'val(255) & character'val(1));
    deallocate(typed);
    say(CR & NUL & LF & character'val(255) & character'val(13));
    next_frame(500, ok);
    check("binary: output as it is, but $FF doubled (CR NUL LF $FF $FF CR)", ok and
          data_is(CR & NUL & LF & character'val(255) & character'val(255) & CR));
    sack := sack + 6;
    tcp(50000, x"10", seq, sack, 0);

    ---------------------------------------------------------- resend
    say("XYZ");
    next_frame(500, ok);
    check("output 'XYZ' sent", ok and data_is("XYZ") and u32(last, 38) = sack);
    -- no acknowledgement: it must come again
    next_frame(2000, ok);
    check("not acknowledged: sent again", ok and data_is("XYZ") and u32(last, 38) = sack);
    sack := sack + 3;
    tcp(50000, x"10", seq, sack, 0);
    next_frame(1500, ok);
    check("acknowledged: not sent again", not ok);

    ---------------------------------------------------------- a lot of output
    -- 700 bytes printed quickly: sent in segments of up to 512, in order
    for i in 0 to 699 loop
      wait until rising_edge(clk);
      con_valid <= '1'; con_data <= b(97 + i mod 26);
      wait until rising_edge(clk);
      con_valid <= '0';
      for k in 1 to 6 loop wait until rising_edge(clk); end loop;
    end loop;
    c := 0;
    ok := true;
    for t in 1 to 10 loop
      next_frame(500, okb);
      exit when not okb;
      dl := to_integer(unsigned(last(16)) & unsigned(last(17))) - 40;
      if u32(last, 38) /= sack or dl > 512 then ok := false; end if;
      for i in 0 to dl - 1 loop
        if last(54 + i) /= b(97 + (c + i) mod 26) then ok := false; end if;
      end loop;
      c := c + dl;
      sack := sack + dl;
      maxseg := maxseg + 1;
      tcp(50000, x"10", seq, sack, 0);
      exit when c >= 700;
    end loop;
    check("700 bytes of output: all sent, in order, in " & integer'image(maxseg) &
          " segments", ok and c = 700 and maxseg >= 2);

    ---------------------------------------------------------- a stray segment
    tcp(50001, x"10", x"00001111", x"00002222", 0);
    next_frame(100, ok);
    check("segment from another port: reset", ok and flags_are(x"04") and u32(last, 38) = x"00002222" and
          last(37) = x"51");
    wreg(15, 16#80#); rreg(13, st); wreg(15, 0);
    check("  ...and the connection is still open", st(0) = '1');

    ---------------------------------------------------------- close
    tcp(50000, x"11", seq, sack, 0);                 -- FIN ACK
    next_frame(100, ok);
    check("FIN: answered FIN ACK", ok and flags_are(x"11") and u32(last, 42) = seq + 1);
    wreg(15, 16#80#); rreg(13, st); wreg(15, 0);
    check("closed (status bit)", st(0) = '0');
    say("Q");
    next_frame(300, ok);
    check("output after closing goes nowhere", not ok);

    ---------------------------------------------------------- again
    seq := x"00ABCDEF";
    tcp(50002, x"02", seq, x"00000000", 0);
    next_frame(100, ok);
    iss := u32(last, 38);
    check("a new connection", ok and flags_are(x"12") and u32(last, 42) = seq + 1);
    seq := seq + 1;
    tcp(50002, x"10", seq, iss + 1, 0);
    next_frame(200, ok);
    check("  ...gets the telnet options", ok and u32(last, 38) = iss + 1 and last(54) = x"FF");

    if errors = 0 then
      report "ALL TELNET TESTS PASSED";
    else
      report integer'image(errors) & " TELNET TESTS FAILED" severity error;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
