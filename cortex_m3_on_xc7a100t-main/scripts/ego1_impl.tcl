# Re-run implementation and bitstream generation from the completed synthesized
# checkpoint. Useful after pin/placement-only constraint corrections.
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set bitfile    [file join $root_dir "vivado_prj" "vivado_prj.runs" "impl_1" "top_hdl.bit"]

open_project $xpr
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
puts "EGO1_SYNTH_STATUS=[get_property STATUS [get_runs synth_1]]"
puts "EGO1_IMPL_STATUS=[get_property STATUS [get_runs impl_1]]"
if {[file exists $bitfile]} {
    puts "EGO1_BITSTREAM=$bitfile"
    close_project
    quit
} else {
    puts "EGO1_BITSTREAM_MISSING=$bitfile"
    close_project
    exit 1
}
