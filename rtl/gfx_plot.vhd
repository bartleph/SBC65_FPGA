-- ============================================================================
-- gfx_plot.vhd - the 10CL025 build's graphics registers and plotter
--
-- The graphics screen is 320 x 200 pixels in 4 colours: 16K of M9K (in the
-- top level), 80 bytes a line, 4 pixels a byte with the left one in bits
-- 7-6. vdu_vga.vhd shows it double size under the text.
--
--   $C0E0  mode: bit 0 = graphics on, bit 1 = text off
--   $C0E1  X low     $C0E2  X high (bit 0)     X 0-319
--   $C0E3  Y 0-199
--   $C0E4  colour 0-3
--   $C0E5  write: 1 = plot (X,Y) in the colour, 2 = clear the screen to the
--          colour, 3 = read the pixel at (X,Y) into $C0E6. Points off the
--          screen are ignored. Read: bit 7 = busy (a clear takes 0.33 ms).
--   $C0E6  the pixel read by command 3 (also set by a plot: what was there)
--   $C0E8-$C0EB  the ANSI colour (0-15) shown for colours 0-3
--   $C0EF  reads $47: the graphics are here
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gfx_plot is
  port (
    clk     : in  std_logic;
    rst     : in  std_logic;
    wr      : in  std_logic;                        -- one clock: write din to reg a
    a       : in  std_logic_vector(3 downto 0);     -- register written
    din     : in  std_logic_vector(7 downto 0);
    ra      : in  std_logic_vector(3 downto 0);     -- register read
    dout    : out std_logic_vector(7 downto 0);
    -- the graphics RAM's CPU-side port
    m_addr  : out std_logic_vector(13 downto 0);
    m_we    : out std_logic;
    m_din   : out std_logic_vector(7 downto 0);
    m_q     : in  std_logic_vector(7 downto 0);     -- 1 clock after m_addr
    -- to the VDU
    gmode   : out std_logic_vector(1 downto 0);
    gpal    : out std_logic_vector(15 downto 0)
  );
end entity;

architecture rtl of gfx_plot is
  signal mode_r : std_logic_vector(1 downto 0) := "00";
  signal pal_r  : std_logic_vector(15 downto 0) := x"FB90";   -- white yellow red black
  signal gx     : unsigned(8 downto 0) := (others => '0');
  signal gy     : unsigned(7 downto 0) := (others => '0');
  signal gcol   : std_logic_vector(1 downto 0) := "00";
  signal gread  : std_logic_vector(1 downto 0) := "00";
  type st_t is (G_IDLE, G_RD, G_WAIT, G_MOD, G_CLR);
  signal st     : st_t := G_IDLE;
  signal cmd    : std_logic_vector(1 downto 0) := "00";
  signal addr   : unsigned(13 downto 0) := (others => '0');
  signal we     : std_logic := '0';
  signal wdata  : std_logic_vector(7 downto 0) := (others => '0');
  signal shift  : unsigned(1 downto 0) := "00";
  signal busy   : std_logic_vector(7 downto 0);
begin
  busy   <= x"00" when st = G_IDLE else x"80";
  gmode  <= mode_r;
  gpal   <= pal_r;
  m_addr <= std_logic_vector(addr);
  m_we   <= we;
  m_din  <= wdata;

  with ra select dout <=
    "000000" & mode_r                    when x"0",
    std_logic_vector(gx(7 downto 0))     when x"1",
    "0000000" & gx(8)                    when x"2",
    std_logic_vector(gy)                 when x"3",
    "000000" & gcol                      when x"4",
    busy                                 when x"5",
    "000000" & gread                     when x"6",
    x"0" & pal_r(3 downto 0)             when x"8",
    x"0" & pal_r(7 downto 4)             when x"9",
    x"0" & pal_r(11 downto 8)            when x"A",
    x"0" & pal_r(15 downto 12)           when x"B",
    x"47"                                when x"F",
    x"FF"                                when others;

  process (clk)
    variable b : std_logic_vector(7 downto 0);
  begin
    if rising_edge(clk) then
      we <= '0';
      if rst = '1' then
        mode_r <= "00";
        pal_r  <= x"FB90";
        st     <= G_IDLE;
      else
        if wr = '1' then
          case a is
            when x"0" => mode_r <= din(1 downto 0);
            when x"1" => gx(7 downto 0) <= unsigned(din);
            when x"2" => gx(8) <= din(0);
            when x"3" => gy <= unsigned(din);
            when x"4" => gcol <= din(1 downto 0);
            when x"5" =>
              if st = G_IDLE then
                cmd <= din(1 downto 0);
                if din(1 downto 0) = "10" then               -- clear
                  addr  <= (others => '0');
                  wdata <= gcol & gcol & gcol & gcol;
                  st    <= G_CLR;
                elsif din(1 downto 0) /= "00" and gx < 320 and gy < 200 then
                  -- plot or read: the byte at y * 80 + x / 4
                  addr  <= resize(gy * to_unsigned(80, 7), 14) + resize(gx(8 downto 2), 14);
                  shift <= gx(1 downto 0);
                  st    <= G_RD;
                end if;
              end if;
            when x"8" => pal_r(3 downto 0)   <= din(3 downto 0);
            when x"9" => pal_r(7 downto 4)   <= din(3 downto 0);
            when x"A" => pal_r(11 downto 8)  <= din(3 downto 0);
            when x"B" => pal_r(15 downto 12) <= din(3 downto 0);
            when others => null;
          end case;
        end if;
        case st is
          when G_IDLE => null;
          when G_RD   => st <= G_WAIT;               -- the RAM takes the address
          when G_WAIT => st <= G_MOD;                -- m_q holds the byte
          when G_MOD  =>
            b := m_q;
            case shift is
              when "00"   => gread <= b(7 downto 6); b(7 downto 6) := gcol;
              when "01"   => gread <= b(5 downto 4); b(5 downto 4) := gcol;
              when "10"   => gread <= b(3 downto 2); b(3 downto 2) := gcol;
              when others => gread <= b(1 downto 0); b(1 downto 0) := gcol;
            end case;
            if cmd = "01" then
              wdata <= b;
              we    <= '1';
            end if;
            st <= G_IDLE;
          when G_CLR  =>
            we <= '1';
            if we = '1' then
              if addr = 16383 then
                we <= '0';
                st <= G_IDLE;
              else
                addr <= addr + 1;
              end if;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
