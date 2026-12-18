# Web simulator

`sbc65-fpga-simulator.html` is the SBC65 FPGA computer (the 10CL025 / VGA build) in one web page, for the 65C02 SBC Simulator page on hobbypcb.co.uk. Build it with:

    ./build.sh

It needs `python3` and `node`. The result is about 200 KB and has everything inside: the ROM, the font, the scripts and a demo SD card.

## What it simulates

| Part | How |
|---|---|
| 65C02 | `cpu.js`, a full W65C02S core |
| Memory | 48K RAM, `rom/ROM_FPGA48.bin` at `$C100-$FFFF`, Forth at `$A000` when the bank latch says so |
| Console ACIA `$C080` | the PC keyboard in, the screen out |
| Screen | `term.js` is `rtl/terminal.vhd` (80 x 32, the ANSI subset, colour); it is drawn with the board's font from `rtl/font_pkg.vhd`, 8 x 15 cells as `rtl/vdu_vga.vhd` does. F9 changes the default colour |
| SD card | on the VIA port B pins (`$C090`), at the SPI level, so the ROM's own driver in `rom/SD.S` runs unchanged. The card is a sparse set of 512-byte blocks, the same layout as `tools/hfe2sd` |
| RAM disk `$C0C0` | 64K |
| Bank latch `$C0A0` | Forth ROM, OSI mode (screen at `$D000`, keyboard matrix at `$DF00` as in `rtl/osi_kbd.vhd`), the extension ROM (bit 3) |
| Screen port `$C0D0` | as on the 10CL025: the cursor position and the screen can be read (BASIC's full-screen editing) |
| Graphics `$C0E0` | as on the 10CL025: 320 × 200 in 4 colours under the text; `GRDEMO.BAS` on drive A |
| Clock | the ROM's `RTCGET` / `RTCSET` are trapped and use the PC's clock (`TI` sets an offset) |
| F10 | reset |

`machine.js` has the details. If the ROM changes, check the clock trap addresses in it (`RTCGET` `$E6E7`, `RTCSET` `$E718`).

## The demo card

`build.sh` makes it in three steps:

1. `card/build1.py`: slot 0 (drive A) from the old simulator's demo disk (`card/demo_disk.json`: BASIC, the BASIC and Forth demos), blank directories on slots 1-7, the `MENU` document and the `CAVE` adventure script.
2. `card/build2.js`: runs the simulator in node and has the ROM itself load each program with `HL` and save it with `MS`: CALC65, DB65, WP65, MicroChess and Space Invaders on C, ASM65 and BUG65 on E, BTOOLS on A, ADV65 on F.
3. `card/build3.js`: ADV65 compiles `CAVE` and saves it as `CAVEGAME`.

`DIRED_BAS=path/DIRED.BAS ./build.sh` types a newer DIRED.BAS into BASIC and saves it in place of the demo disk's.

In the page, **Download card** saves the card in the `hfe2sd -r` format and **Load card** takes such an image, so a real card can be tried in the simulator and the other way round.

## Files

| File | What it is |
|---|---|
| `page.html` | The page; `build.py` fills in the `%%...%%` parts |
| `cpu.js`, `term.js`, `machine.js`, `ui.js` | The simulator |
| `nodesim.js` | The same machine in node, for the card build and for tests |
| `card/` | The card build |
