# The SBC on the QMTECH 10CL025 board

A second build of the same computer for the QMTECH Cyclone 10 LP **10CL025YU256I7G** core board, plugged into the QMTECH daughter board (the one sold with their XC7A100T starter kit: CP2102 USB serial, VGA, MicroSD, Ethernet, two PMOD sockets). Same ROM, same DOS, same programs.

What is different from the 10CL006 build:

| | 10CL006 build (`sbc65`) | 10CL025 build (`sbc65_c25`) |
|---|---|---|
| RAM | AS6C1008 SRAM on header pins | the core board's 32 MB SDRAM (`rtl/sdram_ctl.vhd`) |
| RAM disk | SRAM upper 64K | SDRAM bytes `$10000-$1FFFF` (the same 64K, same `$C0C0-$C0C2` port) |
| Screen | composite (PAL/NTSC, F9 switches) | VGA 640 × 480 at 60 Hz (`rtl/vdu_vga.vhd`), in colour (ANSI codes); F9 steps the default text colour: white, green, amber |
| Console | RS232 adapter | the daughter board's USB socket (CP2102) |
| SD card | SD module | the daughter board's MicroSD slot |
| Reset | F10 | F10, or KEY0 on the core board |
| LED | none | core board D1 lights while the SD card is selected |
| Extension ROM | none | 4K more ROM at `$D000` (over DOSX) while bank latch bit 3 is set (`$8000-$8FFF` of `ROM_FPGA48.bin`, `rom/XROM.S`) |
| Graphics | none | 320 × 200 in 4 colours under the text (`$C0E0-$C0EF`, `rtl/gfx_plot.vhd`), BASIC's `!PLOT`, `!LINE`, `!CIRCLE` and so on |
| Screen port | none | `$C0D0-$C0D7`: the CPU can read the screen and the cursor position |
| BASIC editing | arrows edit the line being typed | also full-screen: Up/Down move the cursor around the screen, Return re-enters the line it is on |
| Ethernet | none | the daughter board's socket at 10/100 Mbit/s, `$C0F0-$C0FF` (`rtl/eth_mii.vhd`), with a telnet server: Tera Term can be the console over the network; `net65/NET65` pings |
| CPU speed | `CPU_DIV` ≥ 10 (up to 5 MHz) | `CPU_DIV` ≥ 24 (up to ~2 MHz); 50 = 1 MHz as usual |

The text screen on VGA is 80 × 32 in 8 × 15 cells (the font's lines are shown twice), filling the 640 × 480 picture. OSI mode is 64 × 32, centred.

## Colour

The screen understands the standard ANSI colour codes, `ESC [` *n* `m`, with any number of *n*s separated by `;` (`ESC [ 1;33;44 m` is bright yellow on blue). Tera Term understands the same codes, so the serial terminal shows the same colours. Programs need nothing else: from BASIC, `PRINT CHR$(27);"[31mRED";CHR$(27);"[0m"`.

| *n* | Effect |
|---|---|
| 0 | back to normal: default text colour, black background, not bright, not inverse |
| 1 / 22 | bright on / off |
| 7 / 27 | inverse on / off |
| 30-37 | text colour: black, red, green, yellow, blue, magenta, cyan, white |
| 90-97 | the same, bright |
| 39 | text in the default colour (the one F9 picks) |
| 40-47 | background colour (the same order) |
| 49 | black background |

Clearing (`ESC [ J`, `ESC [ K`, form feed, scrolling) fills with the current background colour. Each screen cell has a byte of colour beside its character (4 more M9K blocks; with the extension ROM, the graphics and Ethernet, 65 of 66 are in use). OSI mode ignores the colours. The 10CL006 build ignores the colour codes (its terminal is built with `COLOUR => false`, and it has no room for the colour memory).

## Building

1. Open `sbc65.qpf` in Quartus Prime Lite. **Project > Revisions**, pick `sbc65_c25` and press **Set Current**. (Pick `sbc65` to go back to the 10CL006 board.)
2. Compile, and program `output_files/sbc65_c25.sof` with the USB-Blaster through the core board's 10-pin JTAG header.
3. To make it permanent: File > Convert Programming Files > `.jic`, configuration device **EPCS64** (the board's Winbond W25Q64), flash loader **10CL025Y**, add `sbc65_c25.sof`, then program the `.jic`.
4. Power the core board from its own 5 V socket. The daughter board takes its 3.3 V from the core board.

## Connections

The daughter board's **J2** socket takes the core board's **U7** header and **J3** takes **U8**, pin for pin. U7's pins 47-60 are not connected on the core board; on the daughter board they only go to the camera socket.

Plug in: a VGA monitor, a USB cable to the PC (Tera Term at 19200 baud on the new COM port), and a MicroSD card made by hfe2sd as before. For the network, an Ethernet cable to your router or switch.

## Ethernet

The daughter board's RTL8211EG chip drives the Ethernet socket. The FPGA talks to it over MII, 4 bits at a time, so the link runs at 100 Mbit/s (or 10). When the FPGA starts, `eth_mii.vhd`:
- holds the chip in reset for 20 ms, so it reads its settings from the board's resistors;
- then tells it over MDIO not to offer 1000 Mbit/s.

The CPU reads and writes whole frames at `$C0F0-$C0FF`. The hardware adds and checks the checksums and keeps only this machine's frames. The registers are described in `net65/README.md`, with the NET65 program that uses them.

### Telnet: the console over the network

The FPGA itself is a telnet server, so Tera Term can be the SBC's console over the network, with no cable and nothing loaded. It works from the moment the FPGA starts.

In Tera Term:
1. **File > New connection**.
2. Choose **TCP/IP**, type the SBC's address in **Host** (192.168.0.65 unless you've changed it), and choose **Telnet** (port 23).

What you get:
- Everything the SBC sends to its serial port also goes to the telnet window: the DOS, BASIC, WP65 and every other program.
- What you type there arrives as if typed on the keyboard.
- The USB serial port, the PS/2 keyboard and the VGA screen go on working at the same time.
- One connection at a time: a new one replaces the old one.
- A reset (F10) doesn't drop the connection.
- **Alt+B** in Tera Term (**Control > Send break**) resets the SBC. It works over telnet and over the USB serial port, and you see it start again in the same window. Over USB it is the serial line held low for 20 ms; ordinary typing never does that.

**XMODEM over telnet.** XM65 works in the telnet window just as over the USB cable, since the connection passes every byte value through. At connect the server asks for telnet's binary mode both ways. In binary mode nothing is changed, except that a `$FF` goes as `$FF $FF` (telnet's IAC), as the rules say. Tera Term agrees to binary only if `TelBin=on` is set in `TERATERM.INI` (or it is started with `/B`). Without it, the server follows telnet's ordinary rules instead: a CR it sends goes as CR NUL, and the CR NUL or CR LF it receives becomes CR. Tera Term does the same at its end, so transfers work either way. If one fails, turn `TelBin` on, as Tera Term's own manual suggests for XMODEM over telnet.

