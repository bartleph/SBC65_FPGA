# MicroChess

Peter Jennings' MicroChess (1976), the first commercial game for a microcomputer, for the SBC65 FPGA. It uses Daryl Rictor's serial-terminal version with Bill Forster's 2005 corrections, and draws the board in colour on the VGA screen and in Tera Term.

## Loading and playing it

1. At the DOS prompt, type `HL` and send `CHESS.HEX` from Tera Term.
2. Type `GO 3B00` to play.
3. Save it with `MS 3B00 41FF CHESS.APP`. After that, `MR CHESS.APP` loads and starts it.

For the start-up menu, add a line such as `8C MicroChess | MR CHESS.APP` to your MENU file (use the drive you saved it on).

The computer plays White at the top of the board (rows 00 and 10); you play Black at the bottom (rows 60 and 70). Squares are numbered row then column, so the bottom-left corner is `70` and the top-right is `07`.

| Key | What it does |
|---|---|
| `C` | New game: sets up the board |
| digits `0`-`7` | Your move: type the from square then the to square, e.g. `6343` |
| Enter | Makes the move you typed |
| `P` | The computer works out and makes its move |
| `E` | Swaps sides (the board is turned round) |
| `Q` | Back to the DOS |

The **Display** line is the KIM-1's LED display: the piece number, the from square and the to square. After you type a move it shows your move; after `P` it shows the computer's. `CC CC CC` means a new board, `EE EE EE` means sides were swapped, and `FF FF FF` means the computer resigns (or it is stalemate).

While the computer thinks it prints a dot each time it finds a better move. At 1 MHz a move takes from a few seconds to about a minute. The computer knows a few openings and plays them at once.

MicroChess does not check your moves: it moves whatever you tell it to, so play fair. It does not know castling or en passant either; you can castle by moving the king and then the rook as two moves, pressing Enter after each one, before you press `P`.

## Colours

Light squares are cyan and dark squares blue; White's pieces are bright white and Black's bright red. On a terminal without colour (the 10CL006 board) the dark squares show `**` as on the original.

## Memory

| Address | What |
|---|---|
| `$3B00-$41F3` | Program and tables |
| `$41F4-$42A4` | The DOS's zero page, saved while you play |
| `$50-$FF` | Zero page (the board and the counters), put back when you quit |
| `$0176-$0180` | MicroChess's second stack (the move list) |

## Files

| File | What it is |
|---|---|
| `CHESS.S` | Source (ca65) |
| `CHESS.HEX` | Ready to load with `HL` |
| `chess.cfg`, `build.sh` | Build: `./build.sh` makes `CHESS.BIN` and `CHESS.HEX` |
| `tools/cemu.py` | py65 test harness |

## Licence

```
Kim-1 MicroChess (c) 1976-2005 Peter Jennings, www.benlo.com
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.
3. The name of the author may not be used to endorse or promote products
   derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR ''AS IS'' AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES
OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED.
IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY DIRECT, INDIRECT,
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT
NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF
THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

Modified by Daryl Rictor to work over a serial terminal connection, August 2002. Corrections to earlier OCR errors by Bill Forster, August 2005. SBC65 FPGA version (DOS entry and exit, colour board) December 2026.
