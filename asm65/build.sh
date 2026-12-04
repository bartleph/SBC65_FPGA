#!/bin/sh
# Build ASM65: ASM.BIN (at $3B00), ASM.lbl, ASM65.HEX
set -e
cd "$(dirname "$0")"
ca65 --cpu 65C02 -g ASM.S -o /tmp/ASM.o -l /tmp/ASM.lst
ld65 -C asm.cfg /tmp/ASM.o -o ASM.BIN -Ln ASM.lbl
python3 tools/mkhex.py ASM.BIN 3B00 ASM65.HEX
ls -l ASM.BIN
