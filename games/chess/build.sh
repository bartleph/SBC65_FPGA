#!/bin/sh
# Build MicroChess for the SBC65 FPGA: CHESS.BIN (load at $3B00) and CHESS.HEX
set -e
cd "$(dirname "$0")"
ca65 --cpu 65C02 -g CHESS.S -o CHESS.o
ld65 -C chess.cfg -o CHESS.BIN CHESS.o -Ln CHESS.lbl
python3 ../../xm65/tools/mkhex.py CHESS.BIN 3B00 CHESS.HEX
rm -f CHESS.o
