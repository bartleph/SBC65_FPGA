-- ============================================================================
-- eth_mii.vhd  -  Ethernet for the 65C02 SBC (10CL025 build): a small MAC
-- for the daughter board's RTL8211EG, used in MII mode (10/100 Mbit/s),
-- with a telnet server built in, so Tera Term can be the console over the
-- network.
--
-- The hardware does the wire-level work: preamble, checksum (CRC-32) and
-- padding on the way out; on the way in it checks the checksum and keeps
-- only frames for this MAC address or for everyone (broadcast).
--
-- The telnet engine looks at every frame first. For this machine's IP
-- address it answers ARP ("who has ...?") and ping itself, and it is a
-- telnet server on TCP port 23 for one connection at a time: every byte
-- the CPU sends to the serial port ($C081) also goes to the connection,
-- and what is typed in the telnet window arrives at the serial port as if
-- typed on the keyboard. So the DOS and every program work over the
-- network, with nothing loaded. Other frames go to the CPU, but only
-- while a program has asked for them ($C0FF bit 1); otherwise they are
-- dropped, so they cannot fill the two receive slots and block telnet.
-- Frames still waiting when the program clears bit 1 are dropped too.
--
-- Registers ($C0F0-$C0FF, offset):
--   0  R  status: b0 a received frame is waiting, b1 sending,
--                 b2 PHY set-up done, b3 frames were lost because both
--                 slots were full (cleared by reading the status)
--      W  b0 = 1: finished with the received frame (the next one, if any,
--                 takes its place);  b1 = 1: send the transmit buffer;
--         b2 = 1: pointer to 0
--   1  RW pointer, low byte
--   2  RW pointer, high bits: b2-b0 = bits 10-8, b7 = 1 transmit buffer,
--         0 received frame
--   3  RW data at the pointer; the pointer then steps on (the transmit
--         buffer reads back as 0)
--   4  R  length of the received frame, low byte  (without the checksum)
--   5  R  length, high byte
--   6  RW length to send, low byte (less than 60 is padded with zeros)
--   7  RW length to send, high byte
--   8  RW MDIO port: b0 MDC, b1 MDIO out, b2 drive MDIO, b3 hold the PHY
--         in reset; reads b4 = MDIO in, b5 = set-up still running
--   9-E   page 0: this machine's MAC address (02:65:02:00:00:41)
--         page 1: 9-C this machine's IP address (192.168.0.65);
--                 D reads b0 = a telnet connection is open
--   F  R  $45 ("E": the Ethernet port is here)
--      W  b0 take every frame (any MAC address), b1 give frames to the
--         CPU, b2 the CPU answers ARP and ping itself (telnet stays in
--         hardware), b7 page for 9-E.  A CPU reset clears it.
--
-- The MAC and IP addresses keep their values over a CPU reset (F10), and
-- so does an open telnet connection.
--
-- Set-up: the PHY is held in reset for 20 ms after the FPGA starts (so it
-- reads its strap pins from the board's resistors), then after 160 ms this
-- unit writes, over MDIO, to every PHY address: register 9 = 0 (do not
-- offer 1000 Mbit/s) and register 0 = $1200 (restart negotiation), so the
-- link always comes up at 100 (or 10) Mbit/s, which MII can carry.
--
-- Telnet: one connection; a new one replaces it. The server says WILL
-- ECHO and WILL SUPPRESS-GO-AHEAD (the SBC echoes what is typed itself),
-- and asks for BINARY both ways (WILL BINARY, DO BINARY), so XMODEM works
-- over it: a $FF the SBC sends goes as IAC IAC, IAC IAC typed is one $FF,
-- and in binary nothing else changes. Without binary (Tera Term's default:
-- TelBin=off), CR goes out as CR NUL, and CR LF / CR NUL typed become CR,
-- as telnet's rules say, so XMODEM still works (Tera Term sends CR NUL).
-- drops the client's option talk, and turns CR LF / CR NUL into CR. A
-- telnet BREAK (IAC BRK, Tera Term's Alt+B) pulses tn_break, which resets
-- the CPU; the connection stays open, so the restart shows in the window.
-- Data
-- is sent from a 1K ring of console output, up to 512 bytes a segment,
-- gathered for up to 2.6 ms; anything not acknowledged is sent again
-- after 335 ms (20 times, then the connection is dropped). It receives
-- only in-order data, into a 64-byte queue, and offers that much window
-- (typing is slow; the window opens again as the console takes the keys).
--
-- Memory: receive 2 x 1536, send 1536 (CPU) + 1536 (engine), the output
-- ring 1K: 7 M9K. A frame longer than 1536 bytes is dropped (Ethernet's
-- largest is 1518).
--
-- Clocks: the CPU side and the engine run on clk50; receive on the PHY's
-- RXCLK and send on its TXCLK (25 MHz at 100 Mbit/s, 2.5 MHz at 10).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- dual-clock RAM: write on one clock, read on the other ------------------
entity eth_ram is
  generic (ABITS : natural := 11;
           DEPTH : natural := 2048);       -- (less than 2^ABITS: fewer M9K)
  port (
    wclk  : in  std_logic;
    we    : in  std_logic;
    waddr : in  std_logic_vector(ABITS - 1 downto 0);
    din   : in  std_logic_vector(7 downto 0);
    rclk  : in  std_logic;
    raddr : in  std_logic_vector(ABITS - 1 downto 0);
    dout  : out std_logic_vector(7 downto 0)
  );
end entity;

architecture rtl of eth_ram is
  type mem_t is array (0 to DEPTH - 1) of std_logic_vector(7 downto 0);
  signal mem : mem_t := (others => x"00");
begin
  process (wclk)
  begin
    if rising_edge(wclk) then
      if we = '1' and to_integer(unsigned(waddr)) < DEPTH then
        mem(to_integer(unsigned(waddr))) <= din;
      end if;
    end if;
  end process;

  process (rclk)
  begin
    if rising_edge(rclk) then
      if to_integer(unsigned(raddr)) < DEPTH then
        dout <= mem(to_integer(unsigned(raddr)));
      end if;
    end if;
  end process;
end architecture;

-- the MAC ------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity eth_mii is
  generic (
    RST_BITS  : natural := 20;    -- PHY reset: 2^20 clocks (21 ms)
    WAIT_BITS : natural := 23;    -- then 2^23 clocks (168 ms) before MDIO
    MDC_BITS  : natural := 4;     -- MDC = clk50 / 2^(MDC_BITS+1)
    RTO_BITS  : natural := 24;    -- telnet: resend after 2^24 clocks (335 ms)
    CO_BITS   : natural := 17     -- telnet: gather output for 2^17 clocks (2.6 ms)
  );
  port (
    clk     : in  std_logic;                     -- 50 MHz
    rst     : in  std_logic;                     -- CPU reset
    -- CPU side
    cs      : in  std_logic;                     -- bus strobe, this port addressed
    wr      : in  std_logic;                     -- write strobe
    a       : in  std_logic_vector(3 downto 0);  -- register written
    din     : in  std_logic_vector(7 downto 0);
    rd      : in  std_logic;                     -- the clock the read data is taken:
                                                 -- side effects happen at it
    ra      : in  std_logic_vector(3 downto 0);  -- register read
    dout    : out std_logic_vector(7 downto 0);  -- combinational on 'ra'
    -- the console (the ACIA): bytes sent, and bytes typed over telnet
    con_valid : in  std_logic;                   -- a byte the CPU sent
    con_data  : in  std_logic_vector(7 downto 0);
    tn_valid  : out std_logic;                   -- a typed byte is waiting
    tn_data   : out std_logic_vector(7 downto 0);
    tn_ack    : in  std_logic;                   -- taken
    tn_break  : out std_logic := '0';            -- telnet BREAK (Tera Term Alt+B):
                                                 -- one clock, to reset the CPU
    -- PHY
    rx_clk  : in  std_logic;
    rx_dv   : in  std_logic;
    rx_er   : in  std_logic;
    rxd     : in  std_logic_vector(3 downto 0);
    tx_clk  : in  std_logic;
    tx_en   : out std_logic := '0';
    txd     : out std_logic_vector(3 downto 0) := "0000";
    mdc     : out std_logic := '0';
    mdio    : inout std_logic;
    phy_rst_n : out std_logic := '0'
  );
end entity;

architecture rtl of eth_mii is

  -- reflected CRC-32 (Ethernet), one nibble, least significant bit first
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

  function bin2gray (b : unsigned(1 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(1 downto 0);
  begin
    r(1) := b(1);
    r(0) := b(1) xor b(0);
    return r;
  end function;

  function gray2bin (g : std_logic_vector(1 downto 0)) return unsigned is
    variable r : unsigned(1 downto 0);
  begin
    r(1) := g(1);
    r(0) := g(1) xor g(0);
    return r;
  end function;

  -- one's complement fold of a 28-bit sum to 16 bits
  function fold (s : unsigned(27 downto 0)) return unsigned is
    variable t : unsigned(16 downto 0);
  begin
    t := resize(s(15 downto 0), 17) + resize(s(27 downto 16), 17);
    t := resize(t(15 downto 0), 17) + resize(t(16 downto 16), 17);
    return t(15 downto 0);
  end function;

  function sl2i (s : std_logic) return integer is
  begin
    if s = '1' then return 1; else return 0; end if;
  end function;

  -- the two 1536-byte slots of the receive (and send) buffer
  function slot_base (s : std_logic) return unsigned is
  begin
    if s = '1' then return to_unsigned(1536, 12); else return to_unsigned(0, 12); end if;
  end function;

  constant RESIDUE : std_logic_vector(31 downto 0) := x"DEBB20E3";

  type b4_t  is array (0 to 3) of std_logic_vector(7 downto 0);
  type b6_t  is array (0 to 5) of std_logic_vector(7 downto 0);
  type hdr_t is array (0 to 53) of std_logic_vector(7 downto 0);

  ------------------------------------------------------------ CPU side
  signal mac      : b6_t := (x"02", x"65", x"02", x"00", x"00", x"41");
  signal myip     : b4_t := (x"C0", x"A8", x"00", x"41");    -- 192.168.0.65
  signal promisc  : std_logic := '0';
  signal cpu_rx   : std_logic := '0';      -- give frames to the CPU
  signal cpu_arp  : std_logic := '0';      -- the CPU answers ARP and ping
  signal page     : std_logic := '0';
  signal ptr      : unsigned(10 downto 0) := (others => '0');
  signal ptr_tx   : std_logic := '0';
  signal tx_len   : unsigned(10 downto 0) := (others => '0');
  signal rd_cnt   : unsigned(1 downto 0) := "00";      -- CPU: slots finished with
  signal wr_cnt_s : std_logic_vector(3 downto 0) := (others => '0');  -- 2 x 2-bit sync
  signal wr_cnt_b : unsigned(1 downto 0);
  signal rxrdy    : std_logic;
  signal tx_go    : std_logic := '0';                  -- toggles to send
  signal tx_done_s: std_logic_vector(1 downto 0) := "00";
  signal lost_s   : std_logic_vector(1 downto 0) := "00";
  signal lost_seen: std_logic := '0';
  signal lost_flag: std_logic := '0';
  signal rxq      : std_logic_vector(7 downto 0);
  signal rx_raddr : std_logic_vector(11 downto 0);
  signal cpu_we   : std_logic;
  signal tx_we    : std_logic;
  signal tx_waddr : std_logic_vector(11 downto 0);
  signal tx_wdata : std_logic_vector(7 downto 0);

  ------------------------------------------------------------ receive side (rx_clk)
  signal rxd_r    : std_logic_vector(3 downto 0) := "0000";
  signal rxdv_r   : std_logic := '0';
  signal rxer_r   : std_logic := '0';
  type rx_state_t is (R_IDLE, R_PRE, R_DATA, R_SKIP);
  signal rx_state : rx_state_t := R_IDLE;
  signal rx_half  : std_logic := '0';
  signal rx_lo    : std_logic_vector(3 downto 0) := "0000";
  signal rx_cnt   : unsigned(11 downto 0) := (others => '0');
  signal rx_crc   : std_logic_vector(31 downto 0) := (others => '1');
  signal rx_ok    : std_logic := '0';
  signal rx_me    : std_logic := '0';
  signal rx_bc    : std_logic := '0';
  signal rx_we    : std_logic := '0';
  signal rx_waddr : std_logic_vector(11 downto 0) := (others => '0');
  signal rx_wdata : std_logic_vector(7 downto 0) := x"00";
  signal wr_cnt   : unsigned(1 downto 0) := "00";      -- frames received
  signal rd_cnt_s : std_logic_vector(3 downto 0) := (others => '0');
  type len_t is array (0 to 1) of unsigned(10 downto 0);
  signal rx_len   : len_t := (others => (others => '0'));
  signal lost_t   : std_logic := '0';

  ------------------------------------------------------------ send side (tx_clk)
  type tx_state_t is (T_IDLE, T_PRE, T_DATA, T_FCS, T_GAP);
  signal tx_state : tx_state_t := T_IDLE;
  signal tx_go_s  : std_logic_vector(2 downto 0) := "000";
  signal etx_go_s : std_logic_vector(2 downto 0) := "000";
  signal tx_done  : std_logic := '0';
  signal etx_done : std_logic := '0';
  signal tx_buf   : std_logic := '0';      -- 0: the CPU's frame, 1: the engine's
  signal tx_n     : unsigned(5 downto 0) := (others => '0');
  signal tx_i     : unsigned(10 downto 0) := (others => '0');
  signal tx_raddr : unsigned(10 downto 0) := (others => '0');
  signal tx_rfull : std_logic_vector(11 downto 0);
  signal tx_q     : std_logic_vector(7 downto 0);
  signal tx_cur   : std_logic_vector(7 downto 0) := x"00";
  signal tx_half  : std_logic := '0';
  signal tx_crc   : std_logic_vector(31 downto 0) := (others => '1');
  signal tx_len_r : unsigned(10 downto 0) := (others => '0');   -- bytes given
  signal tx_len_s : unsigned(10 downto 0) := (others => '0');   -- padded

  ------------------------------------------------------------ the engine (clk50)
  type e_state_t is (E_IDLE, E_HDR_W, E_HDR_R, E_DECIDE, E_DONE,
                     E_TCP, E_COPY_W, E_COPY_R, E_COPY_N, E_FIN,
                     E_B_HDR, E_B_DATA_W, E_B_DATA_R,
                     E_B_ECHO_W, E_B_ECHO_R, E_B_ECHO_N,
                     E_B_CS1, E_B_CS2, E_B_CS3, E_B_CS4, E_B_SEND);
  signal e_state  : e_state_t := E_IDLE;
  signal eng_cnt  : unsigned(1 downto 0) := "00";      -- slots the engine has looked at
  signal pass     : std_logic_vector(1 downto 0) := "00";  -- slot given to the CPU
  signal e_slot   : std_logic := '0';
  signal e_len    : unsigned(10 downto 0) := (others => '0');
  signal er_addr  : unsigned(10 downto 0) := (others => '0');
  signal stolen   : std_logic := '0';      -- the CPU used the read port last clock
  signal hdr      : hdr_t := (others => x"00");
  signal e_i      : unsigned(10 downto 0) := (others => '0');
  signal e_end    : unsigned(10 downto 0) := (others => '0');
  -- writes to the engine's send buffer
  signal tw_req   : std_logic := '0';
  signal tw_addr  : unsigned(10 downto 0) := (others => '0');
  signal tw_data  : std_logic_vector(7 downto 0) := x"00";
  signal etx_go   : std_logic := '0';
  signal etx_done_s : std_logic_vector(1 downto 0) := "00";
  signal etx_len  : unsigned(10 downto 0) := (others => '0');
  -- the frame being built
  type bmode_t is (B_ARP, B_TCP, B_ECHO);
  signal bmode    : bmode_t := B_ARP;
  signal t_dmac   : b6_t := (others => x"00");
  signal t_dip    : b4_t := (others => x"00");
  signal t_dport  : unsigned(15 downto 0) := (others => '0');
  signal t_seq    : unsigned(31 downto 0) := (others => '0');
  signal t_ack    : unsigned(31 downto 0) := (others => '0');
  signal t_flags  : std_logic_vector(7 downto 0) := x"00";
  signal t_win    : unsigned(15 downto 0) := (others => '0');
  signal t_dlen   : unsigned(10 downto 0) := (others => '0');
  signal ip_id    : unsigned(15 downto 0) := (others => '0');
  signal cs_ip    : unsigned(27 downto 0) := (others => '0');
  signal cs_tcp   : unsigned(27 downto 0) := (others => '0');
  signal cs_fin   : unsigned(15 downto 0) := (others => '0');
  signal echo_cs  : unsigned(15 downto 0) := (others => '0');
  signal hb       : std_logic_vector(7 downto 0);         -- header byte e_i
  -- the connection
  type tcp_state_t is (S_LISTEN, S_SYNRCVD, S_ESTAB);
  signal tcp_state: tcp_state_t := S_LISTEN;
  signal p_mac    : b6_t := (others => x"00");
  signal p_ip     : b4_t := (others => x"00");
  signal p_port   : unsigned(15 downto 0) := (others => '0');
  signal p_win    : unsigned(15 downto 0) := (others => '0');
  signal rcv_nxt  : unsigned(31 downto 0) := (others => '0');
  signal iss      : unsigned(31 downto 0) := (others => '0');
  signal snd_una  : unsigned(31 downto 0) := (others => '0');
  signal snd_nxt  : unsigned(31 downto 0) := (others => '0');
  signal out_end  : unsigned(31 downto 0) := (others => '0');
  signal need_ack, need_synack, need_rst, need_fin : std_logic := '0';
  signal r_dmac   : b6_t := (others => x"00");   -- where a reset goes
  signal r_dip    : b4_t := (others => x"00");
  signal r_port   : unsigned(15 downto 0) := (others => '0');
  signal r_seq    : unsigned(31 downto 0) := (others => '0');
  signal r_ack    : unsigned(31 downto 0) := (others => '0');
  signal r_flags  : std_logic_vector(7 downto 0) := x"00";
  signal retries  : unsigned(4 downto 0) := (others => '0');
  signal rto_cnt  : unsigned(RTO_BITS downto 0) := (others => '0');
  signal co_cnt   : unsigned(CO_BITS downto 0) := (others => '0');
  signal adv_win  : unsigned(9 downto 0) := (others => '0');
  signal tick     : unsigned(31 downto 0) := (others => '0');
  signal p_len    : unsigned(10 downto 0) := (others => '0');
  signal p_off    : unsigned(10 downto 0) := (others => '0');
  signal p_seq    : unsigned(31 downto 0) := (others => '0');
  signal p_fin    : std_logic := '0';
  -- output ring: the console bytes, at the low 10 bits of their sequence
  signal ring_we  : std_logic := '0';
  signal ring_wa  : std_logic_vector(9 downto 0) := (others => '0');
  signal ring_wd  : std_logic_vector(7 downto 0) := x"00";
  signal ring_ra  : std_logic_vector(9 downto 0) := (others => '0');
  signal ring_q   : std_logic_vector(7 downto 0);
  signal greet_n  : unsigned(3 downto 0) := "1100";    -- 12 = none to send
  signal bin_rx   : std_logic := '0';      -- the client sends in binary (WILL BINARY)
  signal bin_tx   : std_logic := '0';      -- we send in binary (it said DO BINARY)
  signal tf_cmd   : std_logic_vector(7 downto 0) := x"00";   -- WILL/WONT/DO/DONT
  signal con_two  : std_logic := '0';      -- a second byte to put in the ring
  signal con_b2   : std_logic_vector(7 downto 0) := x"00";
  signal con_pend : std_logic := '0';
  signal con_b    : std_logic_vector(7 downto 0) := x"00";
  -- input queue: what is typed over telnet, for the ACIA
  signal in_we    : std_logic := '0';
  signal in_wa    : unsigned(5 downto 0) := (others => '0');
  signal in_wd    : std_logic_vector(7 downto 0) := x"00";
  signal in_head  : unsigned(5 downto 0) := (others => '0');
  signal in_count : unsigned(9 downto 0) := (others => '0');
  type inq_t is array (0 to 63) of std_logic_vector(7 downto 0);
  signal inq      : inq_t := (others => x"00");
  signal in_free  : unsigned(9 downto 0);
  type tf_t is (F_NORM, F_IAC, F_OPT, F_SB, F_SBIAC);
  signal tf       : tf_t := F_NORM;
  signal tf_cr    : std_logic := '0';

  ------------------------------------------------------------ MDIO
  signal por_cnt  : unsigned(WAIT_BITS downto 0) := (others => '0');
  signal phy_rel  : std_logic := '0';
  signal phy_rst_reg : std_logic := '0';
  signal md_reg   : std_logic_vector(2 downto 0) := "000";
  signal md_in    : std_logic_vector(1 downto 0) := "11";
  signal init_busy: std_logic := '1';
  signal md_div   : unsigned(MDC_BITS downto 0) := (others => '0');
  signal md_frame : std_logic_vector(63 downto 0) := (others => '1');
  signal md_bit   : unsigned(6 downto 0) := (others => '0');
  signal md_phy   : unsigned(4 downto 0) := (others => '0');
  signal md_step  : std_logic := '0';
  signal md_mdc   : std_logic := '0';
  signal md_out   : std_logic := '1';
  signal md_run   : std_logic := '0';

begin

  ---------------------------------------------------------------- buffers
  -- received frames: two 1536-byte slots, written by the receiver; read by the
  -- engine, or by the CPU at its bus strobe (the engine waits that clock)
  rx_raddr <= std_logic_vector(slot_base(rd_cnt(0)) + resize(ptr, 12)) when cs = '1' else
              std_logic_vector(slot_base(e_slot) + resize(er_addr, 12));
  u_rxram : entity work.eth_ram
    generic map (ABITS => 12, DEPTH => 3072)
    port map (wclk => rx_clk, we => rx_we, waddr => rx_waddr, din => rx_wdata,
              rclk => clk, raddr => rx_raddr, dout => rxq);

  -- frames to send: the CPU's at 0-1535, the engine's at 1536-3071
  cpu_we   <= wr and ptr_tx when a = x"3" and ptr < 1536 else '0';
  tx_we    <= cpu_we or tw_req;
  tx_waddr <= std_logic_vector(resize(ptr, 12)) when cpu_we = '1' else
              std_logic_vector(slot_base('1') + resize(tw_addr, 12));
  tx_wdata <= din when cpu_we = '1' else tw_data;
  tx_rfull <= std_logic_vector(slot_base(tx_buf) + resize(tx_raddr, 12));
  u_txram : entity work.eth_ram
    generic map (ABITS => 12, DEPTH => 3072)
    port map (wclk => clk, we => tx_we, waddr => tx_waddr, din => tx_wdata,
              rclk => tx_clk, raddr => tx_rfull, dout => tx_q);

  -- the telnet output ring (1K)
  u_ring : entity work.eth_ram
    generic map (ABITS => 10, DEPTH => 1024)
    port map (wclk => clk, we => ring_we, waddr => ring_wa, din => ring_wd,
              rclk => clk, raddr => ring_ra, dout => ring_q);
  tn_valid <= '1' when in_count /= 0 else '0';
  tn_data  <= inq(to_integer(in_head));
  in_free  <= to_unsigned(64, 10) - in_count;

  ---------------------------------------------------------------- CPU side
  wr_cnt_b <= gray2bin(wr_cnt_s(3 downto 2));
  rxrdy <= '1' when rd_cnt /= eng_cnt and pass(to_integer(rd_cnt(0 downto 0))) = '1' and
                    cpu_rx = '1' else '0';

  process (clk)
  begin
    if rising_edge(clk) then
      wr_cnt_s  <= wr_cnt_s(1 downto 0) & bin2gray(wr_cnt);
      tx_done_s <= tx_done_s(0) & tx_done;
      lost_s    <= lost_s(0) & lost_t;
      md_in     <= md_in(0) & mdio;
      if lost_s(1) /= lost_seen then
        lost_seen <= lost_s(1);
        lost_flag <= '1';
      end if;

      -- slots the engine kept for itself (or dropped) are skipped, and so are
      -- frames for the CPU once it stops asking ($C0FF bit 1 = 0): left in
      -- the two slots, they would stop every frame after them (ARP, ping,
      -- telnet)
      if rd_cnt /= eng_cnt and (pass(to_integer(rd_cnt(0 downto 0))) = '0' or
                                cpu_rx = '0') then
        rd_cnt <= rd_cnt + 1;
      end if;

      if wr = '1' then
        case a is
          when x"0" =>
            if din(0) = '1' and rxrdy = '1' then
              rd_cnt <= rd_cnt + 1;
            end if;
            if din(1) = '1' and tx_go = tx_done_s(1) then
              tx_go <= not tx_go;
            end if;
            if din(2) = '1' then
              ptr <= (others => '0');
            end if;
          when x"1" => ptr(7 downto 0) <= unsigned(din);
          when x"2" => ptr(10 downto 8) <= unsigned(din(2 downto 0));
                       ptr_tx <= din(7);
          when x"3" => ptr <= ptr + 1;        -- (the RAM takes the byte)
          when x"6" => tx_len(7 downto 0) <= unsigned(din);
          when x"7" => tx_len(10 downto 8) <= unsigned(din(2 downto 0));
          when x"8" => md_reg <= din(2 downto 0);
                       phy_rst_reg <= din(3);
          when x"9" => if page = '0' then mac(0) <= din; else myip(0) <= din; end if;
          when x"A" => if page = '0' then mac(1) <= din; else myip(1) <= din; end if;
          when x"B" => if page = '0' then mac(2) <= din; else myip(2) <= din; end if;
          when x"C" => if page = '0' then mac(3) <= din; else myip(3) <= din; end if;
          when x"D" => if page = '0' then mac(4) <= din; end if;
          when x"E" => if page = '0' then mac(5) <= din; end if;
          when x"F" => promisc <= din(0);
                       cpu_rx  <= din(1);
                       cpu_arp <= din(2);
                       page    <= din(7);
          when others => null;
        end case;
      end if;

      if rd = '1' then
        if ra = x"3" then
          ptr <= ptr + 1;
        elsif ra = x"0" then
          lost_flag <= '0';
        end if;
      end if;

      if rst = '1' then
        promisc <= '0';
        cpu_rx  <= '0';
        cpu_arp <= '0';
        page    <= '0';
        phy_rst_reg <= '0';
        md_reg <= "000";
      end if;
    end if;
  end process;

  process (ra, rxrdy, tx_go, tx_done_s, init_busy, lost_flag, ptr, ptr_tx,
           rxq, rx_len, rd_cnt, tx_len, md_reg, phy_rst_reg, md_in, mac, myip,
           page, tcp_state)
    variable len : unsigned(10 downto 0);
    variable conn : std_logic;
  begin
    len := rx_len(to_integer(rd_cnt(0 downto 0)));
    if tcp_state = S_ESTAB then conn := '1'; else conn := '0'; end if;
    case ra is
      when x"0" =>
        dout <= "0000" & lost_flag & (not init_busy) & (tx_go xor tx_done_s(1)) & rxrdy;
      when x"1" => dout <= std_logic_vector(ptr(7 downto 0));
      when x"2" => dout <= ptr_tx & "0000" & std_logic_vector(ptr(10 downto 8));
      when x"3" => if ptr_tx = '1' then dout <= x"00"; else dout <= rxq; end if;
      when x"4" => dout <= std_logic_vector(len(7 downto 0));
      when x"5" => dout <= "00000" & std_logic_vector(len(10 downto 8));
      when x"6" => dout <= std_logic_vector(tx_len(7 downto 0));
      when x"7" => dout <= "00000" & std_logic_vector(tx_len(10 downto 8));
      when x"8" => dout <= "00" & init_busy & md_in(1) & phy_rst_reg & md_reg;
      when x"9" => if page = '0' then dout <= mac(0); else dout <= myip(0); end if;
      when x"A" => if page = '0' then dout <= mac(1); else dout <= myip(1); end if;
      when x"B" => if page = '0' then dout <= mac(2); else dout <= myip(2); end if;
      when x"C" => if page = '0' then dout <= mac(3); else dout <= myip(3); end if;
      when x"D" => if page = '0' then dout <= mac(4); else dout <= "0000000" & conn; end if;
      when x"E" => if page = '0' then dout <= mac(5); else dout <= x"00"; end if;
      when others => dout <= x"45";
    end case;
  end process;

  ---------------------------------------------------------------- the engine
  -- the header byte e_i of the frame being built (ARP answer or TCP)
  process (e_i, bmode, t_dmac, mac, t_dip, myip, t_dport, t_seq, t_ack,
           t_flags, t_win, t_dlen, ip_id)
    variable k : integer range 0 to 2047;
    variable tl : unsigned(15 downto 0);
  begin
    k := to_integer(e_i);
    tl := resize(t_dlen, 16) + 40;
    hb <= x"00";
    if bmode = B_ARP then
      case k is
        when 0 to 5   => hb <= t_dmac(k);
        when 6 to 11  => hb <= mac(k - 6);
        when 12 => hb <= x"08";  when 13 => hb <= x"06";
        when 14 => hb <= x"00";  when 15 => hb <= x"01";
        when 16 => hb <= x"08";  when 17 => hb <= x"00";
        when 18 => hb <= x"06";  when 19 => hb <= x"04";
        when 20 => hb <= x"00";  when 21 => hb <= x"02";
        when 22 to 27 => hb <= mac(k - 22);
        when 28 to 31 => hb <= myip(k - 28);
        when 32 to 37 => hb <= t_dmac(k - 32);
        when 38 to 41 => hb <= t_dip(k - 38);
        when others => null;
      end case;
    else
      case k is
        when 0 to 5   => hb <= t_dmac(k);
        when 6 to 11  => hb <= mac(k - 6);
        when 12 => hb <= x"08";
        when 14 => hb <= x"45";
        when 16 => hb <= std_logic_vector(tl(15 downto 8));
        when 17 => hb <= std_logic_vector(tl(7 downto 0));
        when 18 => hb <= std_logic_vector(ip_id(15 downto 8));
        when 19 => hb <= std_logic_vector(ip_id(7 downto 0));
        when 20 => hb <= x"40";                       -- don't fragment
        when 22 => hb <= x"40";                       -- TTL 64
        when 23 => hb <= x"06";                       -- TCP
        when 26 to 29 => hb <= myip(k - 26);
        when 30 to 33 => hb <= t_dip(k - 30);
        when 35 => hb <= x"17";                       -- port 23
        when 36 => hb <= std_logic_vector(t_dport(15 downto 8));
        when 37 => hb <= std_logic_vector(t_dport(7 downto 0));
        when 38 => hb <= std_logic_vector(t_seq(31 downto 24));
        when 39 => hb <= std_logic_vector(t_seq(23 downto 16));
        when 40 => hb <= std_logic_vector(t_seq(15 downto 8));
        when 41 => hb <= std_logic_vector(t_seq(7 downto 0));
        when 42 => hb <= std_logic_vector(t_ack(31 downto 24));
        when 43 => hb <= std_logic_vector(t_ack(23 downto 16));
        when 44 => hb <= std_logic_vector(t_ack(15 downto 8));
        when 45 => hb <= std_logic_vector(t_ack(7 downto 0));
        when 46 => hb <= x"50";                       -- 20-byte header
        when 47 => hb <= t_flags;
        when 48 => hb <= std_logic_vector(t_win(15 downto 8));
        when 49 => hb <= std_logic_vector(t_win(7 downto 0));
        when others => null;
      end case;
    end if;
  end process;

  process (clk)
    variable b     : std_logic_vector(7 downto 0);
    variable u16   : unsigned(15 downto 0);
    variable u32   : unsigned(31 downto 0);
    variable d32   : unsigned(31 downto 0);
    variable avail : unsigned(11 downto 0);   -- (these differences are
    variable infl  : unsigned(11 downto 0);   --  never more than 1024, so
    variable wl    : unsigned(11 downto 0);   --  12 bits of them will do)
    variable w32   : unsigned(31 downto 0);
    variable n     : unsigned(31 downto 0);
    variable ip_ok, is_me_ip, is_arp, is_tcp23, is_echo, match : boolean;
    variable iplen : unsigned(15 downto 0);
    variable doff  : unsigned(5 downto 0);
    variable fl    : std_logic_vector(7 downto 0);
    variable push  : boolean;
    variable pb    : std_logic_vector(7 downto 0);
    variable k     : integer range 0 to 2047;
  begin
    if rising_edge(clk) then
      tick <= tick + 1;
      etx_done_s <= etx_done_s(0) & etx_done;
      stolen <= cs;
      ring_we <= '0';
      in_we <= '0';
      tn_break <= '0';
      if tw_req = '1' and cpu_we = '0' then
        tw_req <= '0';                       -- the write went in
      end if;

      -------------------------------------------------- the input queue
      if tn_ack = '1' then
        in_head <= in_head + 1;
      end if;
      if in_we = '1' then
        inq(to_integer(in_wa)) <= in_wd;
      end if;
      if in_we = '1' and tn_ack = '0' then
        in_count <= in_count + 1;
      elsif in_we = '0' and tn_ack = '1' then
        in_count <= in_count - 1;
      end if;

      -------------------------------------------------- the output ring
      if con_valid = '1' then
        con_pend <= '1';
        con_b    <= con_data;
      end if;
      if greet_n /= 12 then
        -- IAC WILL ECHO, IAC WILL SGA, IAC WILL BINARY, IAC DO BINARY
        ring_we <= '1';
        ring_wa <= std_logic_vector(out_end(9 downto 0));
        case to_integer(greet_n) is
          when 0 | 3 | 6 | 9 => ring_wd <= x"FF";
          when 1 | 4 | 7     => ring_wd <= x"FB";
          when 10            => ring_wd <= x"FD";
          when 2             => ring_wd <= x"01";
          when 5             => ring_wd <= x"03";
          when others        => ring_wd <= x"00";
        end case;
        out_end <= out_end + 1;
        greet_n <= greet_n + 1;
      elsif con_two = '1' then
        -- the second of two: $FF doubled, or the NUL after CR (not binary)
        con_two <= '0';
        ring_we <= '1';
        ring_wa <= std_logic_vector(out_end(9 downto 0));
        ring_wd <= con_b2;
        out_end <= out_end + 1;
      elsif con_pend = '1' and con_valid = '0' then
        con_pend <= '0';
        if tcp_state = S_ESTAB and out_end - snd_una < 1023 then
          ring_we <= '1';
          ring_wa <= std_logic_vector(out_end(9 downto 0));
          ring_wd <= con_b;
          out_end <= out_end + 1;
          if con_b = x"FF" then              -- telnet: a data $FF is IAC IAC
            con_two <= '1'; con_b2 <= x"FF";
          elsif con_b = x"0D" and bin_tx = '0' then
            con_two <= '1'; con_b2 <= x"00";  -- CR NUL: a CR on its own
          end if;
        end if;
      end if;

      -------------------------------------------------- timers
      if (tcp_state = S_SYNRCVD) or (tcp_state = S_ESTAB and snd_una /= snd_nxt) then
        if rto_cnt(RTO_BITS) = '0' then rto_cnt <= rto_cnt + 1; end if;
      else
        rto_cnt <= (others => '0');
      end if;
      if out_end /= snd_nxt and tcp_state = S_ESTAB then
        if co_cnt(CO_BITS) = '0' then co_cnt <= co_cnt + 1; end if;
      else
        co_cnt <= (others => '0');
      end if;
      if tcp_state = S_ESTAB and in_free >= adv_win + 32 then
        need_ack <= '1';                     -- the window opened up
      end if;

      -------------------------------------------------- the state machine
      case e_state is

        when E_IDLE =>
          if eng_cnt /= wr_cnt_b then
            -- a frame: read its first 54 bytes
            e_slot <= eng_cnt(0);
            e_len  <= rx_len(to_integer(eng_cnt(0 downto 0)));
            er_addr <= (others => '0');
            e_state <= E_HDR_W;
          elsif etx_go = etx_done_s(1) then
            -- the send buffer is free: anything to send?
            avail := out_end(11 downto 0) - snd_nxt(11 downto 0);
            infl  := snd_nxt(11 downto 0) - snd_una(11 downto 0);
            if p_win > 1024 then wl := to_unsigned(1024, 12);
            else wl := p_win(11 downto 0); end if;
            if infl < wl then wl := wl - infl; else wl := (others => '0'); end if;
            if need_rst = '1' then
              need_rst <= '0';
              t_dmac <= r_dmac; t_dip <= r_dip; t_dport <= r_port;
              t_seq <= r_seq; t_ack <= r_ack; t_flags <= r_flags;
              t_win <= (others => '0'); t_dlen <= (others => '0');
              bmode <= B_TCP; e_i <= (others => '0'); e_state <= E_B_HDR;
            elsif tcp_state = S_SYNRCVD and (need_synack = '1' or rto_cnt(RTO_BITS) = '1') then
              if need_synack = '0' then
                retries <= retries + 1;
                if retries = 15 then tcp_state <= S_LISTEN; end if;
              end if;
              need_synack <= '0';
              rto_cnt <= (others => '0');
              t_dmac <= p_mac; t_dip <= p_ip; t_dport <= p_port;
              t_seq <= iss; t_ack <= rcv_nxt; t_flags <= x"12";       -- SYN ACK
              t_win <= resize(in_free, 16); adv_win <= in_free;
              t_dlen <= (others => '0');
              snd_nxt <= iss + 1;
              bmode <= B_TCP; e_i <= (others => '0'); e_state <= E_B_HDR;
            elsif need_fin = '1' then
              need_fin <= '0';
              t_dmac <= p_mac; t_dip <= p_ip; t_dport <= p_port;
              t_seq <= snd_nxt; t_ack <= rcv_nxt; t_flags <= x"11";    -- FIN ACK
              t_win <= resize(in_free, 16); t_dlen <= (others => '0');
              tcp_state <= S_LISTEN;
              bmode <= B_TCP; e_i <= (others => '0'); e_state <= E_B_HDR;
            elsif tcp_state = S_ESTAB and rto_cnt(RTO_BITS) = '1' then
              -- nothing acknowledged for a while: go back and send again
              snd_nxt <= snd_una;
              rto_cnt <= (others => '0');
              retries <= retries + 1;
              if retries = 20 then
                tcp_state <= S_LISTEN;
              end if;
            elsif tcp_state = S_ESTAB and avail /= 0 and wl /= 0 and
                  (avail >= 256 or co_cnt(CO_BITS) = '1') then
              n := resize(avail, 32);
              if avail > 512 then n := to_unsigned(512, 32); end if;
              if n > resize(wl, 32) then n := resize(wl, 32); end if;
              t_dmac <= p_mac; t_dip <= p_ip; t_dport <= p_port;
              t_seq <= snd_nxt; t_ack <= rcv_nxt; t_flags <= x"18";    -- PSH ACK
              t_win <= resize(in_free, 16); adv_win <= in_free;
              t_dlen <= n(10 downto 0);
              snd_nxt <= snd_nxt + n;
              need_ack <= '0';
              co_cnt <= (others => '0');
              bmode <= B_TCP; e_i <= (others => '0'); e_state <= E_B_HDR;
            elsif tcp_state = S_ESTAB and need_ack = '1' then
              need_ack <= '0';
              t_dmac <= p_mac; t_dip <= p_ip; t_dport <= p_port;
              t_seq <= snd_nxt; t_ack <= rcv_nxt; t_flags <= x"10";    -- ACK
              t_win <= resize(in_free, 16); adv_win <= in_free;
              t_dlen <= (others => '0');
              bmode <= B_TCP; e_i <= (others => '0'); e_state <= E_B_HDR;
            end if;
          end if;

        -------------------------------------------- read the header
        when E_HDR_W =>                      -- the address is on the RAM now
          e_state <= E_HDR_R;
        when E_HDR_R =>
          if stolen = '1' then
            e_state <= E_HDR_W;              -- the CPU had the port: once more
          else
            hdr(to_integer(er_addr(5 downto 0))) <= rxq;
            if er_addr = 53 or er_addr = e_len - 1 then
              e_state <= E_DECIDE;
            else
              er_addr <= er_addr + 1;
              e_state <= E_HDR_W;
            end if;
          end if;

        -------------------------------------------- what is it?
        when E_DECIDE =>
          is_me_ip := hdr(30) = myip(0) and hdr(31) = myip(1) and
                      hdr(32) = myip(2) and hdr(33) = myip(3);
          is_arp := hdr(12) = x"08" and hdr(13) = x"06" and hdr(14) = x"00" and
                    hdr(15) = x"01" and hdr(16) = x"08" and hdr(17) = x"00" and
                    hdr(18) = x"06" and hdr(19) = x"04" and hdr(20) = x"00" and
                    hdr(21) = x"01" and hdr(38) = myip(0) and hdr(39) = myip(1) and
                    hdr(40) = myip(2) and hdr(41) = myip(3);
          iplen := unsigned(hdr(16)) & unsigned(hdr(17));
          ip_ok := hdr(12) = x"08" and hdr(13) = x"00" and hdr(14) = x"45" and
                   iplen >= 28 and iplen <= 1500 and
                   resize(iplen, 12) + 14 <= resize(e_len, 12) and is_me_ip;
          is_echo := ip_ok and hdr(23) = x"01" and hdr(34) = x"08";
          is_tcp23 := ip_ok and hdr(23) = x"06" and iplen >= 40 and
                      hdr(36) = x"00" and hdr(37) = x"17";
          if is_arp and cpu_arp = '0' then
            -- answer it ourselves (when the send buffer is free)
            if etx_go = etx_done_s(1) then
              for j in 0 to 5 loop t_dmac(j) <= hdr(22 + j); end loop;
              for j in 0 to 3 loop t_dip(j) <= hdr(28 + j); end loop;
              bmode <= B_ARP; e_i <= (others => '0');
              pass(sl2i(e_slot)) <= '0';
              e_state <= E_B_HDR;
            end if;
          elsif is_echo and cpu_arp = '0' then
            if etx_go = etx_done_s(1) then
              -- the reply's checksum: type 8 -> 0 adds $0800
              u16 := unsigned(hdr(36)) & unsigned(hdr(37));
              echo_cs <= fold(resize(u16, 28) + x"0000800");
              e_end <= resize(iplen, 11) + 14;
              bmode <= B_ECHO;
              e_i <= (others => '0');
              er_addr <= (others => '0');
              pass(sl2i(e_slot)) <= '0';
              e_state <= E_B_ECHO_W;
            end if;
          elsif is_tcp23 then
            pass(sl2i(e_slot)) <= '0';
            doff := unsigned(hdr(46)(7 downto 4)) & "00";
            p_off <= to_unsigned(34, 11) + resize(doff, 11);
            if doff < 20 or resize(doff, 16) + 20 > iplen then
              e_state <= E_DONE;             -- broken
            else
              p_len <= resize(iplen - 20 - resize(doff, 16), 11);
              e_state <= E_TCP;
            end if;
          else
            pass(sl2i(e_slot)) <= cpu_rx;
            e_state <= E_DONE;
          end if;

        when E_DONE =>                       -- finished with this slot
          eng_cnt <= eng_cnt + 1;
          e_state <= E_IDLE;

        -------------------------------------------- TCP to port 23
        when E_TCP =>
          fl := hdr(47);
          u32 := unsigned(hdr(38)) & unsigned(hdr(39)) & unsigned(hdr(40)) & unsigned(hdr(41));   -- seq
          d32 := unsigned(hdr(42)) & unsigned(hdr(43)) & unsigned(hdr(44)) & unsigned(hdr(45));   -- ack
          match := tcp_state /= S_LISTEN and
                   hdr(26) = p_ip(0) and hdr(27) = p_ip(1) and hdr(28) = p_ip(2) and
                   hdr(29) = p_ip(3) and unsigned(hdr(34)) & unsigned(hdr(35)) = p_port;
          p_seq <= u32;
          p_fin <= fl(0);
          e_state <= E_DONE;
          if fl(2) = '1' then
            -- RST: the other end gave up
            if match then tcp_state <= S_LISTEN; end if;
          elsif fl(1) = '1' and fl(4) = '0' then
            -- SYN: a new connection (it replaces any old one)
            for j in 0 to 5 loop p_mac(j) <= hdr(6 + j); end loop;
            for j in 0 to 3 loop p_ip(j) <= hdr(26 + j); end loop;
            p_port  <= unsigned(hdr(34)) & unsigned(hdr(35));
            p_win   <= unsigned(hdr(48)) & unsigned(hdr(49));
            rcv_nxt <= u32 + 1;
            iss     <= tick;
            snd_una <= tick;
            snd_nxt <= tick;
            out_end <= tick + 1;
            greet_n <= "1100";
            bin_rx <= '0';
            bin_tx <= '0';
            tcp_state <= S_SYNRCVD;
            need_synack <= '1';
            need_ack <= '0';
            need_fin <= '0';
            retries <= (others => '0');
            tf <= F_NORM;
            tf_cr <= '0';
          elsif not match then
            -- not ours: reset it
            for j in 0 to 5 loop r_dmac(j) <= hdr(6 + j); end loop;
            for j in 0 to 3 loop r_dip(j) <= hdr(26 + j); end loop;
            r_port <= unsigned(hdr(34)) & unsigned(hdr(35));
            if fl(4) = '1' then
              r_seq <= d32; r_ack <= (others => '0'); r_flags <= x"04";
            else
              r_seq <= (others => '0'); r_flags <= x"14";
              n := resize(p_len, 32) + u32;
              if fl(0) = '1' then n := n + 1; end if;
              r_ack <= n;
            end if;
            need_rst <= '1';
          else
            p_win <= unsigned(hdr(48)) & unsigned(hdr(49));
            if fl(4) = '1' then
              if tcp_state = S_SYNRCVD and d32 = iss + 1 then
                tcp_state <= S_ESTAB;
                snd_una <= d32;
                snd_nxt <= d32;
                greet_n <= "0000";           -- the telnet options go first
                retries <= (others => '0');
              elsif tcp_state = S_ESTAB then
                n   := d32 - snd_una;
                w32 := snd_nxt - snd_una;
                if n /= 0 and n <= w32 then
                  snd_una <= d32;
                  rto_cnt <= (others => '0');
                  retries <= (others => '0');
                end if;
              end if;
            end if;
            if p_len /= 0 then
              need_ack <= '1';
              if u32 = rcv_nxt and p_len <= 64 and resize(p_len, 10) <= in_free then
                e_i <= (others => '0');
                er_addr <= p_off;
                e_state <= E_COPY_W;
              end if;                        -- (else: out of order or no room: ack)
            elsif fl(0) = '1' then
              e_state <= E_FIN;
            end if;
          end if;

        when E_COPY_W =>
          e_state <= E_COPY_R;
        when E_COPY_R =>
          if stolen = '1' then
            e_state <= E_COPY_W;
          else
            -- telnet: drop option talk (IAC ...), and the LF or NUL after CR
            pb := rxq;
            push := false;
            case tf is
              when F_NORM =>
                if pb = x"FF" then
                  tf <= F_IAC;
                elsif tf_cr = '1' and bin_rx = '0' and (pb = x"0A" or pb = x"00") then
                  tf_cr <= '0';
                else
                  push := true;
                  if pb = x"0D" then tf_cr <= '1'; else tf_cr <= '0'; end if;
                end if;
              when F_IAC =>
                if pb = x"FF" then
                  push := true; tf <= F_NORM;
                elsif pb = x"F3" then          -- BREAK: reset the computer
                  tn_break <= '1'; tf <= F_NORM;
                elsif pb = x"FA" then
                  tf <= F_SB;
                elsif pb = x"FB" or pb = x"FC" or pb = x"FD" or pb = x"FE" then
                  tf <= F_OPT; tf_cmd <= pb;
                else
                  tf <= F_NORM;
                end if;
              when F_OPT =>
                tf <= F_NORM;
                if pb = x"00" then           -- BINARY: the client's answers
                  case tf_cmd is
                    when x"FB"  => bin_rx <= '1';       -- WILL: it sends binary
                    when x"FC"  => bin_rx <= '0';       -- WONT
                    when x"FD"  => bin_tx <= '1';       -- DO: we may send binary
                    when others => bin_tx <= '0';       -- DONT
                  end case;
                end if;
              when F_SB =>
                if pb = x"FF" then tf <= F_SBIAC; end if;
              when F_SBIAC =>
                if pb = x"F0" then tf <= F_NORM; else tf <= F_SB; end if;
            end case;
            if push then
              in_we <= '1';
              in_wa <= in_head + in_count(5 downto 0);
              in_wd <= pb;
            end if;
            e_state <= E_COPY_N;
          end if;
        when E_COPY_N =>                     -- (in_count moves this clock)
          if e_i = p_len - 1 then
            rcv_nxt <= rcv_nxt + resize(p_len, 32);
            if p_fin = '1' then
              e_state <= E_FIN;
            else
              e_state <= E_DONE;
            end if;
          else
            e_i <= e_i + 1;
            er_addr <= er_addr + 1;
            e_state <= E_COPY_W;
          end if;

        when E_FIN =>
          -- the other end closes: if it is in order, answer FIN ACK and listen
          if p_seq + resize(p_len, 32) = rcv_nxt then
            rcv_nxt <= rcv_nxt + 1;
            need_fin <= '1';
            need_ack <= '0';
          end if;
          e_state <= E_DONE;

        -------------------------------------------- build: the header
        when E_B_HDR =>
          if tw_req = '0' then
            k := to_integer(e_i);
            tw_addr <= e_i;
            tw_data <= hb;
            tw_req  <= '1';
            -- checksums, byte by byte: IP header 14-33, TCP from 34
            if k >= 14 and k <= 33 then
              if e_i(0) = '0' then cs_ip <= cs_ip + (resize(unsigned(hb), 20) & x"00");
              else cs_ip <= cs_ip + resize(unsigned(hb), 28); end if;
            elsif k >= 34 then
              if e_i(0) = '0' then cs_tcp <= cs_tcp + (resize(unsigned(hb), 20) & x"00");
              else cs_tcp <= cs_tcp + resize(unsigned(hb), 28); end if;
            end if;
            if k = 0 then
              cs_ip <= (others => '0');
              cs_tcp <= (others => '0');
            end if;
            if bmode = B_ARP and k = 41 then
              etx_len <= to_unsigned(42, 11);
              e_state <= E_B_SEND;
            elsif bmode = B_TCP and k = 53 then
              if t_dlen = 0 then
                e_state <= E_B_CS1;
              else
                ring_ra <= std_logic_vector(t_seq(9 downto 0));
                e_i <= e_i + 1;
                e_state <= E_B_DATA_W;
              end if;
            else
              e_i <= e_i + 1;
            end if;
          end if;

        -------------------------------------------- build: the data, from the ring
        when E_B_DATA_W =>                   -- the ring address is on the RAM
          e_state <= E_B_DATA_R;
        when E_B_DATA_R =>
          if tw_req = '0' then
            tw_addr <= e_i;
            tw_data <= ring_q;
            tw_req  <= '1';
            if e_i(0) = '0' then cs_tcp <= cs_tcp + (resize(unsigned(ring_q), 20) & x"00");
            else cs_tcp <= cs_tcp + resize(unsigned(ring_q), 28); end if;
            if e_i = t_dlen + 53 then
              e_state <= E_B_CS1;
            else
              e_i <= e_i + 1;
              ring_ra <= std_logic_vector(unsigned(ring_ra) + 1);
              e_state <= E_B_DATA_W;
            end if;
          end if;

        -------------------------------------------- build: the checksums
        when E_B_CS1 =>                      -- the pseudo-header
          cs_tcp <= cs_tcp + (resize(unsigned(myip(0)) & unsigned(myip(1)), 28)) +
                    (resize(unsigned(myip(2)) & unsigned(myip(3)), 28)) +
                    (resize(unsigned(t_dip(0)) & unsigned(t_dip(1)), 28)) +
                    (resize(unsigned(t_dip(2)) & unsigned(t_dip(3)), 28)) +
                    resize(t_dlen, 28) + 26;            -- protocol 6 + header 20
          e_state <= E_B_CS2;
        when E_B_CS2 =>
          if tw_req = '0' then
            u16 := not fold(cs_ip);
            tw_addr <= to_unsigned(24, 11); tw_data <= std_logic_vector(u16(15 downto 8));
            tw_req <= '1';
            cs_fin <= u16;
            e_state <= E_B_CS3;
          end if;
        when E_B_CS3 =>
          if tw_req = '0' then
            tw_addr <= to_unsigned(25, 11); tw_data <= std_logic_vector(cs_fin(7 downto 0));
            tw_req <= '1';
            cs_fin <= not fold(cs_tcp);
            e_state <= E_B_CS4;
          end if;
        when E_B_CS4 =>
          if tw_req = '0' then
            tw_addr <= to_unsigned(50, 11); tw_data <= std_logic_vector(cs_fin(15 downto 8));
            tw_req <= '1';
            etx_len <= t_dlen + 54;
            e_i <= to_unsigned(51, 11);      -- (the last byte, in E_B_SEND)
            e_state <= E_B_SEND;
          end if;

        -------------------------------------------- build: a ping reply
        when E_B_ECHO_W =>
          e_state <= E_B_ECHO_R;
        when E_B_ECHO_R =>
          if stolen = '1' then
            e_state <= E_B_ECHO_W;
          elsif tw_req = '0' then
            k := to_integer(e_i);
            b := rxq;
            case k is
              when 0 to 5   => b := hdr(6 + k);          -- back to the sender
              when 6 to 11  => b := mac(k - 6);
              when 26 to 29 => b := myip(k - 26);
              when 30 to 33 => b := hdr(k - 4);
              when 34       => b := x"00";               -- echo reply
              when 36       => b := std_logic_vector(echo_cs(15 downto 8));
              when 37       => b := std_logic_vector(echo_cs(7 downto 0));
              when others   => null;
            end case;
            tw_addr <= e_i;
            tw_data <= b;
            tw_req  <= '1';
            e_state <= E_B_ECHO_N;
          end if;
        when E_B_ECHO_N =>
          if e_i = e_end - 1 then
            etx_len <= e_end;
            e_i <= (others => '1');           -- (no last byte to write)
            e_state <= E_B_SEND;
          else
            e_i <= e_i + 1;
            er_addr <= er_addr + 1;
            e_state <= E_B_ECHO_W;
          end if;

        -------------------------------------------- send it
        when E_B_SEND =>
          if tw_req = '0' then
            if bmode = B_TCP and e_i = 51 then
              tw_addr <= e_i; tw_data <= std_logic_vector(cs_fin(7 downto 0));
              tw_req <= '1';
              e_i <= (others => '1');
            else
              etx_go <= not etx_go;
              ip_id <= ip_id + 1;
              if bmode = B_TCP then
                e_state <= E_IDLE;           -- (built from E_IDLE: no slot)
              else
                e_state <= E_DONE;           -- an answer to a frame: next slot
              end if;
            end if;
          end if;
      end case;
    end if;
  end process;

  ---------------------------------------------------------------- receive
  process (rx_clk)
    variable b : std_logic_vector(7 downto 0);
    variable n : integer range 0 to 7;
  begin
    if rising_edge(rx_clk) then
      rxd_r  <= rxd;                 -- in the I/O cells
      rxdv_r <= rx_dv;
      rxer_r <= rx_er;
      rd_cnt_s <= rd_cnt_s(1 downto 0) & bin2gray(rd_cnt);
      rx_we <= '0';

      case rx_state is
        when R_IDLE =>
          if rxdv_r = '1' then
            if rxd_r = "0101" then
              rx_state <= R_PRE;
            else
              rx_state <= R_SKIP;
            end if;
          end if;

        when R_PRE =>
          if rxdv_r = '0' then
            rx_state <= R_IDLE;
          elsif rxd_r = "1101" then          -- start of frame
            rx_state <= R_DATA;
            rx_half  <= '0';
            rx_cnt   <= (others => '0');
            rx_crc   <= (others => '1');
            rx_me    <= '1';
            rx_bc    <= '1';
            -- room for it? (both slots full: drop it)
            if wr_cnt - gray2bin(rd_cnt_s(3 downto 2)) = 2 then
              rx_ok <= '0';
              lost_t <= not lost_t;
            else
              rx_ok <= '1';
            end if;
          elsif rxd_r /= "0101" then
            rx_state <= R_SKIP;
          end if;

        when R_DATA =>
          if rxdv_r = '1' then
            rx_crc <= crc4(rx_crc, rxd_r);
            if rxer_r = '1' then
              rx_ok <= '0';
            end if;
            if rx_half = '0' then
              rx_lo   <= rxd_r;
              rx_half <= '1';
            else
              rx_half <= '0';
              b := rxd_r & rx_lo;
              rx_wdata <= b;
              rx_waddr <= std_logic_vector(slot_base(wr_cnt(0)) + rx_cnt);
              if rx_cnt < 1536 then
                rx_we <= rx_ok;              -- never into a slot still full
              else
                rx_ok <= '0';                -- too long
              end if;
              rx_cnt <= rx_cnt + 1;
              if rx_cnt < 6 then
                n := to_integer(rx_cnt(2 downto 0));
                if b /= mac(n) then rx_me <= '0'; end if;
                if b /= x"FF"   then rx_bc <= '0'; end if;
              end if;
            end if;
          else
            -- end of frame: keep it if it is whole, good, and ours
            if rx_ok = '1' and rx_half = '0' and rx_crc = RESIDUE and
               rx_cnt >= 64 and (rx_me = '1' or rx_bc = '1' or promisc = '1') then
              rx_len(to_integer(wr_cnt(0 downto 0))) <= rx_cnt(10 downto 0) - 4;
              wr_cnt <= wr_cnt + 1;
            end if;
            rx_state <= R_IDLE;
          end if;

        when R_SKIP =>
          if rxdv_r = '0' then
            rx_state <= R_IDLE;
          end if;
      end case;
    end if;
  end process;

  ---------------------------------------------------------------- send
  process (tx_clk)
    variable nib : std_logic_vector(3 downto 0);
    variable len : unsigned(10 downto 0);
  begin
    if rising_edge(tx_clk) then
      tx_go_s  <= tx_go_s(1 downto 0) & tx_go;
      etx_go_s <= etx_go_s(1 downto 0) & etx_go;

      case tx_state is
        when T_IDLE =>
          tx_en <= '0';
          if tx_go_s(2) /= tx_done or etx_go_s(2) /= etx_done then
            if tx_go_s(2) /= tx_done then
              tx_buf <= '0'; len := tx_len;
            else
              tx_buf <= '1'; len := etx_len;
            end if;
            tx_len_r <= len;
            if len < 60 then
              tx_len_s <= to_unsigned(60, 11);
            else
              tx_len_s <= len;
            end if;
            tx_state <= T_PRE;
            tx_n     <= (others => '0');
            tx_raddr <= (others => '0');
          end if;

        when T_PRE =>                       -- 15 x 5, then D
          tx_en <= '1';
          if tx_n = 15 then
            txd <= "1101";
            tx_state <= T_DATA;
            tx_i     <= (others => '0');
            tx_half  <= '0';
            tx_crc   <= (others => '1');
            tx_raddr <= to_unsigned(1, 11);
          else
            txd <= "0101";
          end if;
          tx_n <= tx_n + 1;

        when T_DATA =>
          if tx_half = '0' then
            -- bytes past the length (padding up to 60) are zeros
            if tx_i < tx_len_r then
              tx_cur <= tx_q;
              nib := tx_q(3 downto 0);
            else
              tx_cur <= x"00";
              nib := "0000";
            end if;
            tx_half <= '1';
          else
            nib := tx_cur(7 downto 4);
            tx_half <= '0';
            tx_i <= tx_i + 1;
            tx_raddr <= tx_raddr + 1;
            if tx_i = tx_len_s - 1 then
              tx_state <= T_FCS;
              tx_n <= (others => '0');
            end if;
          end if;
          txd <= nib;
          tx_crc <= crc4(tx_crc, nib);

        when T_FCS =>                        -- the inverted CRC, low nibble first
          txd <= not tx_crc(3 downto 0);
          tx_crc <= x"0" & tx_crc(31 downto 4);
          tx_n <= tx_n + 1;
          if tx_n = 7 then
            tx_state <= T_GAP;
            tx_n <= (others => '0');
          end if;

        when T_GAP =>                        -- 12 bytes between frames
          tx_en <= '0';
          txd <= "0000";
          tx_n <= tx_n + 1;
          if tx_n = 23 then
            if tx_buf = '0' then
              tx_done <= tx_go_s(2);
            else
              etx_done <= etx_go_s(2);
            end if;
            tx_state <= T_IDLE;
          end if;
      end case;
    end if;
  end process;

  ---------------------------------------------------------------- MDIO
  -- PHY reset after power-up, then the set-up writes, then the CPU's port
  phy_rst_n <= phy_rel and not phy_rst_reg;

  mdc  <= md_mdc when init_busy = '1' else md_reg(0);
  mdio <= md_out when init_busy = '1' and md_run = '1' else
          md_reg(1) when init_busy = '0' and md_reg(2) = '1' else 'Z';

  process (clk)
  begin
    if rising_edge(clk) then
      if por_cnt(RST_BITS) = '1' then
        phy_rel <= '1';
      end if;
      if por_cnt(WAIT_BITS) = '0' then
        por_cnt <= por_cnt + 1;
      elsif init_busy = '1' then
        md_div <= md_div + 1;
        if md_div = 0 then
          if md_run = '0' then
            -- next write: 32 x 1, 01 (start), 01 (write), PHY, register, 10, data
            md_run <= '1';
            md_bit <= (others => '0');
            if md_step = '0' then
              md_frame <= x"FFFFFFFF" & "0101" & std_logic_vector(md_phy) &
                          "01001" & "10" & x"0000";
            else
              md_frame <= x"FFFFFFFF" & "0101" & std_logic_vector(md_phy) &
                          "00000" & "10" & x"1200";
            end if;
          elsif md_mdc = '1' then
            -- falling edge: next bit
            md_mdc <= '0';
            if md_bit = 64 then
              md_run <= '0';
              md_out <= '1';
              md_step <= not md_step;
              if md_step = '1' then
                md_phy <= md_phy + 1;
                if md_phy = 31 then
                  init_busy <= '0';
                end if;
              end if;
            else
              md_out   <= md_frame(63);
              md_frame <= md_frame(62 downto 0) & '1';
              md_bit   <= md_bit + 1;
            end if;
          else
            if md_bit /= 0 then
              md_mdc <= '1';                 -- the PHY takes the bit here
            else
              md_mdc <= '0';
              md_out   <= md_frame(63);
              md_frame <= md_frame(62 downto 0) & '1';
              md_bit   <= md_bit + 1;
            end if;
          end if;
        end if;
      end if;
    end if;
  end process;

end architecture;
