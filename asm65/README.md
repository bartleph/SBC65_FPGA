# ASM65 - editor and 65C02 macro assembler

ASM65 is a full-screen source editor and a two-pass 65C02 assembler in one program, for the SBC65 FPGA computer running the OS-65D V3.3 ROM DOS. You edit, press `^K A` to assemble, and if there is an error the cursor goes straight to the line. It reads and writes the same source files as the OSI Assembler (AS), so your existing `.ASM` files load as they are.

It has:

- all the W65C02S instructions, including `RMB`/`SMB`/`BBR`/`BBS`, `STP` and `WAI`;
- macros with arguments;
- conditional assembly (`.IF`, `.IFDEF`, `.ELSE` ...);
- include files, so a big program can be split over several files;
- local `@labels`;
- output into memory, straight to a disk file that `MR` can run, or as a listing on the screen.

It works on any 80-column VT100 terminal: the built-in screen, Tera Term or PuTTY.

## Loading and starting it

1. At the DOS prompt, type `HL` and send `ASM65.HEX`.
2. Save it with `MS 3B00 86DF ASM65`.
3. From then on, `MR ASM65` starts it.

For the start-up menu, a line like this in your `MENU` file adds it (key C, file on drive A):

```
CA ASM65 assembler    | MR ASM65
```

When you leave ASM65 (`^K X`) and come back later, the source you were working on is usually still there. ASM65 checks that nothing has written over it first.

## The screen and the keys

The source fills the screen. The second line from the bottom shows the file name (with a `*` if it has changed), the line and column, `OVERWRITE` when insert is off, and the free memory. The bottom line is for messages and questions. `^J` shows the keys.

| Key | What it does |
|---|---|
| Arrows, or `^E` `^X` `^S` `^D` | Move |
| `^A` / `^F` | A word left / right |
| `^R` / `^C` | A page up / down |
| `^Q S` / `^Q D` | Start / end of the line |
| `^Q R` / `^Q C` | Top / end of the source |
| `^Q G` | Go to a line number |
| `^Q F` / `^L` | Find (capitals and small letters alike) / find again. It searches on from the cursor, then once round from the top |
| `Tab` | To the next tab stop (every 8 columns) |
| `Enter` | Split the line. The new line starts in the same column as this line's opcode. |
| `BS` | Delete to the left. In the spaces at the start of a line it goes back to the tab stop before, so one `BS` undoes the indent when you want a label. At the start of a line it joins the line onto the one above. |
| `^G` | Delete the character under the cursor (at the end of a line: join the next line on) |
| `^Y` | Delete the line |
| `^V` | Insert / overwrite |
| `^K B` / `^K K` | Mark the first / last line of a block |
| `^K C` / `^K V` | Copy / move the block to before the cursor's line |
| `^K Y` / `^K H` | Delete / hide the block |
| `^K L` | Load a file |
| `^K S` | Save |
| `^K R` | Read a file in before the cursor's line |
| `^K F` | Directory (asks which drive) |
| `^K D` | Any DOS command: `DI B`, `MO`, `MO C 7`, `DE OLDFILE`, `RN A B`, `CO A C 14-20`, `TI` ... The DOS's output shows, then a key brings the source back. Don't load or run programs from here (`ML`, `MR`, `CA`, `GO`, `LO`, `AS`, `BA` ...): they would go over ASM65 and your source. |
| `^K N` | New, empty source |
| `^K A` | Assemble: `M` into memory, `D` to a disk file, `L` a listing |
| `^K G` | Run the code |
| `^K Z` | 24 or 32 screen lines |
| `^K O` | Colour on / off |
| `^K X` | Quit to the DOS (it asks first if the source hasn't been saved) |

File names can start with a drive, `B:MYPROG`. Without one, the drive of the last file is used.

The screen starts at 24 lines. For the FPGA's own 80 × 32 screen, press `^K Z`, quit with `^K X`, and save the program again with `MS 3B00 86DF ASM65` so that it always starts with 32. (The setting is the byte at `$3B03`.)

**Colour:** the source is shown in colour: labels yellow, opcodes cyan, directives (`.BYTE` ...) magenta, operands normal, strings and `'A'` constants green, and comments dark green. The colours are ANSI codes, so they show on the 10CL025 board's VGA screen and in Tera Term. A code is only sent where the colour changes, but a full redraw still has a little more to send at 19200 baud. `^K O` turns colour off (on the 10CL006 board's screen, which ignores the codes, it makes redrawing a little quicker). To keep it off, quit and save ASM65 again, as for `^K Z` (the setting is the byte at `$3B04`: 1 on, 0 off). Lines in a marked block are shown without colours.

