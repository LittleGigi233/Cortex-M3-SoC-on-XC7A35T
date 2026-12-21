# Synthesize, implement, and generate the EGO1 Cortex-M3 bitstream.
# Usage:
#   vivado -mode batch -nojournal -log build_logs/build.log -source scripts/ego1_build.tcl

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set bitfile    [file join $root_dir "vivado_prj" "vivado_prj.runs" "impl_1" "top_hdl.bit"]

open_project $xpr
set run_rc [catch {
    reset_run synth_1
    reset_run impl_1
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
} run_msg]
puts "EGO1_BUILD_RC=$run_rc MSG=$run_msg"

puts "EGO1_SYNTH_STATUS=[get_property STATUS [get_runs synth_1]]"
puts "EGO1_IMPL_STATUS=[get_property STATUS [get_runs impl_1]]"
set synth_ok [string match "*Complete!*" [get_property STATUS [get_runs synth_1]]]
set impl_ok  [string match "*Complete!*" [get_property STATUS [get_runs impl_1]]]
if {[file exists $bitfile] && $synth_ok && $impl_ok} {
    puts "EGO1_BITSTREAM=$bitfile"
} else {
    puts "EGO1_BITSTREAM_MISSING=$bitfile"
    set run_rc 1
}
close_project
if {$run_rc != 0} {
    exit 1
}
quit
