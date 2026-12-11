# sbc65_c25.sdc - timing constraints for the 10CL025 build (revision sbc65_c25)

create_clock -name clk50 -period 20.000 [get_ports clk50]

# CPU clock = clk50 / CPU_DIV, made by a register (default 1 MHz)
create_generated_clock -name cpu_clk -source [get_ports clk50] -divide_by 50 [get_registers {cpu_clk}]

derive_clock_uncertainty

# The bus is only sampled at fixed points in each CPU cycle (see sbc65_top),
# so transfers between the two clocks always get at least 2 clk50 periods.
set_multicycle_path -from [get_clocks clk50] -to [get_clocks cpu_clk] -setup 2
set_multicycle_path -from [get_clocks clk50] -to [get_clocks cpu_clk] -hold 1
set_multicycle_path -from [get_clocks cpu_clk] -to [get_clocks clk50] -setup 2
set_multicycle_path -from [get_clocks cpu_clk] -to [get_clocks clk50] -hold 1

# Asynchronous inputs / slow outputs
set_false_path -from [get_ports {key0_n uart_rxd ps2_clk ps2_data sd_miso sd_cd i2c_scl i2c_sda}]
set_false_path -to   [get_ports {led_n uart_txd ps2_clk ps2_data sd_cs sd_clk sd_mosi i2c_scl i2c_sda}]
set_false_path -to   [get_ports {vga_hs_n vga_vs_n vga_r[*] vga_g[*] vga_b[*]}]

# SDRAM: the SDRAM clock (25 MHz) is itself a register output, like the
# commands, and every pin has its register in the I/O cell (qsf). Commands
# change 20 ns before the SDRAM edge that takes them and stay 20 ns after
# it; read data is taken 20 ns after the edge it follows (see
# sdram_ctl.vhd). So the pins need no I/O timing of their own.
set_false_path -to   [get_ports {dram_*}]
set_false_path -from [get_ports {dram_dq[*]}]
