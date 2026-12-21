# Retarget the upstream Cortex-M3-on-Artix-7 project to the EGO1 board.
# Usage:
#   vivado -mode batch -nojournal -log build_logs/retarget.log -source scripts/ego1_retarget.tcl

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set bd         [file join $root_dir "bd" "cm3_core" "cm3_core.bd"]
set itcm_hex   [file join $root_dir "sim" "itcm_init.hex"]
set ego1_part  "xc7a35tcsg324-1"

foreach p [list $xpr $bd $itcm_hex] {
    if {![file exists $p]} {
        error "Required input is missing: $p"
    }
}

set itcm_hex [string map {\\ /} [file normalize $itcm_hex]]
open_project $xpr

puts "EGO1_PART_BEFORE=[get_property part [current_project]]"
set_property part $ego1_part [current_project]
puts "EGO1_PART_AFTER=[get_property part [current_project]]"

report_ip_status

set rc [catch {upgrade_ip [get_ips]} upgrade_msg]
puts "EGO1_UPGRADE_RC=$rc MSG=$upgrade_msg"

set core_ip [lindex [get_ips *CORTEXM3_AXI*] 0]
puts "EGO1_CORE_IP=$core_ip LOCKED=[get_property IS_LOCKED $core_ip]"
set_property CONFIG.ITCM_INIT_RAM  true    $core_ip
set_property CONFIG.ITCM_INIT_FILE $itcm_hex $core_ip
puts "EGO1_ITCM_INIT_RAM=[get_property CONFIG.ITCM_INIT_RAM $core_ip]"
puts "EGO1_ITCM_INIT_FILE=[get_property CONFIG.ITCM_INIT_FILE $core_ip]"

# The Cortex-M3 IP is a nested BD IP. Regenerating the parent block design
# updates its outputs and every nested IP in the supported order.
set bd_obj [get_files -quiet $bd]
if {[llength $bd_obj] == 0} {
    error "Block design not found in project: $bd"
}
# Keep synthesis in the parent run. The old per-IP OOC run set was stale and
# the Arm IP revision on this machine no longer has matching prebuilt DCPs.
set_property SYNTH_CHECKPOINT_MODE None $bd_obj
generate_target all $bd_obj
export_ip_user_files -of_objects $bd_obj -no_script -sync -force -quiet
update_compile_order -fileset sources_1

puts "EGO1_RETARGET_DONE part=[get_property part [current_project]]"
close_project
quit
