#!/bin/sh
set -e
python3 tools/fixbr.py ADV.S >/dev/null
ca65 --cpu 65C02 -g ADV.S -o /tmp/adv.o -l /tmp/adv.lst
ld65 -C adv.cfg /tmp/adv.o -o ADV.BIN -Ln ADV.lbl -m /tmp/adv.map
grep "__BSS_RUN__\|__BSS_SIZE__" ADV.lbl | tr '\n' ' '; echo
