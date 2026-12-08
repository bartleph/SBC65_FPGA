#!/bin/sh
# Build BTOOLS: BT.BIN (at $B000), BT.lbl, BTOOLS.HEX ($B000-$BCFF, the
# part that is saved; the rest is workspace that INSTALL sets up)
set -e
cd "$(dirname "$0")"
ca65 --cpu 65C02 -g BT.S -o /tmp/BT.o -l /tmp/BT.lst
ld65 -t none /tmp/BT.o -o BT.BIN -Ln BT.lbl
head -c 3328 BT.BIN > /tmp/BTSAVE.BIN
python3 tools/mkhex.py /tmp/BTSAVE.BIN B000 BTOOLS.HEX
ls -l BT.BIN BTOOLS.HEX
