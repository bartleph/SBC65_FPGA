#!/bin/sh
# Simulate the 10CL025 build (SDRAM + VGA): the RAM disk session from
# run_ramdisk.sh, a main-RAM fill and dump, the VGA timing and one VGA frame
# (vga.pgm). The graphics plotter (tb_gfx_plot). The Ethernet MAC (tb_eth, tb_eth.py) and its telnet engine (tb_telnet, tb_telnet.py). Also the SDRAM controller on its own (tb_sdram, at 1 and 2 MHz)
# and the ANSI colours on the VGA screen (tb_colour: one frame, colour.ppm).
# Run from this folder; needs card.img (an SD card image) in work25/.
set -e
mkdir -p work25 && cd work25
for f in reg_pc reg_sp regbank_axy fsm_intnmi fsm_execution_unit core r65c02_tc; do
  ghdl -a -fsynopsys --std=93c --work=r65c02_tc ../../rtl/cpu65c02/$f.vhd
done
ghdl -a -fsynopsys --std=93c ../../rtl/rom_image_pkg.vhd ../../rtl/font_pkg.vhd ../../rtl/mem_blocks.vhd ../../rtl/acia6850.vhd \
     ../../rtl/sdram_ctl.vhd ../../rtl/gfx_plot.vhd ../../rtl/eth_mii.vhd ../../rtl/vdu_vga.vhd ../../rtl/ps2_kbd.vhd ../../rtl/osi_kbd.vhd ../../rtl/terminal.vhd \
     ../../rtl/sbc65_c25_top.vhd ../sdram_model.vhd ../sd_model.vhd ../tb_gfx_plot.vhd ../tb_sdram.vhd ../tb_colour.vhd ../tb_eth.vhd ../tb_telnet.vhd ../tb_c25.vhd
ghdl -e -fsynopsys --std=93c tb_gfx_plot
ghdl -r -fsynopsys --std=93c tb_gfx_plot --ieee-asserts=disable
ghdl -e -fsynopsys --std=93c tb_eth
python3 ../tb_eth.py make
ghdl -r -fsynopsys --std=93c tb_eth --ieee-asserts=disable
python3 ../tb_eth.py check
ghdl -e -fsynopsys --std=93c tb_telnet
ghdl -r -fsynopsys --std=93c tb_telnet --ieee-asserts=disable
python3 ../tb_telnet.py
ghdl -e -fsynopsys --std=93c tb_sdram
ghdl -r -fsynopsys --std=93c tb_sdram -gCPU_DIV=50 --ieee-asserts=disable
ghdl -r -fsynopsys --std=93c tb_sdram -gCPU_DIV=24 --ieee-asserts=disable
ghdl -e -fsynopsys --std=93c tb_colour
ghdl -r -fsynopsys --std=93c tb_colour --ieee-asserts=disable
ghdl -e -fsynopsys --std=93c tb_c25
ghdl -r -fsynopsys --std=93c tb_c25 --ieee-asserts=disable
