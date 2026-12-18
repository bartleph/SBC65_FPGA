-- ============================================================================
-- vdu_vga.vhd - 80 x 32 text on a VGA monitor, 640 x 480 at 60 Hz
--
-- The same job as vdu_composite.vhd, for the VGA socket on the QMTECH
-- daughter board (RGB565 through resistors).
--
--   Timing        : 640 x 480, 60 Hz. Pixel clock 25 MHz (the board's
--                   50 MHz / 2; monitors accept it for 25.175 MHz).
--                   800 pixels x 525 lines; both syncs negative.
--   Terminal      : 80 columns of 8 pixels = the full 640 width. The 5x7
--                   font sits in the left 6 pixels of each cell. Rows are
--                   15 lines: font lines 0-6 shown twice, line 7 once, so
--                   32 rows fill the 480 lines exactly.
--   OSI mode      : osi='1': 64 columns of 8x8 cells (512 pixels, centred),
--                   all 256 font codes as stored, no inverse, no cursor.
--   Screen memory : 4K, row-major, 128 bytes per row (byte at row*128+col),
--                   read through the second port; data 1 clock after addr.
--   Inverse       : terminal codes $80-$FF are shown inverted (all 8 pixels,
--                   so inverse words join up).
--   Cursor        : the character at (cur_row, cur_col) is inverted,
--                   blinking ~1 Hz.
--   Colour        : each cell has an attribute byte (attr_q, read from the
--                   attribute RAM at the same address as the character; see
--                   terminal.vhd): text and background colour from the 16
--                   colour PC palette. Text "in the default colour" uses
--                   colour = 0 white, 1 green, 2 amber (3 = white) - F9.
--                   OSI mode ignores the attributes.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vdu_vga is
  port (
    clk      : in  std_logic;                       -- 50 MHz
    scr_addr : out std_logic_vector(11 downto 0);
    scr_q    : in  std_logic_vector(7 downto 0);    -- valid 1 clock after addr
    attr_q   : in  std_logic_vector(7 downto 0);    -- attribute, the same
    top_row  : in  unsigned(4 downto 0);
    cur_row  : in  unsigned(4 downto 0);
    cur_col  : in  unsigned(6 downto 0);
    cur_on   : in  std_logic;
    osi      : in  std_logic;
    colour   : in  unsigned(1 downto 0);
    -- the 320 x 200 graphics screen (4 colours, 4 pixels a byte, left pixel
    -- in bits 7-6, 80 bytes a line), shown double size from line 40
    gfx_addr : out std_logic_vector(13 downto 0);
    gfx_q    : in  std_logic_vector(7 downto 0);    -- valid 1 clock after addr
    gmode    : in  std_logic_vector(1 downto 0);    -- bit 0 graphics on, bit 1 text off
    gpal     : in  std_logic_vector(15 downto 0);   -- colours 3..0: 4 bits each (ANSI 0-15)
    hsync_n  : out std_logic;
    vsync_n  : out std_logic;
    red      : out std_logic_vector(4 downto 0);
    green    : out std_logic_vector(5 downto 0);
    blue     : out std_logic_vector(4 downto 0)
  );
end entity;

