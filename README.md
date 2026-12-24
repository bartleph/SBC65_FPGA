# SBC65 on Cyclone 10 LP

An OSI-style 65C02 single-board computer, running a ROM-resident OS-65D V3.3 DOS, rebuilt in a Cyclone 10 LP FPGA (10CL006YE144C8G core board) with external SRAM, a built-in composite-video terminal, a PS/2 keyboard and SD-card "disks".

There is also a build for the QMTECH **10CL025** core board with its daughter board: SDRAM instead of the SRAM, VGA in colour instead of composite, USB serial and a MicroSD slot on the board. See [BOARD_10CL025.md](BOARD_10CL025.md).

The blog about the project, CALC65, DB65 and WP65: **[blog.bartvoip.co.uk](https://blog.bartvoip.co.uk)**.

- **CPU:** 65C02 at 1 MHz (50 MHz / `CPU_DIV`)
- **Console:** 6850 ACIA, 8N1, 19200 baud by default, 3.3 V TTL, with a 4-byte receive buffer (a real 6850 holds one byte, so a held cursor key could lose part of its `ESC [ C` and type a stray letter)
- **Display:** 80 × 32 text on composite video (PAL, or NTSC 80 × 28)
- **Storage:** up to 256 OS-65D disk images on a raw SD card

## Memory map

| Address | What |
|---|---|
| `$0000-$BFFF` | RAM 48K, AS6C1008 SRAM (the lower 64K; the upper 64K is the [RAM disk](#ram-disk)) |
| `$A000-$BFFF` | Forth ROM 8K (on-chip) in place of that RAM while Forth runs: `FT` switches it in, `BYE` / F10 / power-up switch it out. The RAM underneath is kept. |
| `$C000-$C01F` | reads `$FF` (old disk PIA/ACIA, not fitted) |
| `$C080-$C081` | 6850 ACIA console (mirrored to `$C08F`) |
| `$C090-$C09F` | minimal VIA: ORB/IRB (`$C090`), DDRB (`$C092`) only. Port B: PB0 SD CLK, PB1 SD DI, PB2 SD CS (outputs), PB6 SD CD, PB7 SD DO (inputs). Other registers read `$FF`. |
| `$C0A0` | bank latch (reads back too): bit 0 = 1 Forth ROM at `$A000`, bit 1 = 1 [OSI mode](#osi-mode), bit 2 = OSI keyboard polarity, bit 3 = 1 extension ROM at `$D000` in place of DOSX (10CL025 only, used by the ROM itself) |
| `$C0B0` | I2C for the [clock](#real-time-clock): write bit 0 = SCL, bit 1 = SDA (1 lets the line go, 0 pulls it low); read the two lines (mirrored to `$C0BF`) |
| `$C0C0-$C0C2` | [RAM disk](#ram-disk) port: `$C0C0`/`$C0C1` address low/high (read and write), `$C0C2` the byte at that address in the SRAM's upper 64K (read or write). Each `$C0C2` access moves the address on by one. |
| `$C0D0-$C0D7` | screen port (10CL025 only): `$C0D0`/`$C0D1` the cursor's column/row (row 0 = top of the screen), `$C0D2`/`$C0D3` the column/row to read, `$C0D4` the character there (the column then moves on by one), `$C0D7` = `$A5` (the port is there). BASIC's full-screen editing uses it. |
| `$C0E0-$C0EF` | graphics (10CL025 only), 320 × 200 in 4 colours: `$C0E0` mode (bit 0 on, bit 1 text off), `$C0E1`/`$C0E2` X, `$C0E3` Y, `$C0E4` colour, `$C0E5` command (1 plot, 2 clear to the colour, 3 read the pixel into `$C0E6`; reads bit 7 = busy), `$C0E8-$C0EB` the ANSI colour shown for colours 0-3, `$C0EF` = `$47`. See `rtl/gfx_plot.vhd` and the BASIC statements in [DOS_COMMANDS.md](DOS_COMMANDS.md). |
| `$C100-$CFFF` | ROM (on-chip): SD card driver, `MO` command and RAM disk (`rom/SD.S`), the disassembler tables BUG65 uses (`rom/DIS.S`) |
| `$D000-$DFFF` | ROM 4K (on-chip): DOSX extension commands (in [OSI mode](#osi-mode): screen RAM `$D000-$D7FF`, keyboard `$DF00`) |
| `$E000-$FFFF` | ROM 8K (on-chip): OS-65D DOS |

The cold start finds RAM up to `$BFFF`, so BASIC shows 34177 BYTES FREE and the assembler has about 34K for source.

> **Note:** this differs from the real SBC (ACIA `$8000`, VIA `$9000`, 32K RAM). Programs that use the ACIA or VIA directly need the new addresses. The ROM source builds either way (see [Changing things](#changing-things)).

On-chip memory: 24 ROM + 4 screen + 2 character set = 30 of 30 M9K (full).

## Start-up menu

At power-up and after F10, the computer shows a menu instead of the DOS prompt, for example:

```
  SBC65 FPGA  -  OS-65D V3.3

    1   CALC65 spreadsheet
    2   DB65 database
    3   WP65 word processor
    ...
    D   DOS prompt
```

The menu lives in ROM (`rom/MENU.S`), because the programs use all the RAM. So when a program ends, the menu comes back. BASIC and the assembler leave to the DOS prompt as usual; type `MN` there to get the menu again. If a file isn't found, the DOS error is shown and a key returns to the menu.

**The choices come from a file called `MENU` on drive A**, a WP65 document, so you can change them without rebuilding the ROM. Each line is one of:

| Line | Meaning |
|---|---|
| `1C CALC65 spreadsheet \| MR CALC65.APP` | a choice: the key (column 1), the drive (column 2), what the menu shows, `\|`, then the DOS command |
| `; anything` | a comment, not shown |
| any other line | shown as it is: a title, or a blank line |

`D` (or ESC) always means the DOS prompt, so don't use D as a key.

[`rom/MENU.TXT`](rom/MENU.TXT) is an example. To install it, use [XM65](xm65/README.md): press `U`, give the name `A:MENU`, choose `D` for a document, and send `MENU.TXT` from Tera Term. To change it later, load `A:MENU` in WP65, edit it and save it. Each time the menu is shown, it reads the first track of the file (about 2,000 characters) into `$7000`-`$77FF`.

Without a `MENU` file, the ROM shows a short built-in menu with just BASIC and the assembler.

**Network settings (10CL025 board).** Three kinds of comment line in `MENU` are settings, read at power-up and after each reset:

| Line | Meaning |
|---|---|
| `;IP 192.168.1.50` | the SBC's own address, for telnet and the network drive (192.168.0.65 without it) |
| `;SERVER 192.168.0.59` | the computer running the network drive server |
| `;DRIVE P` | the drive letter to use for the network drive |

See [netdrive/README.md](netdrive/README.md) for the network drive.

## Built-in terminal

The composite screen and PS/2 keyboard work as a terminal on the console: everything the CPU sends through the ACIA appears on the screen (and on the serial port), and key presses arrive through the ACIA receiver alongside the serial port. No software changes are needed.

- **Screen:** 80 × 32 (5×7 characters in 6×8 cells), PAL 50 Hz (or NTSC with F9), blinking block cursor, hardware scrolling. Lines exactly 80 wide do not leave a blank line (the wrap waits for the next character).
- **Control codes:** CR, LF, BS, TAB, FF (clear), and the VT100 sequences `ESC[nA/B/C/D`, `ESC[r;cH`, `ESC[J` (0/1/2), `ESC[K` (0/1/2), `ESC[7m` / `ESC[0m`, `ESC c`. Others are ignored.
- **Keyboard:** UK layout, Caps Lock starts ON (LED follows), arrow keys send `ESC [ A/B/C/D`, Shift+3 sends `#`. F10 resets the computer.
- **F9** switches between PAL (50 Hz, 80 × 32) and NTSC (60 Hz, 80 × 28; an NTSC picture has no room for 32 rows). It starts as PAL at power-up and keeps its setting over an F10 reset.

## OSI mode

For OSI BASIC programs that PEEK and POKE the screen and keyboard as on a Challenger 2P/4P. Turn it on and off from BASIC:

```
POKE 49312,2     OSI mode on   ($C0A0 bit 1)
POKE 49312,6     on, with the keyboard polarity inverted (bit 2, see below)
POKE 49312,0     off
```

While it is on:

| Address | What |
|---|---|
| `$D000-$D7FF` | Screen: 32 rows of 64 bytes (`53248 + row*64 + col`), read and write, shown as 64 × 32 on the TV in 8 × 8 cells with the OSI character set |
| `$DF00` | OSI keyboard matrix (57088), worked by the PS/2 keyboard (it answers all through `$D800-$DFFF`) |

- The OSI screen *is* the terminal's screen, so `PRINT` output and POKEs land on the same 64 × 32 picture, and PEEK reads back whatever is shown. The terminal wraps at 64 columns, and the cursor is hidden.
- While a DOS command from DOSX runs (from when code at `$D000-$DFFF` is run until code is next run from RAM), `$D000-$DFFF` is the ROM, so DOS commands keep working without leaving OSI mode. BASIC and programs in RAM see the screen and keyboard. F10 switches OSI mode off.
- Diagnostics: `PEEK(57089)` (`$DF01`) gives the last PS/2 key code pressed.
- **Keyboard ($DF00):** write a row-select byte, then read which keys in that row are down. Key positions are the OSI keyboard's (as in MAME's OSI driver). SHIFT LOCK follows Caps Lock (on at power-up). The PS/2 keys used are the letters, digits and punctuation, Space, Enter (RETURN), Backspace (RUB OUT), Esc and Tab (ESC), Ctrl, both Shifts, `[` (LINE FEED) and `#` (REPEAT). PS/2 `-` is the OSI `:` key and PS/2 `=` is the OSI `-` key.
- **Polarity:** with bit 2 = 0 (the default), a 0 in the row byte selects a row and a key that is down reads as 0, as on the Challenger 1P/Superboard. Bit 2 = 1 inverts both. If a program's keys don't respond, try `POKE 49312,6`.
- Keys still reach the ACIA too, so `INPUT` works. Keys pressed during a game may be waiting when the program ends.

### Example: Hangman

`basic/HANGMAN_FPGA.BAS` is David Tewksbary's Hangman for the C1P, converted to OSI mode. It shows what an old program usually needs:

- a row step of 64 instead of 32 (`LL=64`), with fixed screen addresses moved to the same row and column in the 64-byte layout
- `POKE 49312,2` at the start and `POKE 49312,0` at the end
- the C1P-only lines taken out: `DISK!"CA ..."` screen drivers, `POKE 55296` (C1P 32/64-column mode), and pokes into OS-65D's workspace
- a subroutine (line 9000) that throws away keys waiting at the serial input before `INPUT`. Keys reach both `$DF00` and the ACIA.

Its keyboard code needed no change, because the C1P matrix and polarity are the defaults here.

### Example: Space Invaders

`games/invaders/` is a Space Invaders clone in machine code for OSI mode. Load `INVADERS.HEX` with `HL`, then type `GO 4000`. See [games/invaders/README.md](games/invaders/README.md).

### Example: MicroChess

`games/chess/` is Peter Jennings' MicroChess (1976) with a colour board. Load `CHESS.HEX` with `HL`, then type `GO 3B00`. See [games/chess/README.md](games/chess/README.md).

### OSI character set

The 2K character ROM (`rtl/font_pkg.vhd`) holds the terminal's own letters at `$20-$7F` and the OSI graphics at `$00-$1F` and `$80-$FF`, taken from a dump of a Compukit UK101 AM2716 character generator (`rom/osi/AM2716_CHARGEN.BIN`), the UK101's copy of the OSI character set. Terminal mode makes its inverse video in logic, so it no longer needs those slots. The UK101 ROM stores bit 0 as the leftmost pixel, so it is built with `--mirror`:

```
python tools/make_osi_font.py --mirror rtl/font_pkg.vhd rtl/font_pkg.vhd rom/osi/AM2716_CHARGEN.BIN
```

OSI mode uses no extra memory blocks.

### Simulation

`sim/osi/run_osi.sh` (GHDL + cc65) runs `osi_test.s` in place of the ROM. It checks PEEKs of printed text, POKE/PEEK (also through `(zp),Y` as BASIC does), PRINT in OSI mode, the `$DF00` matrix in both polarities, that DOSX code still reads its ROM, and that ROM routines called by DOSX (its message printing) do too. Then it grabs a frame (`sim/frame_osi_simulated.png`). `sim/osi/term/` draws a terminal-mode test picture with two copies of the VHDL, so they can be compared pixel by pixel. With this change the frames are identical.

## SD card "disks"

The DOS's floppy routines go to `rom/SD.S`, which drives the SD card through VIA port B. The card holds up to 256 disk images (slots 0-255). There are 16 drives, A-P (the original OS-65D had four). After power-up drives A-P are slots 0-15; `MO` mounts any slot on any drive:

```
MO          list the mounts      A=000 B=001 C=002 D=003 E=004 F=005 G=006 H=007
                                 I=008 J=009 K=010 L=011 M=012 N=013 O=014 P=015
MO B 12     drive B = slot 12
```

The mount table is at `$35F0-$35FF` in unused DOS RAM (its signature and the RAM disk's drive at `$3571-$3573`).

All DOS commands work as before (`DI`, `BA`, `AS`, `LO`, `PU`, `SA`, `CA`, `IN`, `EX`, `SE A-P`, DOSX's `CO`/`VE`/`RN` …). `IN` formats a track on the card.

**Errors:** #1 read failed, #2 write failed, #6 no card, #A no such sector.

The driver keeps nothing in zero page while sector data is arriving, so the cold start's load of track 06 sector 3 into page 0 is exact.

The same ROM works on the real SBC with the SD module on its VIA (PB0 CLK, PB1 DI, PB2 CS, PB7 DO): `rom/EEPROM_8000-FFFF_SD.bin`.

### Making a card

The card has no PC file system; it is written as a raw image. Build `tools/hfe2sd.c` (e.g. in Dev-C++), then:

New card (replaces everything on it):

```
hfe2sd card.img PBdos.HFE GAMES.HFE      (slots 0, 1, ...)
hfe2sd card.img 0=PBdos.HFE 12=WORK.HFE  (chosen slots, - = empty)
```

and write `card.img` to the card with Win32 Disk Imager.

Add or replace a disk, keeping the rest of the card (Command Prompt run as administrator; N = the card's disk number in Disk Management):

```
hfe2sd -a \\.\PhysicalDriveN 12=WORK.HFE
hfe2sd -a \\.\PhysicalDriveN 12=-        (empty slot 12)
hfe2sd -l \\.\PhysicalDriveN             (list the slots)
```

`-a` and `-l` also work on an image file. They only touch a card that hfe2sd labelled ("SBC65 SD CARD" in block 0), so a wrong disk number is refused. Cards made before this version have no label: make them once more without `-a`. If Windows offers to format or initialise the card, click Cancel (initialising would overwrite the label).

## Real-time clock

A DS3231 battery-backed clock module (such as the ZS-042 board) on I2C keeps the date and time while the power is off.

**Wiring:** module SCL to pin 136, SDA to pin 138, VCC to **3.3V** and GND to GND. Use 3.3V, not 5V: the module's pull-up resistors go to its VCC, and the FPGA's pins must not see 5V. The FPGA lets the two lines float, and the module's pull-ups take them high.

**At the DOS prompt** (or `!TI` in BASIC):

    A*TI
    30/11/2026 23:17:05
    A*TI 30/11/26 23:17

`TI` shows the date and time. `TI DD/MM/YY HH:MM` sets them (24-hour; `:SS` and a four-digit year are fine too). `NO CLOCK` means the module didn't answer; check the wiring.

**From programs:** `JSR $E4F9` reads the clock into `$2E3E`-`$2E44`: seconds, minutes, hours, day of the week (not used), date, month and year (`00`-`99`), all in BCD. It returns C=1 if there's no clock. `JSR $E4FC` sets the clock from the same seven bytes. The bytes are in the DOS command buffer, so copy them before the next DOS command. The routines use A, X and Y.

**How it works:** the I2C lines are bit-banged through the register at `$C0B0` (see the memory map). The code is in the ROM, in the space of the old floppy-disk routines that the SD card replaced (`rom/ROM.S`, after `INITTRK`, `WRSEC`, `FINDHDR`, `RDSEC`, `NXTSEC`, `SELDRV` and `RDYCHK`). `sim/tb_clock.vhd` simulates the whole computer with a DS3231 model, setting and reading the clock through `TI`.

## RAM disk

The AS6C1008 SRAM holds 128K, and the computer uses only the lower 64K. The upper 64K is a RAM disk: a fast, silent drive for scratch work, such as assembling or copying files about. (FPGA only: the real SBC's ROM has no RAM disk.)

```
MO D R      drive D = the RAM disk (set up empty the first time)
MO D 3      drive D = SD-card image 3 again (the RAM disk keeps its files)
MO          A=000 B=001 C=002 D=RAM
```

Any drive (A-P) can be the RAM disk, but only one at a time. After `MO D R` every DOS command works on it as on any drive: `DI`, `SE D`, `MS`/`ML`/`MR`, `LO`/`PU`, `SA`/`CA`, `RN`, `DE`, `VE`, and `CO` with a range of tracks (`CO A D 12-31` copies drive A's directory and files on tracks 13-31).

- It holds tracks 1-31, 2K (8 pages) each. That is a 5¼-inch floppy track, so a track from an 8-inch disk with more than 8 pages will not fit (ERR #2). Track 12 is the directory, as on every disk.
- A new RAM disk has a file called `RAMDISK END` on tracks 32-39, so that `DI` doesn't show them as free. Writing to track 0 or 32-39 gives ERR #2.
- It keeps its files over F10 (a reset), but not when the power is off. Save anything you want to keep on an SD-card drive before you switch off (for a machine-code file: `ML NAME`, `SE A`, then `MS` it again).
- `MO D R` on a RAM disk that is already set up keeps its files. To empty it, `DE` the files.

**How it works:** the FPGA drives SRAM A16 high for a `$C0C2` access, with the address from `$C0C0`/`$C0C1`, which then moves on by one, so a page goes through in 256 `LDA`s or `STA`s (see the memory map). In the RAM disk, track `t` is at `(t-1) * $800`, and its sectors follow one another, as on a floppy. `$F800-$F9FF` holds the page count of each sector (16 bytes a track), and `$FFF0` holds the mark `RAMD`. The code is in `rom/SD.S`: the SD driver's block read and write pass RAM-disk blocks to `RAMRD` and `RAMWR`. To make room in the ROM, the `DA` disassembler command has gone; BUG65's `D` key shows a disassembly instead. `sim/tb_ramdisk.vhd` simulates the whole computer doing `MO D R`, `MS`, `DI`, `ML` and `MD`.

## DOS commands

The full list of ROM DOS commands, with what each one does, is in [DOS_COMMANDS.md](DOS_COMMANDS.md).

## CALC65 spreadsheet

A SuperCalc 2 style spreadsheet in 65C02 assembler, for this FPGA version. It has 26 × 128 cells, 12-digit decimal arithmetic, formulas and functions (SUM, AVERAGE, MIN, MAX, COUNT, ABS, INT, IF), and replicate, insert and delete. Sheets are saved to disk by name. Load `calc65/CALC65.HEX` with `HL`, then type `GO 4000`. See [calc65/README.md](calc65/README.md).

![CALC65](calc65/calc65_demo.png)

## DB65 database

A dBASE II style database in 65C02 assembler, for this FPGA version. You type commands at a dot prompt: CREATE, USE, APPEND, EDIT, BROWSE, LIST/DISPLAY ... FOR, REPORT, REPLACE, DELETE/PACK, COUNT/SUM, SORT and more. Fields are text, numbers, dates and Yes/No, and expressions work as in dBASE. Each database is an ordinary DOS file of up to 32 tracks, read and written a track at a time. Load `db65/DB65.HEX` with `HL`, then type `GO 3B00`. See [db65/README.md](db65/README.md).

![DB65](db65/db65_demo.png)

## WP65 word processor

A full-screen word processor in 65C02 assembler, for this FPGA version, in the spirit of OSI's WP-2 with WordStar-style keys. Words wrap as you type; it has find and replace, block copy/move/delete, and printing with margins, justification, headers and footers set by dot commands (view on the screen or send to the console). It also loads and saves OS-65D assembler source and BASIC programs as plain text. Load `wp65/WP65.HEX` with `HL`, then type `GO 3B00`. See [wp65/README.md](wp65/README.md).

![WP65](wp65/wp65_edit.png)

## Network: telnet console and NET65 (10CL025 board)

The 10CL025 build has an Ethernet port: the daughter board's socket, at 10/100 Mbit/s. The FPGA itself is a telnet server. In Tera Term, choose **TCP/IP**, the SBC's address (192.168.0.65 to start with) and **Telnet**, and you have the console over the network: the DOS and every program, with nothing loaded. See [BOARD_10CL025.md](BOARD_10CL025.md#telnet-the-console-over-the-network).

NET65 is its first program. It answers ARP and ping from any machine on your network, says who pinged it, and pings other machines itself. Load `net65/NET65.HEX` with `HL`, then type `GO 3B00`. See [net65/README.md](net65/README.md), which also describes the port's registers at `$C0F0`.

## XM65 file transfer

Moves files between the computer and a PC over the serial console with XMODEM, using Tera Term on the PC. It sends and receives exact copies of any DOS file, for backups. It also sends WP65 documents, assembler source and BASIC programs as plain text, and turns text files from the PC back into any of the three. Load `xm65/XM65.HEX` with `HL`, then type `GO 3B00`. See [xm65/README.md](xm65/README.md).


## ADV65 adventure creator

Writes and plays text adventures in the style of Colossal Cave. The adventure is a script in a WP65 document: rooms, objects, the words the player can use and rules such as `ON UNLOCK grate / IF CARRIED keys / SAY ...`. ADV65 compiles it into a game that can be played straight away and saved to disk. Games understand short sentences (`PUT COIN IN SLOT`, `GET ALL`), and have scores and treasures, dark rooms and lamps, wandering characters, and SAVE/RESTORE. `adv65/CAVE.TXT` is a small sample. Load `adv65/ADV65.HEX` with `HL`, then type `GO 3B00`. See [adv65/README.md](adv65/README.md).
## BUG65 debugger

A full-screen 65C02 debugger. It lets you step through a program, step over a `JSR`, run to a breakpoint (up to 8) or to the end of the current subroutine, and change registers and memory. It shows the labels from your last assembly (the AS symbol table) in the disassembly, and you can type labels instead of addresses. It lives at `$A000`-`$AFFF`. Load `bug65/BUG65.HEX` with `HL`, save it with `MS A000 AFFF BUG65`, and run it with `MR BUG65`. It needs the ROM in this version: the IRQ/BRK vector goes to `IRQH`, which passes a `BRK` to BUG65 while it is running. BUG65 reads the disassembler's tables from the ROM, so after a new ROM, load the `BUG65.HEX` that goes with it. See [bug65/README.md](bug65/README.md).

## ASM65 editor and assembler

A full-screen editor and 65C02 macro assembler in one program. You edit, press `^K A`, and an error puts the cursor on the line. It has all the W65C02S instructions, macros with arguments, conditional assembly, include files and local `@labels`. The code goes into memory (`^K G` runs it, and BUG65 gets the labels), straight to a disk file that `MR` runs, or to a listing on the screen. It reads and writes the OSI Assembler's source files. Load `asm65/ASM65.HEX` with `HL`, save it with `MS 3B00 86DF ASM65`, and run it with `MR ASM65`. See [asm65/README.md](asm65/README.md).

## BTOOLS BASIC tools

Eight commands for BASIC: `!NUM [start,step]` renumbers the program (with `GOTO`, `GOSUB`, `THEN`, `RUN` and `ON ... GOTO` following their lines), `!AUTO [start,step]` gives line numbers as you type, `!VARS` lists the variables with their values and the arrays with their sizes, `!XREF` lists every variable with the lines that use it, `!TRACE` shows each line number as the program runs (`!TRACE STEP` waits for a key at each line), and `!PEN`, `!PAPER` and `!NORMAL` set the colours. It lives at `$B000-$BFFF` (BASIC then has about 30K). Load `btools/BTOOLS.HEX` with `HL`, save it with `MS B000 BDFF BTOOLS`, and load it from BASIC with `!MR BTOOLS`. It needs this ROM: DOSX passes a command it doesn't know (or can't read) to a program in RAM that has put `BT65` and a `JMP` at `$BFF0`. See [btools/README.md](btools/README.md).

## Pins

All set in `sbc65.qsf`.

| Signal | Pin(s) |
|---|---|
| clk50 | 91 (no reset pin; press F10 on the keyboard) |
| uart_txd / uart_rxd | 33 / 34 |
| av_sync_n / av_video | 31 / 32 |
| ps2_data / ps2_clk | 84 / 85 |
| SRAM A16..A1 | 39 43 46 50 52 54 58 60 65 67 69 71 73 75 77 83 |
| SRAM A0 | 28 |
| SRAM D7..D0 | 42 44 49 51 53 55 59 66 |
| SRAM /CE, CE2, /OE, /WE | 68, 70, 72, 74 |
| SD module CS, DI, DO, CLK, CD | 132, 135, 137, 141, 143 (module 5V/GND to 5V) |
| DS3231 clock SCL, SDA | 136, 138 (module VCC to **3.3V**, GND to GND) |

## Files

| Path | What |
|---|---|
| `sbc65.qpf` / `.qsf` / `.sdc` | Quartus Prime Lite project (revision `sbc65`, the 10CL006 board) |
| `sbc65_c25.qsf` / `.sdc` | revision `sbc65_c25`: the QMTECH 10CL025 board ([BOARD_10CL025.md](BOARD_10CL025.md)) |
| `rtl/sbc65_c25_top.vhd` | top level for the 10CL025 board (SDRAM, VGA) |
| `rtl/sdram_ctl.vhd` | SDRAM controller for the 10CL025 board |
| `rtl/vdu_vga.vhd` | 80×32 text display on VGA 640×480 with ANSI colours (10CL025 board) |
| `rtl/sbc65_top.vhd` | top level: clocks, reset, decode, SRAM, ROM, bus |
| `rtl/mem_blocks.vhd` | ROMs, screen RAM, font ROM (Quartus templates) |
| `rtl/terminal.vhd` | on-screen terminal (VT100 subset, scrolling) |
| `rtl/acia6850.vhd` | 6850-compatible ACIA (+ 4-byte receive FIFO and keyboard input path) |
| `rtl/vdu_composite.vhd` | 80×32 text display, composite sync + video |
| `rtl/ps2_kbd.vhd` | PS/2 scan codes → ASCII, 8-byte buffer; raw key events for OSI mode |
| `rtl/font_pkg.vhd` | 6×8 character set (Adafruit-GFX 5×7 font, BSD) |
| `rtl/rom_image_pkg.vhd` | ROM contents, generated from `rom/ROM_FPGA48.bin` (run bin2vhd on `testrom/testrom.bin` for the test ROM) |
| `rom/` | `ROM.S` + `DOSX.S` + `SD.S` + `DIS.S` (the disassembler tables BUG65 uses), `rom.cfg`, and the built 32K images: `ROM_FPGA48.bin` (this FPGA, 48K layout) and `EEPROM_8000-FFFF_SD.bin` (the real SBC) |
| `rtl/cpu65c02/` | cpu65c02_true_cycle by Jens Gutschmidt (OpenCores, GPL v3). Changes: removed the simulation-only `FOR ALL ... USE ENTITY` lines, and fixed a bug in `reg_pc.vhd` (JMP abs at `$xxFE` fetched its high address byte from the wrong page: no carry). |
| `testrom/` | test ROM source (ca65) and the built `testrom.bin` |
| `tools/bin2vhd.c` | converts a ROM `.bin` to `rom_image_pkg.vhd` |
| `tools/hfe2sd.c` | builds an SD card image from Gotek HFE files |
| `tools/optab.py`, `tools/gentab.py` | W65C02S opcode map and the generator for the `DIS.S` tables (its `NAMES` table now lives in `bug65/BUG.S`) |
| `tools/make_font6_pkg.py` | rebuilds `font_pkg.vhd` from Adafruit `glcdfont.c` |
| `tools/make_font_pkg.py` | the old 8×8 font (for the 64-column version) |
| `DOS_COMMANDS.md` | reference list of the ROM DOS commands |
| `calc65/` | CALC65 spreadsheet: source, `CALC65.HEX`, guide, emulator test tools |
| `db65/` | DB65 database: source, `DB65.HEX`, guide, emulator test tools |
| `wp65/` | WP65 word processor: source, `WP65.HEX`, guide, emulator test tools |
| `adv65/` | ADV65 adventure creator: source, `ADV65.HEX`, the sample `CAVE.TXT`, guide, emulator test tools |
| `bug65/` | BUG65 debugger: source, `BUG65.HEX`, guide, emulator test tools |
| `xm65/` | XM65 XMODEM file transfer: source, `XM65.HEX`, guide, emulator test tools |
| `net65/` | NET65 network program (10CL025): source, `NET65.HEX`, guide, tests; the Ethernet port's registers |
| `asm65/` | ASM65 editor and 65C02 macro assembler: source, `ASM65.HEX`, guide, emulator tests (checked against ca65) |
| `btools/` | BTOOLS: `!NUM`, `!AUTO`, `!VARS`, `!XREF` and `!TRACE` for BASIC: source, `BTOOLS.HEX`, guide, emulator tests (with the real BASIC) |
| `games/invaders/` | Space Invaders for OSI mode: source (ca65 and OSI Assembler), `INVADERS.HEX` |
| `games/chess/` | MicroChess with a colour board: source (ca65), `CHESS.HEX` |
| `forth/` | `COLOUR.FTH`: colour words for the ROM's Forth (`PEN`, `PAPER`, `BRIGHT`, `NORMAL`, `CLS`, `AT`) |
| `sim/` | GHDL testbenches and run scripts (`run_c25.sh` for the 10CL025 build, with an SDRAM model) |

## Building and running

1. Open `sbc65.qpf` in Quartus Prime Lite and compile.
2. Program `output_files/sbc65.sof` with the USB-Blaster (lost at power off). To make it permanent: File > Convert Programming Files > `.jic`, configuration device EPCS16 (the board's Winbond 25Q16), flash loader 10CL006Y, add `sbc65.sof`, then program the `.jic`.
3. The build boots the OS-65D ROM straight to the `A*` prompt or MENU ; with an SD card made by hfe2sd, `DI`, `BA` etc. work.

With the test ROM instead (`bin2vhd testrom/testrom.bin rtl/rom_image_pkg.vhd`) the screen (and the serial terminal) show:

```
SBC65 FPGA - Cyclone 10 LP
65C02 opcodes: OK
SRAM $0200-$7FFF: OK
Terminal:  inverse  normal                 (middle word inverted)
Type something:
```

… and "<- row 20 col 45" further down the screen. Anything typed is echoed exactly as typed.

## Changing things

**Baud rate:** the `BAUD` generic in `sbc65_top.vhd` (the 6850's divide-select bits are accepted but the rate is fixed by this generic).

**CPU speed:** the `CPU_DIV` generic (even, at least 10, so 5 MHz max with the SRAM). If you change it, change `-divide_by 50` in `sbc65.sdc`.

**The ROM:** build `bin2vhd.c` (e.g. in Dev-C++), then from the project folder:

```
bin2vhd ROM.bin rtl\rom_image_pkg.vhd
```

A 32K file is taken as `$8000-$FFFF` (an EEPROM image); the `$A000-$BFFF`, `$C100-$DFFF` and `$E000-$FFFF` parts go into the FPGA. An 8K file is placed at `$E000`. Recompile in Quartus.

To rebuild the ROM for this FPGA (48K RAM, I/O at `$C080`), in `rom/`:

```
ca65 ROM.S -o rom.o
ld65 -C rom.cfg -o ROM_FPGA48.bin rom.o
bin2vhd ROM_FPGA48.bin ..\rtl\rom_image_pkg.vhd
```

For the real SBC (32K RAM, ACIA `$8000`, VIA `$9000`):

```
ca65 -D FPGA48=0 ROM.S -o rom.o
ld65 -C rom.cfg -o EEPROM_8000-FFFF_SD.bin rom.o
```

The test ROM in `testrom/` still uses the old `$8000` ACIA, so it does not run on this layout.

**Sync wiring:** if the picture rolls or is inverted, the board's resistor network may expect the opposite polarity on pin 31 or 32.

## Licence

This project is released under the GNU General Public License v3; see [LICENSE](LICENSE). The 65C02 core in `rtl/cpu65c02/` is GPL v3 by Jens Gutschmidt. The character set in `rtl/font_pkg.vhd` comes from Adafruit-GFX under its BSD licence (`tools/LICENSE_Adafruit_GFX_font.txt`). OS-65D is Ohio Scientific's software; `rom/ROM.S` contains a disassembly of it, modified to run from ROM.
