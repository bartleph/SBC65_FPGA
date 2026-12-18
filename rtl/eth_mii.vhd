-- ============================================================================
-- eth_mii.vhd  -  Ethernet for the 65C02 SBC (10CL025 build): a small MAC
-- for the daughter board's RTL8211EG, used in MII mode (10/100 Mbit/s).
--
-- The hardware does the wire-level work: preamble, checksum (CRC-32) and
-- padding on the way out; on the way in it checks the checksum and keeps
-- only frames for this MAC address or for everyone (broadcast). The CPU
-- builds and reads whole frames (from the destination address to the end
-- of the data, no checksum) through a pointer and a data port.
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
--   9-E RW this machine's MAC address (default 02:65:02:00:00:01)
--   F  R  $45 ("E": the Ethernet port is here); W: b0 = 1 take every frame
--
-- Set-up: the PHY is held in reset for 20 ms after the FPGA starts (so it
-- reads its strap pins from the board's resistors), then after 160 ms this
-- unit writes, over MDIO, to every PHY address: register 9 = 0 (do not
-- offer 1000 Mbit/s) and register 0 = $1200 (restart negotiation), so the
-- link always comes up at 100 (or 10) Mbit/s, which MII can carry.
--
-- Clocks: the CPU side runs on clk50; receive on the PHY's RXCLK and
-- send on its TXCLK (25 MHz at 100 Mbit/s, 2.5 MHz at 10).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- dual-clock RAM: write on one clock, read on the other ------------------
entity eth_ram is
  generic (ABITS : natural := 11);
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
  type mem_t is array (0 to 2**ABITS - 1) of std_logic_vector(7 downto 0);
  signal mem : mem_t := (others => x"00");
begin
  process (wclk)
  begin
    if rising_edge(wclk) then
      if we = '1' then
        mem(to_integer(unsigned(waddr))) <= din;
      end if;
    end if;
  end process;

  process (rclk)
  begin
    if rising_edge(rclk) then
      dout <= mem(to_integer(unsigned(raddr)));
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
    MDC_BITS  : natural := 4      -- MDC = clk50 / 2^(MDC_BITS+1) (1.6 MHz)
  );
  port (
    clk     : in  std_logic;                     -- 50 MHz
    rst     : in  std_logic;                     -- CPU reset
    -- CPU side: written at the bus strobe, read data from 'rd'
    wr      : in  std_logic;                     -- write strobe
    a       : in  std_logic_vector(3 downto 0);  -- register written
    din     : in  std_logic_vector(7 downto 0);
    rd      : in  std_logic;                     -- the clock the read data is taken:
                                                 -- side effects happen at it
    ra      : in  std_logic_vector(3 downto 0);  -- register read
    dout    : out std_logic_vector(7 downto 0);  -- combinational on 'ra'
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

  constant RESIDUE : std_logic_vector(31 downto 0) := x"DEBB20E3";

  -- CPU side
  type mac_t is array (0 to 5) of std_logic_vector(7 downto 0);
  signal mac      : mac_t := (x"02", x"65", x"02", x"00", x"00", x"01");
  signal promisc  : std_logic := '0';
  signal ptr      : unsigned(10 downto 0) := (others => '0');
  signal ptr_tx   : std_logic := '0';
  signal tx_len   : unsigned(10 downto 0) := (others => '0');
  signal rd_cnt   : unsigned(1 downto 0) := "00";      -- frames finished with
  signal wr_cnt_s : std_logic_vector(3 downto 0) := (others => '0');  -- 2 x 2-bit sync
  signal frames_in: unsigned(1 downto 0);
  signal tx_go    : std_logic := '0';                  -- toggles to send
  signal tx_done_s: std_logic_vector(1 downto 0) := "00";
  signal lost_s   : std_logic_vector(1 downto 0) := "00";
  signal lost_seen: std_logic := '0';
  signal lost_flag: std_logic := '0';
  signal rxq, txq_cpu : std_logic_vector(7 downto 0);
  signal rx_raddr : std_logic_vector(11 downto 0);
  signal tx_we    : std_logic;
  signal tx_waddr : std_logic_vector(10 downto 0);

  -- receive side (rx_clk)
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
  signal rx_me    : std_logic := '0';      -- destination is this MAC so far
  signal rx_bc    : std_logic := '0';      -- destination is broadcast so far
  signal rx_we    : std_logic := '0';
  signal rx_waddr : std_logic_vector(11 downto 0) := (others => '0');
  signal rx_wdata : std_logic_vector(7 downto 0) := x"00";
  signal wr_cnt   : unsigned(1 downto 0) := "00";      -- frames received
  signal rd_cnt_s : std_logic_vector(3 downto 0) := (others => '0');
  type len_t is array (0 to 1) of unsigned(10 downto 0);
  signal rx_len   : len_t := (others => (others => '0'));
  signal lost_t   : std_logic := '0';      -- toggles when a frame is dropped

  -- send side (tx_clk)
  type tx_state_t is (T_IDLE, T_PRE, T_DATA, T_FCS, T_GAP);
  signal tx_state : tx_state_t := T_IDLE;
  signal tx_go_s  : std_logic_vector(2 downto 0) := "000";
  signal tx_done  : std_logic := '0';
  signal tx_n     : unsigned(5 downto 0) := (others => '0');   -- nibble counter
  signal tx_i     : unsigned(10 downto 0) := (others => '0');  -- byte index
  signal tx_raddr : unsigned(10 downto 0) := (others => '0');
  signal tx_q     : std_logic_vector(7 downto 0);
  signal tx_cur   : std_logic_vector(7 downto 0) := x"00";
  signal tx_half  : std_logic := '0';
  signal tx_crc   : std_logic_vector(31 downto 0) := (others => '1');
  signal tx_len_s : unsigned(10 downto 0) := (others => '0');

  -- MDIO
  signal por_cnt  : unsigned(WAIT_BITS downto 0) := (others => '0');
  signal phy_rel  : std_logic := '0';      -- power-up reset of the PHY over
  signal phy_rst_reg : std_logic := '0';
  signal md_reg   : std_logic_vector(2 downto 0) := "000";   -- MDC, out, drive
  signal md_in    : std_logic_vector(1 downto 0) := "11";
  signal init_busy: std_logic := '1';
  signal md_div   : unsigned(MDC_BITS downto 0) := (others => '0');
  signal md_frame : std_logic_vector(63 downto 0) := (others => '1');
  signal md_bit   : unsigned(6 downto 0) := (others => '0');
  signal md_phy   : unsigned(4 downto 0) := (others => '0');
  signal md_step  : std_logic := '0';    -- 0: register 9, 1: register 0
  signal md_mdc   : std_logic := '0';
  signal md_out   : std_logic := '1';
  signal md_run   : std_logic := '0';

begin

  ---------------------------------------------------------------- buffers
  -- received frames: two 2K slots, written by the receiver
  u_rxram : entity work.eth_ram
    generic map (ABITS => 12)
    port map (wclk => rx_clk, we => rx_we, waddr => rx_waddr, din => rx_wdata,
              rclk => clk, raddr => rx_raddr, dout => rxq);

  -- the frame to send: written by the CPU, read by the transmitter
  u_txram : entity work.eth_ram
    generic map (ABITS => 11)
    port map (wclk => clk,
              we => tx_we, waddr => tx_waddr, din => din,
              rclk => tx_clk, raddr => std_logic_vector(tx_raddr), dout => tx_q);

  -- the CPU reads the transmit buffer back through a copy on its own clock
  -- (only for checking; costs one more RAM block, so it reads $00 instead)
  txq_cpu <= x"00";
  rx_raddr <= std_logic_vector(rd_cnt(0 downto 0)) & std_logic_vector(ptr);
  tx_we    <= wr and ptr_tx when a = x"3" else '0';
  tx_waddr <= std_logic_vector(ptr);

  ---------------------------------------------------------------- CPU side
  frames_in <= gray2bin(wr_cnt_s(3 downto 2)) - rd_cnt;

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

      if wr = '1' then
        case a is
          when x"0" =>
            if din(0) = '1' and frames_in /= 0 then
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
          when x"9" => mac(0) <= din;
          when x"A" => mac(1) <= din;
          when x"B" => mac(2) <= din;
          when x"C" => mac(3) <= din;
          when x"D" => mac(4) <= din;
          when x"E" => mac(5) <= din;
          when x"F" => promisc <= din(0);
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
        phy_rst_reg <= '0';
        md_reg <= "000";
      end if;
    end if;
  end process;

  process (ra, frames_in, tx_go, tx_done_s, init_busy, lost_flag, ptr, ptr_tx,
           rxq, txq_cpu, rx_len, rd_cnt, tx_len, md_reg, phy_rst_reg, md_in, mac)
    variable len : unsigned(10 downto 0);
  begin
    len := rx_len(to_integer(rd_cnt(0 downto 0)));
    case ra is
      when x"0" =>
        if frames_in /= 0 then
          dout <= "0000" & lost_flag & (not init_busy) & (tx_go xor tx_done_s(1)) & '1';
        else
          dout <= "0000" & lost_flag & (not init_busy) & (tx_go xor tx_done_s(1)) & '0';
        end if;
      when x"1" => dout <= std_logic_vector(ptr(7 downto 0));
      when x"2" => dout <= ptr_tx & "0000" & std_logic_vector(ptr(10 downto 8));
      when x"3" => if ptr_tx = '1' then dout <= txq_cpu; else dout <= rxq; end if;
      when x"4" => dout <= std_logic_vector(len(7 downto 0));
      when x"5" => dout <= "00000" & std_logic_vector(len(10 downto 8));
      when x"6" => dout <= std_logic_vector(tx_len(7 downto 0));
      when x"7" => dout <= "00000" & std_logic_vector(tx_len(10 downto 8));
      when x"8" => dout <= "00" & init_busy & md_in(1) & phy_rst_reg & md_reg;
      when x"9" => dout <= mac(0);
      when x"A" => dout <= mac(1);
      when x"B" => dout <= mac(2);
      when x"C" => dout <= mac(3);
      when x"D" => dout <= mac(4);
      when x"E" => dout <= mac(5);
      when others => dout <= x"45";
    end case;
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
              rx_waddr <= std_logic_vector(wr_cnt(0) & rx_cnt(10 downto 0));
              if rx_cnt(11) = '0' then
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
  begin
    if rising_edge(tx_clk) then
      tx_go_s <= tx_go_s(1 downto 0) & tx_go;

      case tx_state is
        when T_IDLE =>
          tx_en <= '0';
          if tx_go_s(2) /= tx_done then
            tx_len_s <= tx_len;
            if tx_len < 60 then tx_len_s <= to_unsigned(60, 11); end if;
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
            if tx_i < tx_len then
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
            tx_done  <= tx_go_s(2);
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
