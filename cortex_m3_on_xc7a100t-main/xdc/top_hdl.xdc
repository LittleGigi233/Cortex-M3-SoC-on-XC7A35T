# EGO1 (XC7A35T-1CSG324C) constraints for the Cortex-M3 SoC.
# Pin assignments verified against EGO1_UserManual_v1.2(1).pdf.

set_property IOSTANDARD LVCMOS33 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports swclk]
set_property IOSTANDARD LVCMOS33 [get_ports swdio]
set_property IOSTANDARD LVCMOS33 [get_ports uart_rxd]
set_property IOSTANDARD LVCMOS33 [get_ports uart_txd]
set_property IOSTANDARD LVCMOS33 [get_ports {key[3] key[2] key[1] key[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[7] led[6] led[5] led[4] led[3] led[2] led[1] led[0]}]

# System clock: EGO1 supplies a 100 MHz clock on P17.
# The Clocking Wizard generates its own input-clock constraint for this port;
# duplicating create_clock here would override that generated clock and cause
# constraints that refer to it to be ignored.
set_property PACKAGE_PIN P17 [get_ports clk]

# Dedicated active-low reset button RST (S6).
set_property PACKAGE_PIN P15 [get_ports rst_n]

# EGO1 V2.2 eight green LEDs D2_7..D2_0; output high turns an LED on.
# led[7] -> D2_0 and led[0] -> D2_7, so shifting a one-hot pattern right
# walks D2_0, D2_1, ... D2_7 in order.
set_property PACKAGE_PIN F6 [get_ports {led[0]}]
set_property PACKAGE_PIN G4 [get_ports {led[1]}]
set_property PACKAGE_PIN G3 [get_ports {led[2]}]
set_property PACKAGE_PIN J4 [get_ports {led[3]}]
set_property PACKAGE_PIN H4 [get_ports {led[4]}]
set_property PACKAGE_PIN J3 [get_ports {led[5]}]
set_property PACKAGE_PIN J2 [get_ports {led[6]}]
set_property PACKAGE_PIN K2 [get_ports {led[7]}]

# User push buttons S0-S3; normally low, pressed = high.
set_property PACKAGE_PIN R11 [get_ports {key[0]}]
set_property PACKAGE_PIN R17 [get_ports {key[1]}]
set_property PACKAGE_PIN R15 [get_ports {key[2]}]
set_property PACKAGE_PIN V1  [get_ports {key[3]}]

# On-board CP2102 USB-UART. The CP2102 UART_RX pin is the FPGA transmitter
# and the CP2102 UART_TX pin is the FPGA receiver.
set_property PACKAGE_PIN T4 [get_ports uart_txd]
set_property PACKAGE_PIN N5 [get_ports uart_rxd]

# Arm SWD is brought out on J5 pins 17/18 (E15/E16). E15 is a dedicated
# single-ended clock-capable input, needed because the debug core treats SWCLK
# as a clock and the router promotes it to a global clock buffer.
set_property PACKAGE_PIN E15 [get_ports swclk]
set_property PACKAGE_PIN E16 [get_ports swdio]

# Board configuration flash is a 3.3 V N25Q32 driven in x4 mode.
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