The hardware also answers ARP and ping for its address by itself, so `ping 192.168.0.65` works with no program loaded.

How it works (`eth_mii.vhd`):
- The engine looks at every frame before the CPU does. It answers ARP and ping, and handles TCP port 23.
- It passes other frames to the CPU only while a program has asked for them (`$C0FF` bit 1, as NET65 does). Otherwise they are dropped, so network chatter can't fill the receive slots. Frames still waiting when the program clears that bit are dropped too. (Before, a frame or two left over after the network drive or NET65 could fill both slots and stop telnet, ARP and ping until the power was cycled.)
- Output is kept in a 1K buffer until the PC acknowledges it, and sent again if it isn't acknowledged.
- Typed bytes go through a 64-byte queue into the ACIA, beside the keyboard.
- The server asks the PC not to echo locally (the SBC echoes what you type itself). It drops the PC's option talk, and turns RETURN (CR LF or CR NUL) into CR.

**Changing the address.** It is 192.168.0.65 when the FPGA starts. NET65's `I` command changes it, or from BASIC (here 192.168.1.50):

```
POKE 49407,128:POKE 49401,192:POKE 49402,168:POKE 49403,1:POKE 49404,50:POKE 49407,0
```

`49407` is `$C0FF`: 128 selects the address page, 0 puts it back. `49401`-`49404` are the four numbers. The address is forgotten when the power goes off. To set it every time the SBC starts, put a line `;IP 192.168.1.50` in the `MENU` file on drive A (see the README); the last number of the MAC address is then set to the same as the address's, so two SBCs on one network differ.

### The network drive

