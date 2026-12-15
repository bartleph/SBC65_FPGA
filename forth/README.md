# Forth: colours

`COLOUR.FTH` adds words for the ANSI colours to the ROM's Forth (FORTH-79 65C02, `FT`). They work on the 10CL025 board's VGA screen and in Tera Term; the 10CL006 board's screen ignores them.

| Word | Does |
|---|---|
| `n PEN` | Text colour `n` (0-7) |
| `n PAPER` | Background colour `n` (0-7) |
| `BRIGHT` / `DIM` | Bright text on / off |
| `NORMAL` | Normal colours (and not inverse, not bright) |
| `INVERSE` | Inverse video (`NORMAL` ends it) |
| `DEFAULT` | Text in the default colour (the one F9 picks) |
| `BLACK` `RED` `GREEN` `YELLOW` `BLUE` `MAGENTA` `CYAN` `WHITE` | The colour numbers 0-7 |
| `CLS` | Clear the screen, cursor to the top left |
| `row col AT` | Cursor to a row and column (both from 0) |
| `COLOURS` | Show the colours |

For example `RED PEN BRIGHT ." WARNING" NORMAL`, or `BLUE PAPER CLS`.

The whole file is 14 lines of up to 64 characters, so it fits one Forth screen.

## Putting it on the computer

The editor works on two screens at once, 32 lines of 64: screens 0 and 1 together, 2 and 3, and so on. `n EDIT` puts the cursor at the top of screen `n`: line 0 for an even `n`, line 16 (the bottom half) for an odd one. Block 0 can't be loaded (in Forth-79, `0 LOAD` means the keyboard), so the words go in screen 1.

1. Make a file and open screen 1: `1 MAKE COLOUR`, `USE COLOUR`, `1 EDIT`. The cursor is on the first line of the bottom half.
2. In Tera Term set Setup, Serial port, Transmit delay to **60 msec/char** and **300 msec/line**, then paste the file (Edit, Paste). The editor redraws the line after each character, which takes about 36 ms at 19200 baud, so it needs the delay; the cursor jumps about while it does.
3. Ctrl-Q saves and leaves the editor. Then `1 LOAD` and `COLOURS`.

(With the ROM before this change, `1 EDIT` started at the top, in screen 0: press Return 16 times first to get to screen 1.)

After that, each time: `FT`, `USE COLOUR`, `1 LOAD`.

To try the words without keeping them, paste the file at the `OK` prompt instead: Forth reads a whole line before it works on it, so 20 msec/char is enough there.

The words were tested in the ROM's Forth in a 65C02 emulator.
