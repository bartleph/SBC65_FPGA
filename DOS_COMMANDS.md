# OS-65D ROM DOS commands

The commands in the ROM DOS (`rom/ROM.S`, `rom/DOSX.S`, `rom/SD.S`), for this FPGA and the real SBC.

How to read the table:

- `[ ]` means the part is optional.
- Addresses (`mmmm`, `ssss`, `eeee`) and track numbers (`tt`) are in hex.
- ESC or Ctrl-C stops a long listing, and space pauses it.
- The prompt is green, `DI`'s heading cyan and `ERR #n` red (ANSI colour codes, for the 10CL025 board's VGA screen and Tera Term; the 10CL006 board's screen ignores them).

## Loading and running programs

| Command | What it does |
|---|---|
| `BA` | Start BASIC |
| `AS` | Start ASM65 (the same as `MR ASM65.APP`, from the current drive; `ERR #C` if it isn't there). On the real SBC, `AS` still loads the old OSI Assembler from the disk |
| `EM` | Real SBC only: start the Extended Monitor (the FPGA ROM has no `EM`; it gives `ERR #7`) |
| `RE B` / `RE M` | Go back into BASIC / the monitor without reloading it. `RE A` (the old Assembler) and `RE E` (EM) are on the real SBC only; the FPGA ROM gives `ERR #7` |
| `FT` | Start Forth from the ROM at `$A000` |
| `GO mmmm` | Run code at `mmmm` (the program can return to DOS with RTS) |
| `LO name` / `LO tt` | Load a file, or the file at track `tt`, into the workspace |
| `PU name` / `PU tt` | Save the workspace back to that file or track |
| `XQ name` | Load a file and run it |
| `MS ssss eeee name[@xxxx]` | Save memory `ssss`–`eeee` as a named machine-code file. With `@xxxx` it loads back at `xxxx` |
| `ML name` | Load a machine-code file saved with `MS` |
| `MR name` | Load a machine-code file and run it |
| `MN` | The start-up menu (also shown at power-up and after F10). The choices come from the WP65 document `MENU` on drive A (see the README). It is in ROM, so when a program it started ends, the menu comes back. `D` or ESC leaves it for the DOS prompt. |
| `HL` | Load a hex file sent to the console. See the notes below |

### DOS commands from BASIC

In BASIC, a line that starts with `!` is a DOS command, so `!DIR`, `!SE B` or `!PU NAME` do the same as `DISK!"DIR"`, `DISK!"SE B"` and `DISK!"PU NAME"`. Type it straight after the `!`, without quotes. The command goes up to the end of the line or a `:`, so `!DI B:` lists drive B and `!SE B:LIST` changes drive and then lists the program. This only works when you type it at the `Ok` prompt; in a program, use `DISK!"..."` as before.

`!` followed by a line number, or on its own, is still BASIC's line editor (`EDIT`).

In the line editor (`EDIT 100` or `!100`) the line is shown with the cursor at the end. The arrow keys move the cursor: Left and Right by one character, Up to the start of the line, Down to the end. Typing inserts at the cursor, Delete removes the character under it, and Return keeps the whole line. Backspace moves left (it is the editor's Ctrl-H); the old keys Ctrl-H, Ctrl-P, Ctrl-F and Ctrl-R still work. BASIC's `Ok` prompt and `INPUT` use the same editor, so the arrows work there too. At the `A*` prompt the arrow keys are ignored.

**Full-screen editing (10CL025 board).** In BASIC, Up or Down takes the cursor off the line you are typing: the arrow keys then move it anywhere on the screen, typing overwrites what is there, and Backspace or Delete rubs out to the left. Return takes the whole screen line the cursor is on as the line typed, so you can `LIST`, move up to a line, change it and press Return to store it (then carry on with the next line). ESC on its own gives up and enters nothing. On the 10CL006 board, Up and Down go to the start and end of the line instead.

## Graphics in BASIC (10CL025 board)

The 10CL025 build has a 320 × 200 graphics screen in 4 colours, shown double size under the text. BASIC drives it with these statements. Each starts with `!`, takes ordinary BASIC expressions (variables are fine) and can go anywhere in a line, e.g. `FOR I=0 TO 99:!PLOT I,I:NEXT`. X is 0-319 across, Y 0-199 down from the top; points off the screen are left out. `c` is a colour 0-3; leave it out to use the `!INK` colour.

| Statement | What it does |
|---|---|
| `!GR [m]` | graphics on: `!GR` or `!GR 1` under the text, `!GR 2` graphics only, `!GR 0` off. Also sets `!INK 3`. |
| `!CLG [c]` | clear the graphics to colour c (0) |
| `!INK c` | the colour for what follows |
| `!PAL n,a` | show colour n (0-3) as ANSI colour a (0-15: 0 black, 9 bright red, 11 bright yellow, 12 bright blue, 15 white ...). At power-up: 0 black, 1 bright red, 2 bright yellow, 3 white. |
| `!PLOT x,y[,c]` | a point |
| `!LINE x0,y0,x1,y1[,c]` | a line |
| `!DRAW x,y[,c]` | a line from the last point |
| `!BOX x0,y0,x1,y1[,c]` | a rectangle's outline |
| `!RECT x0,y0,x1,y1[,c]` | a filled rectangle |
| `!CIRCLE x,y,r[,c]` | a circle |

Where the graphics are colour 0 the text's background shows; the text is always drawn on top (unless `!GR 2`). `LIST` shows the `!` as `EDIT` (`EDITPLOT 10,20`); it works the same if you re-enter such a line. `GRDEMO.BAS` on the simulator's drive A shows them all: `DISK!"LO GRDEMO.BAS"` then `RUN`. The hardware (`$C0E0-$C0EF`) is described in [README.md](README.md). On the 10CL006 board these are not there (`!PLOT` gives `ERR #7`).

With BTOOLS loaded (`!MR BTOOLS`, see `btools/README.md`), BASIC also has `!NUM`, `!AUTO`, `!VARS`, `!XREF` and `!TRACE`. The DOS hands a command it doesn't know to a program in RAM that has put `BT65` and a `JMP` at `$BFF0`; otherwise it is `ERR #7` as before.

### HL formats

`HL` accepts both of these formats, even mixed in one file:

- **Intel HEX:** `:` records.
- **MOS Technology checksum:** `;` records. This is the OSI Assembler's checksum output.

While it loads:

- Each good record prints `.`.
- A record with a bad checksum prints `X`.
- The load ends on an end-of-file record, after about 2 seconds of silence once something has loaded, or on ESC.
- It then prints `LOADED ssss-eeee`, plus `BAD: nn` if any records failed.

## Files and directory

| Command | What it does |
|---|---|
| `DI` | Directory sorted by track, then the free tracks. The heading names the drive (`DIRECTORY  DRIVE E`) |
| `DI B` / `DI B:` | The same for drive B (or any drive A-P), then back to the drive you were on |
| `DI tt` | Sector map of track `tt` |
| `RN old new` | Rename a file |
| `DE name` | Delete a file (asks `SURE?`) |
| `TY name` | Type a text file. Assembler source, BASIC and Forth screens are shown readably |
| `SY N` / `SY V` | List the assembler symbol table sorted by name / by value |

## Disks and drives

| Command | What it does |
|---|---|
| `SE A` … `SE P` | Select the drive (16 drives, A-P) |
| `MO` | List which SD-card disk images are mounted |
| `MO d n` | Mount disk image `n` (0–255) on drive `d`, e.g. `MO B 12` |
| `MO d R` | Make drive `d` the RAM disk, the SRAM's spare 64K (FPGA only; see the README). It is set up empty the first time and keeps its files until the power goes off. `MO d n` puts the SD-card image back |
| (network drive) | On the 10CL025 board, one drive can be a disk image on another computer: `;SERVER` and `;DRIVE` lines in the `MENU` file set it up ([netdrive/README.md](netdrive/README.md)). It takes the RAM disk's place; `MO d R` gives the RAM disk back until the next reset |
| `CO s d [tt[-tt]]` | Copy tracks from drive `s` to drive `d`, either all of them or a range |
| `VE [tt[-tt]]` | Verify: read every sector |
| `IN tt` | Format one track |
| `IN` | Format the whole disk (asks `ARE YOU SURE?`) |
| `HO` | Move the head back to track 0 |
| `CA mmmm=tt,s` | Load sector `s` of track `tt` into memory at `mmmm` |
| `SA tt,s=mmmm/p` | Save `p` pages of memory, starting at `mmmm`, as sector `s` of track `tt` |
| `EX mmmm=tt` | Read a whole raw track into memory at `mmmm` |
| `DT` | Show the disk timing |
| `DT G` | Gotek timing (head 0 ms, step 3 ms) |
| `DT R` | Real-drive timing (head 40 ms, step 8 ms) |
| `DT hh ss` | Your own head and step delays in ms (decimal 0–255) |
| `PX` | Print the disk PIA values for each drive (diagnostic) |

`DT`, `PX` and `HO` are for floppy and Gotek drives on the real SBC. With SD-card disks you don't need them.

`CO`, `TY` and `VE` use `$7000`–`$77FF` as a sector buffer.

## Clock

| Command | What it does |
|---|---|
| `TI` | Show the date and time from the DS3231 clock module, as `30/11/2026 23:17:05` |
| `TI DD/MM/YY HH:MM[:SS]` | Set the date and time (24-hour; a four-digit year is fine) |

`NO CLOCK` means the module didn't answer. See the README for the wiring and for reading the clock from programs.

## Memory

| Command | What it does |
|---|---|
| `MD ssss [eeee]` | Hex dump of memory |
| `MF ssss eeee bb` | Fill memory with byte `bb` |
| `MM ssss eeee dddd` | Copy a block to `dddd`. Overlapping blocks are handled safely |

## Input and output

| Command | What it does |
|---|---|
| `IO ii,oo` | Set the input and output device masks. Output device #4 (`08`) is the printer: on the 10CL025 board it prints on the network printer through the Pi ([netdrive/README.md](netdrive/README.md#printing)). `IO ,09` sends everything to the screen and the printer, `IO ,01` puts it back. In BASIC, `PRINT #4,...` and `LIST #4` print |
| `ME iiii,oooo` | Set the memory input and output pointers |
