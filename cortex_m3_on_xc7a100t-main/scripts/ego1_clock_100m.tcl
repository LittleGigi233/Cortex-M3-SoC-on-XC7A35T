# Configure the Cortex-M3 clock wizard for the EGO1 100 MHz oscillator.
# The generated CPU/bus/UART clock is 40 MHz. 50 MHz was implemented and routed
# but failed setup by 0.485 ns on the vendor core's internal paths; 40 MHz
# provides timing margin on the xc7a35t-1 part while keeping UART timing exact.

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set bd         [file join $root_dir "bd" "cm3_core" "cm3_core.bd"]

open_project $xpr
set bd_obj [get_files -quiet $bd]
if {[llength $bd_obj] == 0} {
    error "Block design not found in project: $bd"
}
open_bd_design $bd_obj
set clk_cell [get_bd_cells clk_wiz_0]
puts "EGO1_CLK_BEFORE_PRIM=[get_property CONFIG.PRIM_IN_FREQ $clk_cell]"
puts "EGO1_CLK_BEFORE_PERIOD=[get_property CONFIG.MMCM_CLKIN1_PERIOD $clk_cell]"
puts "EGO1_CLK_BEFORE_MULT=[get_property CONFIG.MMCM_CLKFBOUT_MULT_F $clk_cell]"
puts "EGO1_CLK_BEFORE_DIV=[get_property CONFIG.MMCM_CLKOUT0_DIVIDE_F $clk_cell]"

set_property -dict [list \
    CONFIG.PRIM_IN_FREQ {100.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {40.000} \
] $clk_cell
set_property CONFIG.FREQ_HZ {100000000} [get_bd_ports cm3_clk]

puts "EGO1_CLK_AFTER_PRIM=[get_property CONFIG.PRIM_IN_FREQ $clk_cell]"
puts "EGO1_CLK_AFTER_PERIOD=[get_property CONFIG.MMCM_CLKIN1_PERIOD $clk_cell]"
puts "EGO1_CLK_AFTER_MULT=[get_property CONFIG.MMCM_CLKFBOUT_MULT_F $clk_cell]"
puts "EGO1_CLK_AFTER_DIV=[get_property CONFIG.MMCM_CLKOUT0_DIVIDE_F $clk_cell]"

set valid_rc [catch {validate_bd_design} valid_msg]
puts "EGO1_BD_VALIDATE_RC=$valid_rc MSG=$valid_msg"
if {$valid_rc != 0} {
    error "Block design validation failed: $valid_msg"
}
save_bd_design
close_bd_design [get_bd_designs cm3_core]

generate_target all $bd_obj
export_ip_user_files -of_objects $bd_obj -no_script -sync -force -quiet
update_compile_order -fileset sources_1
puts "EGO1_CLOCK_CONFIG_DONE"
close_project
quit
