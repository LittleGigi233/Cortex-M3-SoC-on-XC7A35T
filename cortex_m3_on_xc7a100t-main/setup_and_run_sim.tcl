# Portable helper: configure ITCM init, add the testbench, and run XSim behavioral simulation.
# Put this file together with tb_top_hdl.sv and itcm_init.hex in the <project>/sim folder.
# Run:  vivado -mode batch -source sim/setup_and_run_sim.tcl -notrace
# Optional: set environment variable CM3_SKIP_SIM=1 to only configure and skip simulation.

set sim_dir [file dirname [file normalize [info script]]]
set root    [file dirname $sim_dir]
set xpr     [file join $root "vivado_prj" "vivado_prj.xpr"]
set hex     [file join $sim_dir "itcm_init.hex"]
set tb      [file join $sim_dir "tb_top_hdl.sv"]
set bd      [file join $root "bd" "cm3_core" "cm3_core.bd"]

foreach p [list $xpr $hex $tb $bd] {
  if {![file exists $p]} {
    error "Missing file: $p"
  }
}

set hex [string map {\\ /} [file normalize $hex]]
set tb  [string map {\\ /} [file normalize $tb]]

open_project $xpr

set ips [get_ips *CORTEXM3_AXI*]
if {[llength $ips] == 0} {
  error "CORTEXM3_AXI IP not found in project"
}
set ip [lindex $ips 0]
set_property CONFIG.ITCM_INIT_RAM {true} $ip
set_property CONFIG.ITCM_INIT_FILE $hex $ip
puts "ITCM_INIT_RAM  = [get_property CONFIG.ITCM_INIT_RAM $ip]"
puts "ITCM_INIT_FILE = [get_property CONFIG.ITCM_INIT_FILE $ip]"

set bd_obj [get_files $bd]
if {[llength $bd_obj] == 0} {
  error "Block design not found in project: $bd"
}
generate_target all $bd_obj
export_ip_user_files -of_objects $bd_obj -no_script -sync -force -quiet

set sim_fs [get_filesets sim_1]
set tb_obj [get_files -of_objects $sim_fs -quiet $tb]
if {[llength $tb_obj] == 0} {
  add_files -fileset sim_1 -norecurse $tb
  set tb_obj [get_files -of_objects $sim_fs -quiet $tb]
}
if {[llength $tb_obj] > 0} {
  set_property file_type {SystemVerilog} $tb_obj
} else {
  error "Failed to add testbench to sim_1: $tb"
}

set_property top tb_top_hdl [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1
puts "SIM_TOP = [get_property top [get_filesets sim_1]]"

if {[info exists ::env(CM3_SKIP_SIM)] && $::env(CM3_SKIP_SIM) eq "1"} {
  puts "CONFIG_DONE (simulation skipped)"
  close_project
  quit
}

launch_simulation -simset sim_1 -mode behavioral
run all
close_sim
close_project
puts "SIM_DONE"
quit
