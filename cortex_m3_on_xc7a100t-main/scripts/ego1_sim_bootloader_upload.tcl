# RTL test: host sends a small demo application through UART to the bootloader,
# bootloader validates CRC, writes ITCM and jumps into the uploaded program.
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set xpr        [file join $root_dir "vivado_prj" "vivado_prj.xpr"]
set tb         [file join $root_dir "sim" "tb_bootloader_upload.sv"]

open_project $xpr
set fs [get_filesets sim_1]
set tb_obj [get_files -of_objects $fs -quiet $tb]
if {[llength $tb_obj] == 0} {
    add_files -fileset sim_1 -norecurse $tb
    set tb_obj [get_files -of_objects $fs -quiet $tb]
}
set_property file_type SystemVerilog $tb_obj
set_property top tb_bootloader_upload $fs
set_property top_lib xil_defaultlib $fs
set_property verilog_define {} $fs
update_compile_order -fileset sim_1
set_property -name {xsim.simulate.runtime} -value {all} -objects $fs
launch_simulation -simset sim_1 -mode behavioral
close_sim
close_project
puts "EGO1_UPLOAD_SIM_FINISHED"
quit
