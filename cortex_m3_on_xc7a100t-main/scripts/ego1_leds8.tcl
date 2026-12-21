# Widen AXI GPIO channel 1 from four to eight output bits for the EGO1 V2.2
# eight-LED running-light demo, then regenerate the block design outputs.

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set bd         [file join $root_dir "bd" "cm3_core" "cm3_core.bd"]

open_project $xpr
set bd_obj [get_files -quiet $bd]
if {[llength $bd_obj] == 0} {
    error "Block design not found: $bd"
}
open_bd_design $bd_obj
set gpio [get_bd_cells axi_gpio_0]
puts "EGO1_GPIO_WIDTH_BEFORE=[get_property CONFIG.C_GPIO_WIDTH $gpio]"
set_property CONFIG.C_GPIO_WIDTH {8} $gpio
puts "EGO1_GPIO_WIDTH_AFTER=[get_property CONFIG.C_GPIO_WIDTH $gpio]"
puts "EGO1_GPIO2_WIDTH=[get_property CONFIG.C_GPIO2_WIDTH $gpio]"
set valid_rc [catch {validate_bd_design} valid_msg]
puts "EGO1_BD_VALIDATE_RC=$valid_rc MSG=$valid_msg"
if {$valid_rc != 0} {
    error "Block design validation failed: $valid_msg"
}
save_bd_design
close_bd_design [get_bd_designs cm3_core]
set_property SYNTH_CHECKPOINT_MODE None $bd_obj
generate_target all $bd_obj
export_ip_user_files -of_objects $bd_obj -no_script -sync -force -quiet
update_compile_order -fileset sources_1
puts "EGO1_LEDS8_BD_DONE"
close_project
quit