Keys that arrive while ASM65 is busy updating the screen are kept (up to 16), so holding down an arrow key is safe. If you paste a lot of text in from Tera Term, set a delay in its serial port settings, say 5 ms a character and 50 ms a line, or some of it may be lost.

## Writing source

```
; A COMMENT
CHROUT  = $FF00             ; NAME = VALUE
        *= $1300            ; WHERE THE CODE GOES (OR .ORG $1300)
START   LDX #0              ; A LABEL STARTS IN THE FIRST COLUMN
@LOOP   LDA MSG,X           ; @LOOP ONLY COUNTS UNTIL THE NEXT LABEL
        BEQ @DONE
        JSR CHROUT
        INX
        BNE @LOOP
@DONE   RTS
MSG     .BYTE "HELLO",13,10,0
        .END START          ; .END ENDS THE SOURCE; START IS WHERE IT RUNS
```

- **Labels** usually start in the first column, and can have a `:` after them. They can be up to 15 characters (letters, digits, `_` and `.`). As in AS, a label can also be indented (` RESET  LDA #0`): a first word that isn't an opcode, directive or macro is taken as a label.
- **`@labels`** are local: the same `@LOOP` can be used again after the next ordinary label.
- **Opcodes** can be in capitals or small letters.
- **Comments** start with `;`. Anything after the operand and a space is also taken as a comment.

**Numbers:** `$1F`, `%10110`, `31`, and a character: `'A`, `'A'` or `"A"`.

**Expressions** are worked out from left to right; use `[ ]` to group, since `( )` means indirect addressing.

| Sign | Meaning |
|---|---|
| `+ - * / & ^` | Add, subtract, multiply, divide, AND, exclusive OR |
| `!` or `\|` | OR |
| `= <> < > <= >=` | Compare, giving 1 or 0 (handy in `.IF`) |
| `<X`, `>X`, `-X` | Low byte, high byte, minus |
| `*` | Where the code is now |

Examples: `#<MSG`, `#>MSG`, `TABLE+[N*2]`, `*+3`.

There are no spaces inside an expression.

**Zero page:** a name that is defined before it is used, with a value under 256, gives the short zero-page form. A name that is only defined further on gives the absolute form, so define zero-page names near the top.

### Directives

| Directive | What it does |
|---|---|
| `*= addr` or `.ORG addr` | Where the code goes next |
| `NAME = value` | Define a name |
| `.BYTE 1,$FF,'A',"TEXT",'TEXT',<LABEL` | Bytes and text, in `"` or `'` (`.BYT` and `.ASCII` too) |
| `.WORD LABEL,$1234` | 2-byte words, low byte first |
| `.DBYTE $1234` | 2-byte words, high byte first |
| `.RES n` | Leave `n` bytes (`.DS` too). In memory they are left as they were; in a disk file they are 0. |
| `.INCLUDE NAME` | Assemble another source file here (or `"B:NAME"`) |
| `.END [start]` | The end of the source, and where the code runs from |
| `.PAGE` `.TITLE` `.LIST` `.NOLIST` | Allowed, but do nothing |

### Macros

```
PRINT   .MACRO              ; THE NAME IN THE FIRST COLUMN
        LDX #0
L\@     LDA \1,X            ; \1 = THE FIRST ARGUMENT
        BEQ E\@             ; \@ = A NUMBER THAT IS NEW FOR EACH CALL
        JSR CHROUT
        INX
        BNE L\@
E\@
        .ENDM

        PRINT MSG1          ; CALLING IT
        PRINT MSG2
```

- **Arguments:** `\1` to `\9` are the arguments, split at commas. `\0` is how many there were.
- **Labels inside a macro:** use `\@` to make them different for each call (`L\@` becomes `L1`, `L2` ...).
- **Size:** a macro can be up to 255 characters.
- **Nesting:** macros can call macros, and include files can include others, up to 6 deep in all.

### Conditional assembly

```
DEBUG   = 1
        .IF DEBUG           ; NOT 0 = TRUE
        JSR SHOWREGS
        .ELSE
        NOP
        .ENDIF
        .IFDEF FPGA         ; DEFINED (SO FAR)?
        .IFNDEF FPGA        ; NOT DEFINED?
        .IF \0>1            ; IN A MACRO: MORE THAN ONE ARGUMENT?
```

`.IF`s can be inside each other, up to 16 deep. The value after `.IF` must already be known on that line.

### Include files

A long program can be kept in several files, with a short main file:

```
        .INCLUDE B:PART1
        .INCLUDE B:PART2
```

The included files are read from the disk a line at a time while assembling, so they don't need room in memory. Only the main file is in the editor. They can be OSI Assembler source or WP65 documents. If there is an error in one, the cursor goes to its `.INCLUDE` line, and the message says the file and the line, e.g. `NOT DEFINED: FOO (IN B:PART2, LINE 37)`.