One drive letter can be a disk image kept on a Raspberry Pi or PC, served by `netdrive/netdrive.py`. Put `;SERVER` and `;DRIVE` lines in the `MENU` file. The same server prints what the SBC sends to its printer (device #4: `PRINT #4`, `LIST #4`, WP65's `^KP N`) on a network printer. See [netdrive/README.md](netdrive/README.md).

**PMOD J11** (the keyboard and the clock):

| J11 pin | Signal | FPGA pin |
|---|---|---|
| 1 | PS/2 keyboard data | G1 |
| 2 | PS/2 keyboard clock | D1 |
| 3 | DS3231 SCL | B1 |
| 4 | DS3231 SDA | C3 |
| 5, 11 | GND | |
| 6, 12 | 3.3 V | |

Wire the DS3231 module's VCC to 3.3 V (J11 pin 6), as on the 10CL006 board. Wire the PS/2 keyboard the same way as on the 10CL006 board.

## Pins

All set in `sbc65_c25.qsf`. Core board pins are from QMTECH's own 10CL025 test projects; daughter board pins were traced from its schematic through the two headers.

| Signal | FPGA pin | Header | Daughter board |
|---|---|---|---|
| clk50 | E2 | | 50 MHz oscillator |
| key0_n | F3 | | core board KEY0 |
| led_n | N9 | | core board LED D1 |
| uart_txd | A3 | U7-15 | CP2102 RXD |
| uart_rxd | B4 | U7-16 | CP2102 TXD |
| sd_cs | P11 | U8-13 | MicroSD DAT3/CS |
| sd_mosi | P9 | U8-12 | MicroSD CMD |
| sd_clk | M10 | U8-11 | MicroSD CLK |
| sd_miso | T12 | U8-10 | MicroSD DAT0 |
| sd_cd | T11 | U8-8 | MicroSD card detect |
| vga_hs_n | F15 | U8-44 | VGA pin 13 |
| vga_vs_n | F16 | U8-43 | VGA pin 14 |
| vga_r[0..4] | A11 A12 B11 A13 B12 | U8-60 58 59 56 57 | |
| vga_g[0..5] | B13 A14 A15 B14 C15 B16 | U8-55 54 52 53 50 51 | |
| vga_b[0..4] | C16 D14 C14 D15 D16 | U8-49 47 48 45 46 | |
| ps2_data, ps2_clk | G1, D1 | U7-7, U7-9 | PMOD J11-1, J11-2 |
| i2c_scl, i2c_sda | B1, C3 | U7-11, U7-13 | PMOD J11-3, J11-4 |
| SDRAM | see `sbc65_c25.qsf` | | on the core board |

| eth_rx_clk | D12 | U8-37 | RTL8211EG RXCLK |
| eth_rx_dv, eth_rx_er | G15, K15 | U8-42, U8-32 | RXDV, RXER |
| eth_rxd[0..3] | G16 J15 J16 F14 | U8-41 40 39 38 | RXD0-3 (RXD4-7 are strap pins, left alone) |
| eth_tx_clk | P14 | U8-22 | TXCLK |
| eth_tx_en, eth_tx_er | N16, R14 | U8-28, U8-17 | TXEN, TXER |
| eth_txd[0..3] | L15 N15 R16 P15 | U8-27 25 24 23 | TXD0-3 |
| eth_gtx_clk | L16 | U8-29 | GTXCLK (held low: not used in MII) |
| eth_mdc, eth_mdio | T13, R13 | U8-16, U8-15 | MDC, MDIO |
| eth_rst_n | P16 | U8-26 | PHYRSTB |

The Ethernet pins were traced from the daughter board's header assignments in LiteX (`litex_boards/extensions/qmtech.py`) and the 10CL025 core board's U8 header table.

The daughter board's other parts are not used and their pins are left as inputs: keys SW1-SW5 (R11, B10, A10, B9, A9), LEDs D1-D5 (B8, A8, E11, E10, E9; B8 and A8 are input-only clock pins), the 3-digit display, the camera socket and PMOD J10 (F8 A4 D6 B5 / A2 E6 C6 E7).

## The SDRAM

`sdram_ctl.vhd` gives every CPU cycle the same timetable: a read of the CPU's address before the mid-cycle strobe, the write (if any) after it, and one auto refresh. The SDRAM runs at 25 MHz (the board clock halved), so every SDRAM timing is met with tens of nanoseconds to spare, and each access opens and closes its own row. Only the low byte of each 16-bit word is used (16 MB of byte addresses; the SBC uses 128K of them).

## Simulation

`sim/run_c25.sh` runs:

- `tb_sdram`: the controller on its own against `sim/sdram_model.vhd` (which checks the SDRAM's timing rules, the start-up sequence and the refresh rate, and gives `X` if data is read at the wrong moment): 6000 random reads and writes at 1 MHz and at 2 MHz, compared with a copy of the memory.
- `tb_colour`: the terminal and the VGA screen on their own, with text in all the colours; one frame saved as `colour.ppm`.
- `tb_eth` (with `tb_eth.py`): the Ethernet port on its own, its wire looped back: a frame sent and received, checked against Python's zlib CRC-32; frames with a bad checksum or for another machine dropped; both slots full; the MDIO set-up writes.
- `tb_telnet` (with `tb_telnet.py`): the telnet engine, with the testbench as the PC sending real TCP segments: ARP and ping answered by the hardware, frames for the CPU held back until it asks, connect, the telnet options (BINARY asked for both ways), console output sent (CR as CR NUL, `$FF` doubled), typed data with option talk and CR LF, binary mode agreed (every byte through as it is, `$FF` still doubled on the way out), a repeated segment, data sent again when not acknowledged, a reset for a stray segment, closing, and a new connection. `tb_telnet.py` checks every frame's checksums separately.
- `tb_c25_telnet` (`sim/run_c25_net.sh`): the whole computer at the DOS prompt, pinged and then driven over telnet: a DOS command typed in the telnet window, its echo and answer coming back.
- `netdrive/test_netdrive.js`: the network drive, on the web simulator's machine model with the real ROM (see `netdrive/README.md`).
- `tb_c25_net` (`sim/run_c25_net.sh`, about 30 minutes): the whole computer loading NET65 from the card and answering ARP and two pings from a pretend PHY; `net_sys.py` checks the replies.
- `tb_c25`: the whole computer with the real ROM, the SD card model and the SDRAM model: the DOS session of `run_ramdisk.sh` (RAM disk), a fill and dump of main RAM, the VGA sync timing, and one VGA frame saved as `vga.pgm`.
