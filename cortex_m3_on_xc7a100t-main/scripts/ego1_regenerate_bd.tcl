# Refresh all Block Design/IP output products from the current saved project.
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set bd         [file join $root_dir "bd" "cm3_core" "cm3_core.bd"]

open_project $xpr
set bd_obj [get_files -quiet $bd]
puts "EGO1_BD_OBJECT=$bd_obj"
open_bd_design $bd_obj
validate_bd_design
save_bd_design
close_bd_design [get_bd_designs cm3_core]
# Preserve the project's timing-closed global synthesis flow.
set_property SYNTH_CHECKPOINT_MODE None $bd_obj
generate_target all $bd_obj
export_ip_user_files -of_objects $bd_obj -no_script -sync -force -quiet
update_compile_order -fileset sources_1
puts "EGO1_BD_REGENERATED"
close_project
quit
