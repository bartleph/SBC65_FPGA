#!/bin/sh
# Simulate the RAM disk: MO D R, MS, DI, ML, MD, then MO D 3 (several minutes).
# The last DI gives ERR #A: the small test card holds only image 0.
set -e
mkdir -p work && cd work
for f in reg_pc reg_sp regbank_axy fsm_intnmi fsm_execution_unit core r65c02_tc; do
  ghdl -a -fsynopsys --std=93c --work=r65c02_tc ../../rtl/cpu65c02/$f.vhd
done
ghdl -a -fsynopsys --std=93c ../../rtl/rom_image_pkg.vhd ../../rtl/font_pkg.vhd ../../rtl/mem_blocks.vhd ../../rtl/acia6850.vhd \
     ../../rtl/vdu_composite.vhd ../../rtl/ps2_kbd.vhd ../../rtl/osi_kbd.vhd ../../rtl/terminal.vhd ../../rtl/sbc65_top.vhd \
     ../sd_model.vhd ../tb_ramdisk.vhd
ghdl -e -fsynopsys --std=93c tb_ramdisk
ghdl -r -fsynopsys --std=93c tb_ramdisk --ieee-asserts=disable