## Assembling: `^K A`

**M - into memory.**
- **Where:** the code goes where `*=` says. While ASM65 is running, that must be:
  - `$1300`-`$21FF`;
  - or the free space between the end of your source and the symbols (the status line's FREE).
  
  Anywhere else would go over the DOS, ASM65 or your source, and you get a message saying so.
- **Running it:** `^K G` runs it with a `JSR`, from the address you give (the `.END` address is offered). The program's `RTS` comes back to ASM65.
- **Debugging it:** when you quit, the symbols are left where BUG65 looks for them (`$BFFA` down, as AS leaves them). So you can quit, run `MR BUG65` and step through your code with its labels. (If your source reaches up into that area, it is not kept for next time, so save it first; ASM65 asks.)

**D - to a disk file.**
- **What it writes:** the code goes straight to a machine-code file, in the same format `MS` makes, so `MR NAME` loads it and runs it from the `.END` address.
- **Any address:** this works for code at any address, even where ASM65 itself is, such as `$3B00` for a program that is run on its own.
- **In order:** the code must go up in order; a `*=` that goes back is an error. Gaps are filled with 0.

**L - a listing.** The listing is shown a screen at a time:
- each line has its number, the address and up to 3 of its bytes, then the source;
- lines from a macro are marked `+`, and lines from an include file `I`;
- the symbols follow at the end, in order of name;
- `SPACE` shows another page, `RETURN` one more line, `ESC` stops.

Nothing is stored. To keep a listing, log it in Tera Term.

If there is an error, the assembly stops, and the cursor goes to the line with the message.

## Memory

| Address | Use |
|---|---|
| `$0200`-`$0AFF` | ASM65's variables |
| `$0B00`-`$12FF` | One track of a file (and the directory) |
| `$1300`-`$21FF` | Free for your code |
| `$3B00`-`$86DF` | ASM65 |
| `$86E0`-`$86FF` | The source's header (so it is kept while you are away) |
| `$8700`-`$BFFF` | The source (up from `$8700`), and the symbols and macros (down from `$BFFF`). About 14K in all. |
| `$30`-`$AF` | Zero page, saved at the start and put back at the end (and while `^K G` runs your code) |

The source is kept as AS keeps it, with runs of the same character packed (a run of spaces takes 2 bytes), so the indenting costs little. A bigger program should be split into include files.

## Speed

The board's 65C02 runs at 1 MHz. Assembling the 1,100-line Space Invaders source, split over four include files, takes about 13 seconds plus the disk time. It goes faster with the source in memory than from include files.

## Compared with the OSI Assembler

- **The files are the same format** (line-numbered, packed AS source).
  - ASM65 loads AS files and drops the line numbers.
  - When it saves, it numbers the lines 10, 20, 30 and so on.
  - AS should load files ASM65 has saved (not yet tried on the board), but it won't understand macros, `.IF`, `@labels` and the other new things.
- **Things AS doesn't have:** macros, conditionals, include files, local labels, labels longer than 6 characters, `[ ]` and comparisons in expressions, and the disk-file output.
- **The symbols BUG65 is given** are cut to 6 characters (letters and digits only), as AS's are.

## Building it

```
./build.sh
```

`build.sh` runs `ca65 --cpu 65C02 ASM.S` and `ld65 -C asm.cfg`, and then makes `ASM65.HEX` (at `$3B00`). The source files are:

| File | What it is |
|---|---|
| `ASM.S` | Start, quit, memory map |
| `ASMIO.S` | The console and the DOS calls |
| `ASMED.S` | The editor |
| `ASMFILE.S` | Loading, saving, and reading include files |
| `ASMX.S` | Symbols and expressions |
| `ASMA.S` | The assembler: passes, directives, macros, conditionals, instructions |
| `ASMOUT.S` | Memory, disk-file and listing output; `^K G`; the symbols for BUG65 |
| `ASMOP.S` | The opcode table, made by `tools/gen_op.py` from `../tools/optab.py` |

`tools/` has the py65 emulator used to test ASM65 (`emu.py`, with a simulated disk and VT100 screen) and the tests:
- `test_opcodes.py` assembles every 65C02 opcode in every mode and compares the bytes with ca65.
- `test_invaders.py` assembles `games/invaders/INVADERS.ASM`, split into four include files, to a disk file, and compares it with ca65's output for the same source.
- `test_features.py` checks macros, conditionals, local labels and expressions the same way.
- Others cover the error messages, the listing, running code, editing, saving, quitting and starting with rubbish in memory.

ASM65 has been tested in that emulator, but not yet on the board.
