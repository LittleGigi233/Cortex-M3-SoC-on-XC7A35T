# Run the self-checking RTL testbench with XSim.
# Normal mode checks the 40 MHz final firmware's "Hello World\r\n" greeting and
# first flow step. For the fast eight-LED test, compile the LED_FLOW_STEP_MS=1
# variant, copy its generated ITCM file over sim/itcm_init.hex (keep a backup),
# and set CM3_SIM_FAST=1.
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set tb         [file join $root_dir "sim" "tb_ego1_selfcheck.sv"]

open_project $xpr
set fs [get_filesets sim_1]
set tb_obj [get_files -of_objects $fs -quiet $tb]
if {[llength $tb_obj] == 0} {
    add_files -fileset sim_1 -norecurse $tb
    set tb_obj [get_files -of_objects $fs -quiet $tb]
}
set_property file_type SystemVerilog $tb_obj
set_property top tb_ego1_selfcheck $fs
set_property top_lib xil_defaultlib $fs
if {[info exists ::env(CM3_SIM_FAST)] && $::env(CM3_SIM_FAST) eq "1"} {
    set_property verilog_define FAST_FLOW $fs
    puts "EGO1_SIM_MODE=fast_flow"
} else {
    set_property verilog_define {} $fs
    puts "EGO1_SIM_MODE=final_firmware"
}
update_compile_order -fileset sim_1
set_property -name {xsim.simulate.runtime} -value {all} -objects $fs
launch_simulation -simset sim_1 -mode behavioral
close_sim
close_project
puts "EGO1_SIM_FINISHED"
quit