architecture rtl of vdu_vga is
  -- horizontal, in 50 MHz clocks (2 per pixel). h = 0 is 8 pixels before
  -- the picture, so the first character is fetched within the same line:
  --   0-15 back porch (end), 16-1295 picture (640 px), 1296-1327 front
  --   porch (16 px), 1328-1519 sync (96 px), 1520-1599 back porch (40 px)
  constant H_SYNC0 : natural := 1328;
  constant H_SYNC1 : natural := 1520;
  constant H_TOTAL : natural := 1600;
  -- vertical, in lines
  constant V_VIS   : natural := 480;
  constant V_SYNC0 : natural := 490;      -- front porch 10
  constant V_SYNC1 : natural := 492;      -- sync 2
  constant V_TOTAL : natural := 525;      -- back porch 33
  -- a character slot is 16 clocks (8 pixels). Column n is fetched in slot n
  -- and shown in slot n+1; slot 0 starts at h = 0 (OSI: h = 128, so the
  -- 512 pixels are centred)
  signal COLS      : natural range 0 to 80;
  signal H_FETCH   : natural range 0 to H_TOTAL - 1;

  signal h      : natural range 0 to H_TOTAL - 1 := 0;
  signal v      : natural range 0 to V_TOTAL - 1 := 0;
  signal crow   : natural range 0 to 31 := 0;      -- text row of this line
  signal cline  : natural range 0 to 14 := 0;      -- line within the row
  signal frame  : unsigned(5 downto 0) := (others => '0');

  signal fline     : std_logic_vector(2 downto 0);
  signal font_addr : std_logic_vector(10 downto 0);
  signal font_q    : std_logic_vector(7 downto 0);   -- 1 clock after font_addr
  signal next_bits : std_logic_vector(7 downto 0) := (others => '0');
  signal shreg     : std_logic_vector(7 downto 0) := (others => '0');
  signal is_cur    : boolean := false;
  signal col_c     : natural range 0 to 127 := 127;
  signal sub_c     : natural range 0 to 15 := 0;
  signal pix       : std_logic := '0';
  signal hs_r, vs_r : std_logic := '1';
  signal next_attr : std_logic_vector(7 downto 0) := x"87";
  signal cur_attr  : std_logic_vector(7 downto 0) := x"87";
  signal pix_attr  : std_logic_vector(7 downto 0) := x"87";
  signal dflt      : std_logic_vector(15 downto 0);     -- the F9 colour, RGB565
  signal fg, bg, rgb : std_logic_vector(15 downto 0);

  constant G_TOP   : natural := 40;       -- graphics lines 40-439 (200 x 2)
  constant G_BOT   : natural := 440;
  signal gbase     : unsigned(13 downto 0) := (others => '0');  -- (v-40)/2 * 80
  signal next_g    : std_logic_vector(7 downto 0) := (others => '0');
  signal gshreg    : std_logic_vector(7 downto 0) := (others => '0');
  signal gpix      : std_logic_vector(1 downto 0) := "00";
  signal garea     : std_logic := '0';    -- this pixel is in the graphics area
  signal g_in      : boolean := false;    -- this line is
  signal gidx      : std_logic_vector(3 downto 0);

  -- the 16 colours (RGB565): 0-7 normal, 8-15 bright
  type pal_t is array (0 to 15) of std_logic_vector(15 downto 0);
  constant PAL : pal_t := (
    "00000" & "000000" & "00000",    -- black
    "10101" & "000000" & "00000",    -- red
    "00000" & "101010" & "00000",    -- green
    "10101" & "010101" & "00000",    -- yellow (brown)
    "00000" & "000000" & "10101",    -- blue
    "10101" & "000000" & "10101",    -- magenta
    "00000" & "101010" & "10101",    -- cyan
    "10101" & "101010" & "10101",    -- white (light grey)
    "01010" & "010101" & "01010",    -- bright black (dark grey)
    "11111" & "010101" & "01010",    -- bright red
    "01010" & "111111" & "01010",    -- bright green
    "11111" & "111111" & "01010",    -- bright yellow
    "01010" & "010101" & "11111",    -- bright blue
    "11111" & "010101" & "11111",    -- bright magenta
    "01010" & "111111" & "11111",    -- bright cyan
    "11111" & "111111" & "11111");   -- bright white
