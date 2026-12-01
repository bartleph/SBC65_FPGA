#!/bin/sh
# BUILD BUG65.  ROMSYM.INC COMES FROM THE ROM'S LISTING (THE DISASSEMBLER'S
# TABLES), SO THE ROM IS ASSEMBLED FIRST.
set -e
(cd ../rom && ca65 ROM.S -o /tmp/rom.o -l /tmp/rom.lst)
python3 mkinc.py /tmp/rom.lst > /dev/null
python3 fixbr.py BUG.S > /dev/null
ca65 --cpu 65C02 -g BUG.S -o /tmp/bug.o
ld65 -C bug.cfg /tmp/bug.o -o BUG.BIN -Ln BUG.lbl
python3 ../wp65/tools/mkhex.py BUG.BIN A000 BUG65.HEX
