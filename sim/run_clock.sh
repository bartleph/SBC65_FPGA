#!/bin/sh
# Simulate the whole SBC with a DS3231 model: the menu, then TI, TI 30/11/26 23:17, TI
# (about 10 minutes). Run from this folder; needs card.img (an SD card image) in work/.
set -e
mkdir -p work && cd work
for f in reg_pc reg_sp regbank_axy fsm_intnmi fsm_execution_unit core r65c02_tc; do
  ghdl -a -fsynopsys --std=93c --work=r65c02_tc ../../rtl/cpu65c02/$f.vhd
done
ghdl -a -fsynopsys --std=93c ../../rtl/rom_image_pkg.vhd ../../rtl/font_pkg.vhd ../../rtl/mem_blocks.vhd ../../rtl/acia6850.vhd \
     ../../rtl/vdu_composite.vhd ../../rtl/ps2_kbd.vhd ../../rtl/osi_kbd.vhd ../../rtl/terminal.vhd ../../rtl/sbc65_top.vhd \
     ../sd_model.vhd ../tb_clock.vhd
ghdl -e -fsynopsys --std=93c tb_clock
ghdl -r -fsynopsys --std=93c tb_clock --ieee-asserts=disable
