# XM65

XM65 moves files between the SBC65 FPGA computer and a PC over the serial console, using XMODEM. On the PC it works with **Tera Term**: PuTTY has no XMODEM.

It can do four things:
- **S: send an exact copy** of any DOS file to the PC, for a backup. This works for programs, CALC65 sheets, DB65 databases, WP65 documents, anything.
- **R: receive an exact copy** back from the PC, onto any drive and under any name.
- **T: send as text** a WP65 document, an assembler source file or a BASIC program, so you can read or edit it on the PC.
- **U: receive a text file** from the PC and save it as a WP65 document, assembler source or a BASIC program. You choose which.

## Loading and running it

1. At the DOS prompt, type `HL` and send `XM65.HEX`.
2. Type `GO 3B00`.
3. Save it to disk once with `MS 3B00 52FF XM65` (4 tracks). After that, `MR XM65` loads and starts it.

## Setting up Tera Term

Connect Tera Term to the serial port as usual: 19200 baud, 8 bits, no parity, 1 stop bit. On the 10CL025 board it also works over the network, with Tera Term connected by telnet (see [BOARD_10CL025.md](../BOARD_10CL025.md)); setting `TelBin=on` in `TERATERM.INI` makes that surest, and quicker. XM65's menu and messages appear in the Tera Term window. While a transfer is running, don't type on either keyboard: the PS/2 keyboard feeds the same serial input.

## Sending a file to the PC (S or T)

1. In XM65, press `S` (or `T` for text) and type the file name. You can give its drive, as in `B:PEOPLE`.
2. XM65 says *Now start the XMODEM receive in Tera Term*.
3. In Tera Term, choose **File → Transfer → XMODEM → Receive...** and give the PC file a name.
   - For an exact copy, `PEOPLE.X65` is a good name.
   - For text, `.TXT` (or `.ASM` or `.BAS`).
   - Any of the options (Checksum, CRC, 1K) works.
4. When it's done, XM65 says `SENT`.

You have about a minute to start the receive. ESC stops XM65 waiting.

## Receiving a file from the PC (R or U)

1. In XM65, press `R` (or `U` for text) and type the name to save it as, with its drive if needed.
   - For an exact copy, RETURN on its own uses the name the file was sent with. The drive is still the default drive.
   - For text, give a name. Then press `D`, `A` or `B` to save it as a WP65 document, assembler source or a BASIC program.
2. XM65 says *Now start the XMODEM send in Tera Term*.
3. In Tera Term, choose **File → Transfer → XMODEM → Send...** and pick the file. 1K blocks are fine and are quicker.
4. When it's done, XM65 shows `B:NAME RECEIVED`.

The file is made with the DOS `MS` command, so `DI` lists it and `DE` deletes it. If a file of that name exists already, it is replaced.

**Exact copies:** each track of the new file is formatted, then its sectors are written exactly as they were on the original disk. The copy loads and runs just like the original.

**Text received from the PC:**
- PC line ends (CR LF, or LF alone) become the single CR that WP65 uses.
- Tabs become spaces, to the next multiple of 8.
- Other control characters, and the `^Z` padding at the end, are dropped.
- **A document** can be up to about 25,000 characters. Remember that WP65 itself holds about 14,000.
- **Assembler source** is numbered 10, 20, 30 and so on, with runs of spaces packed as AS does. So `T` then `U` brings a file such as `INVADERS.ASM` back ready for AS. A line number at the start of a line of text, as an AS listing shows it (`00010 ; COMMENT`, the number and one space), is left out, since AS source never starts with a digit.
- **A BASIC program** is tokenized as BASIC does it (not inside quotes, after `REM`, or after `DATA` up to the next `:`), and `?` becomes `PRINT`.
  - Each line must start with its line number, and the numbers must go up. Blank lines are left out.
  - As for sending, BASIC's keyword table must be in memory, so run `BA` once and `EXIT` first.
- **Lines** in assembler or BASIC text can be up to 250 characters.
- **Errors:** if a line is too long, or a BASIC line has no number or is out of order, XM65 stops the transfer and says which line of the text it was, for example `LINE 12 OF THE TEXT IS OUT OF ORDER`. Nothing is saved. Fix the line on the PC and send it again.

**Text sent to the PC:**
- Lines end in CR LF.
- Assembler source is sent without its line numbers, with the spaces unpacked.
- BASIC is sent with its keywords as words, using BASIC's keyword table. So, as for WP65, run `BA` once and `EXIT` before starting XM65.

## Other keys

`D` lists a drive's directory: press A–P, or RETURN for the default drive. The drive you pick becomes the default for names without a drive. `Q` returns to the DOS, back on the drive it started on.

## The exact-copy file on the PC

The `.X65` file is a byte stream, padded with `^Z` to a whole XMODEM block:

| Part | Bytes |
|---|---|
| Signature | `X65`, then the version (1) |
| Tracks | 1 byte |
| Name | 14 bytes, space-padded |
| Each track | the DOS `EX` image of the track (`CW`, track, `X`, then for each sector `$76`, sector, pages, the data, `GS`), then a 0 byte |

## Memory

| Address | Use |
|---|---|
| `$3B00`-`$5227` | the program |
| `$5228`-`$59FF` | its variables, the XMODEM block and the line being converted |
| `$5A00`-`$5BFF` | the directory |
| `$5C00`-`$BFFF` | one track, or the file being received |
| `$30`-`$3F` | zero page, saved and put back |

## Building

```
ca65 --cpu 65C02 XM.S -o XM.o
ld65 -C xm.cfg XM.o -o XM.BIN
python3 tools/mkhex.py XM.BIN 3B00 XM65.HEX
```

`XMIO.S` is the console and DOS code shared with WP65. `tools/xemu.py` is the py65 emulator used to test it: a simulated disk, plus an XMODEM sender and receiver playing the PC's part. It tested exact copies both ways, text in and out for all three file types (assembler and BASIC files built exactly as WP65 builds them), CRC and checksum modes, 1K blocks, a corrupted block, a repeated block, and ESC.

XM65 has been tested in that emulator and on the board with Tera Term, including an INVADERS.ASM round trip (T, then U as assembler, then AS).