begin

  COLS    <= 64 when osi = '1' else 80;
  H_FETCH <= 127 when osi = '1' else H_TOTAL - 1;

  -- font lines 0-6 twice each, line 7 once
  fline <= "111" when cline = 14 else std_logic_vector(to_unsigned(cline / 2, 3));
  font_addr <= (scr_q(7) and osi) & scr_q(6 downto 0) & fline;

  u_font : entity work.rom_font
    port map (clk => clk, addr => font_addr, dout => font_q);

  with colour select dflt <=
    "00011" & "111111" & "00011" when "01",     -- green
    "11111" & "101111" & "00000" when "10",     -- amber
    "11111" & "111111" & "11111" when others;   -- white

  hsync_n <= hs_r;
  vsync_n <= vs_r;

  process (clk)
    variable col  : natural range 0 to 127;
    variable sub  : natural range 0 to 15;
    variable bits : std_logic_vector(7 downto 0);
    variable vis  : boolean;
    variable frow : natural range 0 to 31;
  begin
    if rising_edge(clk) then
      -------------------------------------------------- counters
      if h = H_TOTAL - 1 then
        h <= 0;
        if v = V_TOTAL - 1 then
          v <= 0;
          crow  <= 0;
          cline <= 0;
          frame <= frame + 1;
        else
          v <= v + 1;
          if v < V_VIS then
            if cline = 14 then
              cline <= 0;
              if crow /= 31 then crow <= crow + 1; end if;
            else
              cline <= cline + 1;
            end if;
          end if;
        end if;
      else
        h <= h + 1;
      end if;

      -------------------------------------------------- sync
      if h >= H_SYNC0 and h < H_SYNC1 then hs_r <= '0'; else hs_r <= '1'; end if;
      if v >= V_SYNC0 and v < V_SYNC1 then vs_r <= '0'; else vs_r <= '1'; end if;

      -------------------------------------------------- text
      -- character slot (col) and clock within it (sub); col_c starts at 0
      -- the clock after h = H_FETCH
      col := col_c;
      sub := sub_c;
      if h = H_FETCH then
        col_c <= 0;
        sub_c <= 0;
      elsif col_c /= 127 then
        if sub_c = 15 then
          sub_c <= 0;
          if col_c = COLS then col_c <= 127; else col_c <= col_c + 1; end if;
        else
          sub_c <= sub_c + 1;
        end if;
      end if;

      vis  := v < V_VIS;
      frow := crow;

      -- graphics: the byte address of each line (set with the line
      -- counter, before the line's first fetch), then one byte a column
      if h = H_TOTAL - 1 then
        if v = G_TOP - 1 then
          g_in  <= osi = '0';
          gbase <= (others => '0');
        elsif v = G_BOT - 1 then
          g_in  <= false;
        elsif v >= G_TOP and v < G_BOT - 1 and (v - G_TOP) mod 2 = 1 then
          gbase <= gbase + 80;
        end if;
      end if;
      if col < COLS and vis and sub = 0 then
        gfx_addr <= std_logic_vector(gbase + col);
      end if;
      if sub = 3 then
        next_g <= gfx_q;
      end if;
      if sub mod 4 = 3 then
        gshreg <= gshreg(5 downto 0) & "00";
      end if;
      if sub = 15 then
        if col < COLS and vis and g_in then
          gshreg <= next_g;
        else
          gshreg <= (others => '0');
        end if;
      end if;

      if col < COLS and vis then
        if sub = 0 then
          scr_addr <= std_logic_vector(
                        (to_unsigned(frow, 5) + top_row) & to_unsigned(col, 7));
          is_cur <= to_unsigned(frow, 5) = cur_row and
                    to_unsigned(col, 7) = cur_col and
                    cur_on = '1' and frame(5) = '1';
        elsif sub = 3 then
          bits := font_q;
          if scr_q(7) = '1' and osi = '0' then
            bits := not bits;                         -- inverse video
          end if;
          if is_cur then
            bits := not bits;
          end if;
          next_bits <= bits;
          if osi = '1' then
            next_attr <= x"87";                       -- default text on black
          else
            next_attr <= attr_q;
          end if;
        end if;
      end if;

      -- pixel shifter: 2 clocks per pixel, loaded at the end of each slot
      if sub mod 2 = 1 then
        shreg <= shreg(6 downto 0) & '0';
      end if;
      if sub = 15 then
        if col < COLS and vis then
          shreg    <= next_bits;
          cur_attr <= next_attr;
        else
          shreg    <= (others => '0');
          cur_attr <= x"87";
        end if;
      end if;

      if col >= 1 and col <= COLS and v < V_VIS then
        pix      <= shreg(7);
        pix_attr <= cur_attr;
        gpix     <= gshreg(7 downto 6);
        if g_in and gmode(0) = '1' then garea <= '1'; else garea <= '0'; end if;
      else
        pix      <= '0';
        pix_attr <= x"87";                            -- border: black
        gpix     <= "00";
        garea    <= '0';
      end if;
    end if;
  end process;

  fg  <= dflt when pix_attr(7) = '1' else PAL(to_integer(unsigned(pix_attr(3 downto 0))));
  bg  <= PAL(to_integer(unsigned(pix_attr(6 downto 4))));
  -- the text goes over the graphics; where the graphics colour is 0 the
  -- text's background shows. Text off (gmode bit 1): graphics only.
  with gpix select gidx <=
    gpal(3 downto 0)   when "00",
    gpal(7 downto 4)   when "01",
    gpal(11 downto 8)  when "10",
    gpal(15 downto 12) when others;
  rgb <= fg when pix = '1' and gmode(1) = '0' else
         PAL(to_integer(unsigned(gidx))) when garea = '1' and
                                             (gpix /= "00" or gmode(1) = '1') else
         bg when gmode(1) = '0' else
         PAL(0);

  red   <= rgb(15 downto 11);
  green <= rgb(10 downto 5);
  blue  <= rgb(4 downto 0);

end architecture;
