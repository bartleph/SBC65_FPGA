# BTOOLS - BASIC tools

BTOOLS adds eight commands to OS-65D BASIC on the FPGA computer:

| Command | What it does |
|---|---|
| `!NUM [start[,step]]` | Renumber the whole program (default `10,10`). `GOTO`, `GOSUB`, `THEN`, `RUN` and `ON ... GOTO/GOSUB` lists follow their lines |
| `!AUTO [start[,step]]` | Line numbers as you type (default `10,10`). Press Return on an empty numbered line to stop |
| `!VARS` | The variables and their values, then the arrays and their sizes |
| `!XREF` | Every variable, array and `FN`, with the lines that use it |
| `!TRACE [ON\|STEP\|OFF]` | Show each line number, `[10]`, as the program runs; `STEP` waits for a key at each line |
| `!PEN n` | Text colour `n`: 0 black, 1 red, 2 green, 3 yellow, 4 blue, 5 magenta, 6 cyan, 7 white; 8-15 the same, bright |
| `!PAPER n` | Background colour `n` (0-7) |
| `!NORMAL` | Normal colours again |

They are typed in BASIC's direct mode, like `!DIR`. ESC or Ctrl-C stops a long `!VARS` or `!XREF` listing, and the space bar pauses it.

## Loading it

1. At the DOS prompt, type `HL` and send `BTOOLS.HEX` from the terminal, as for the other programs.
2. Save it once: `MS B000 BDFF BTOOLS`.
3. From then on, type `!MR BTOOLS` in BASIC (or `MR BTOOLS` at the DOS prompt) before you start work. It prints:

```
BTOOLS: !NUM !AUTO !VARS !XREF !TRACE !PEN !PAPER !NORMAL
```

Load it before you `RUN` anything: loading it throws away BASIC's strings.

BTOOLS lives at `$B000-$BFFF`, so it takes 4K from BASIC: `PRINT FRE(0)` shows about 30000 instead of 34177. BASIC started later with `BA` also stops below it. It stays until the power goes off, or until another program (CALC65, DB65, WP65, the assembler...) uses that memory; then load it again.

## The commands

### !NUM

```
!NUM            10, 20, 30 ...
!NUM 100,10     100, 110, 120 ...
!NUM 1000,5
```

The whole program is renumbered in order. A reference to a line that doesn't exist is left as it is, with a warning such as `NO LINE 99 (IN LINE 20)` (the old line number). If the last number would pass 63999, nothing is changed. Line numbers inside quotes, `REM` and `DATA` are left alone.

Renumbering clears the variables, as `CLEAR` does. Use it in direct mode, not from a running program.

### !AUTO

```
!AUTO           10, 20, 30 ...
!AUTO 1000,10
```

Each new line starts with its number. Type the rest of the line and press Return; the next number appears. To stop, press Return (or ESC) straight after a number: BASIC shows `@`, which throws that line away. Lines already there with the same numbers are replaced, as they would be if you typed them. An `INPUT` in a running program doesn't get a number.

### !VARS

```
A = 5
B$ = "HI"
AB = 1.5
X = -12.25
C(3)
N$(2,4)
```

Numbers are shown by BASIC's own number printing, so they look as `PRINT` shows them. Arrays show the sizes they were `DIM`ed with. The variables exist only after a `RUN`, so before that `!VARS` says `NO VARIABLES`.

### !XREF

```
A       10 15 40
AB      10
B$      10
C()     7 12
I       12
N$()    7
X       50
```

It lists every name in the program in alphabetical order, with each line that uses it. Only the first two letters of a name count in BASIC, so `SCORE` and `SCALE` are both `SC`. `FN` functions show as `FNA`. Up to 160 different names are listed. Names in comment lines without `REM` (such as `2003 DAVID TEWKSBARY`) are listed too, since BASIC would read them as statements.

### !TRACE

```
!TRACE          (or !TRACE ON)
RUN
[10][20] 1 [30][20] 2 [30][20] 3 [30][40][100][50]
```

Each line's number is shown in brackets as the line starts, mixed in with what the program prints. A `GOTO` back to the same line shows it again. Returning from a `GOSUB` into the middle of a line doesn't, since that isn't the start of a line. Nothing is shown for lines you type in direct mode.

`!TRACE STEP` waits for a key at each line: any key runs that line, and ESC turns tracing off and lets the program carry on. `!TRACE OFF` turns it off. While tracing, BASIC runs a little slower, and `TAB` and `,` may not line up, because BASIC doesn't know about the brackets on the screen.

## How it works

The ROM's DOSX passes a command it doesn't know to RAM: when `$BFF0` holds `BT65`, it jumps to `$BFF4` with the command line at `(INBUF)`. Without BTOOLS (or after something has written over it), such a command is still `ERR #7`. So the ROM needs the version that has this hook (`rom/DOSX.S`, `UCMD`); this changes the FPGA ROM, so Quartus needs a recompile.

While a DOS command runs from BASIC, BASIC's zero page is kept at `$2F79`. BTOOLS reads the program and variable pointers there, and changes them there after `!NUM` (and the end address in the header at `$3A7B`, which BASIC reads back after a DOS command, and which `PU` uses). `!VARS` puts BASIC's zero page back for a moment and calls BASIC's own `MOVFM` (`$1A9D`) and `FOUT` (`$1CEC`) to print each number. `!TRACE` points the `JMP $17BE` at the end of BASIC's CHRGET (at `$CD` in its zero page) at its own routine first. That routine shows the line number when the two bytes before the text pointer are the current line number (`$86`), which is so only at the start of a line. `!AUTO` puts its own routine in the ACIA input entry at `$2301`. It gives BASIC the digits of the next number at the start of each line typed for BASIC's direct mode (it checks the return address of BASIC's main loop, `$047F`, on the stack, so an `INPUT` statement isn't numbered).

These addresses are those of the OS-65D 3.3 9-digit BASIC that the ROM's `BA` loads.

### !PEN, !PAPER, !NORMAL

They send the ANSI colour codes (`ESC [ ... m`) to the console, for the 10CL025 board's VGA screen and Tera Term. Like all the `!` commands they are typed in direct mode; in a program use `DISK!"PEN 9"`, or print the codes yourself (`PRINT CHR$(27);CHR$(91);"31m"`). The 10CL006 board's screen ignores them. A number that is missing or too big gives `ERR #8`. The text colour is `!PEN`, not `!INK`: the DOS would take `!INK` as its `IN` (initialise) command.

## Files

| File | |
|---|---|
| `BT.S` | The source (ca65) |
| `build.sh` | Builds `BT.BIN` and `BTOOLS.HEX` |
| `BTOOLS.HEX` | `$B000-$BDFF`, for `HL` |
| `tools/emu.py` | py65 with the real ROM and BASIC, the console and the RAM disk |
| `tools/test_btools.py` | The tests: each command (`!TRACE STEP` too), `INPUT` under `!AUTO`, warnings, and renumbering `basic/HANGMAN_FPGA.BAS` with every reference checked |

BASIC isn't in this repository: `tools/emu.py` reads it from an SD-card image with an OS-65D disk in slot 0 (`BTOOLS_CARD=/path/card.img`, default `sim/work/card.img`).
