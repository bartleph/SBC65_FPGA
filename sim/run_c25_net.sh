#!/bin/sh
# NET65 on the whole 10CL025 design (tb_c25_net): the DOS loads NET65 from
# the card, a pretend PHY sends an ARP question and two pings, net_sys.py
# checks the replies. Slow (about 30 minutes): it simulates the DOS loading
# from the SD card bit by bit. Run from this folder after run_c25.sh has
# compiled the design into work25/; needs node and the web simulator's card
# (sim/web/build.sh makes it).
set -e
cd work25
node ../../net65/mkcard.js netcard.img
python3 ../net_sys.py make
ghdl -a -fsynopsys --std=93c ../tb_c25_net.vhd
ghdl -e -fsynopsys --std=93c tb_c25_net
ghdl -r -fsynopsys --std=93c tb_c25_net --ieee-asserts=disable
python3 ../net_sys.py check
