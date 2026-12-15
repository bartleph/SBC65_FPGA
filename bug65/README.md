# BUG65

BUG65 is a full-screen 65C02 debugger for the SBC65 FPGA computer, running under the OS-65D V3.3 ROM DOS. With it you can:

- step through your program one instruction at a time, or over a whole `JSR`;
- run it to a breakpoint, or until the current subroutine returns;
- watch and change the registers, the flags, the stack and memory;
- see your own labels from the assembler (AS) in the disassembly, and type them instead of addresses.

```
BUG65  PC=6010  A=48 X=00 Y=00 SP=22  nv-Bdizc

  6000 A2 00    START  LDX  #$00
  6002 BD 20 60 LOOP   LDA  MSG,X
  6005 F0 06           BEQ  DONE
  6007 20 10 60        JSR  PUT
  600A E8              INX
  600B 80 F5           BRA  LOOP
 *600D A9 42    DONE   LDA  #$42
  600F 60              RTS
> 6010 9D 00 70 PUT    STA  $7000,X
  6013 20 0F F0        JSR  $F00F
  6016 60              RTS

STACK  09 60 7E A0 02 04 00 00
7000: 48 00 00 00 00 00 00 00  H.......
...
S STEP O OVER G GO T RTS B BRK C CLR P PC R REG M MEM D DIS Q
```

`>` marks the next instruction to run (PC) and `*` a breakpoint. In the flags, capitals are set and small letters are clear. `STACK` shows the bytes on the stack, starting with the top one.

## It needs the new ROM

Breakpoints work by putting a `BRK` in your code. The ROM's interrupt vector now goes to a small routine, `IRQH`, which passes a `BRK` to BUG65 while BUG65 is running and otherwise just returns, as before. So rebuild the FPGA with this version's `rtl/rom_image_pkg.vhd` first.

BUG65 also borrows the ROM disassembler's tables. If the ROM changes, rebuild BUG65 too (`build.sh` does it).

## Loading and running it

1. At the DOS prompt, type `HL` and send `BUG65.HEX`.
2. Save it once with `MS A000 AFFF BUG65`.
3. From then on, `MR BUG65` starts it.

BUG65 lives at `$A000`-`$AFFF`, so your program can use `$3B00`-`$9FFF`. The assembler keeps its symbol table at the top of memory (from `$BFFA` down), out of BUG65's way, so a program you've just assembled keeps its labels. You can add BUG65 to the start-up menu in the `MENU` document with a line like `9A BUG65 debugger | MR BUG65`.

A typical session:

1. Assemble your program with AS, with its code somewhere in `$3B00`-`$9FFF` (for example `*=$6000`), and go back to the DOS.
2. `MR BUG65`.
3. `P`, then `START` (or `6000`).
4. `S`, `S`, `S`... or `B` and a label, then `G`.
5. `Q` to go back to the DOS.

## Keys

| Key | Does |
|---|---|
| `S` (or space) | **Step**: run one instruction. A `JSR` goes into the subroutine, unless the subroutine is in the ROM, which is stepped over. |
| `O` | **Step over**: like `S`, but a `JSR` runs the whole subroutine and stops after it. |
| `G` | **Go**: run until a breakpoint, a `BRK` of your own, or the program's final `RTS`. |
| `T` | **To the RTS**: run until the current subroutine returns (to the address on the stack). |
| `B` | Breakpoint on or off. Type an address or a label, or nothing for the PC. Up to 8. |
| `C` | Clear all the breakpoints. |
| `P` | Set the PC: type an address or a label, such as `6000` or `START`. |
| `R` | Change a register: `A 12`, `X FF`, `Y 0`, `S 20` (stack pointer), `P 30` (flags), `PC 6000` or `PC LOOP`. |
| `M` | Show memory from an address in the window, and change bytes there: `M 7000` shows it, and `M 7000 41 42 43` also writes `41 42 43` from `$7000`. |
| `D` | Disassemble from another address (blank goes back to the PC). The view follows the PC again when you step off it. |
| `Q` | Quit to the DOS. Your program and the memory are left as they are. |

When you type a line, Backspace rubs out and ESC cancels. Numbers are in hex, and a `$` in front is fine. A word that isn't all hex digits is looked up as a label. Labels are the first 6 letters, as the assembler keeps them.

## Things to know

- **When your program finishes:** BUG65 starts your program with a return address on the stack, so the program's final `RTS` comes back to BUG65 with the message *YOUR PROGRAM HAS RETURNED*.
- **Your own `BRK`:** a `BRK` in your code stops it with a message, and `S` then steps past it.
- **ROM code can't hold a breakpoint**, so BUG65 can't step into it. A `JSR` into the ROM is stepped over. A `JMP` into the ROM stops with a message; use `G` with a breakpoint where it comes back.
- **A program that never stops** (an endless loop with no breakpoint in it) can only be stopped with F10, which resets the computer.
- **The stack:** the DOS starts programs with the stack pointer at about `$26`, so your program and BUG65 share a small stack. That's plenty for most programs, but very deeply nested code could run out.
- **Zero page:** BUG65 borrows bytes `$50`-`$57` while it's stopped. It puts your program's values back every time the program runs, and when you quit.
- **Colour:** the line at the PC is yellow, a line with a breakpoint red, and the registers and flags that the last step (or `G`) changed are red. The colours are ANSI codes, for the 10CL025 board's VGA screen and Tera Term; the 10CL006 board's screen ignores them.
- **Screen:** BUG65 uses 64 columns, so it works in the normal terminal and in OSI mode. Each step redraws the screen, which takes about half a second at 19200 baud.

## Building

```
./build.sh
```

This assembles the ROM to get its listing, makes `ROMSYM.INC` (the addresses of the disassembler's tables in the ROM; the mnemonic names are in `BUG.S` itself), assembles `BUG.S` with ca65/ld65, and writes `BUG65.HEX`. `tools/bemu.py` runs BUG65 in a py65 emulator, with the real ROM and a VT100 screen; `tools/prog.s` and `tools/prog2.s` are the small test programs used with it.
