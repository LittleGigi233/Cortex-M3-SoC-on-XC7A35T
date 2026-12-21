# Program the EGO1 XC7A35T with the finalized Cortex-M3 bitstream over JTAG.
# Run from an OS shell (not the Vivado Tcl console):
#   vivado -mode batch -nojournal -log build_logs\program.log -source scripts\ego1_program.tcl
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set bitfile    [file join $root_dir "flash" "EGO1_CortexM3_Bootloader_Flow8_40MHz.bit"]
if {![file exists $bitfile]} {
    error "Bitstream not found: $bitfile"
}

open_hw
connect_hw_server -url localhost:3121
set programmed_device ""
foreach target [get_hw_targets] {
    puts "EGO1_HW_TARGET=$target"
    if {[catch {open_hw_target $target} open_msg]} {
        puts "EGO1_OPEN_TARGET_FAILED=$open_msg"
        continue
    }
    set devices [get_hw_devices -quiet xc7a35t*]
    puts "EGO1_XC7A35T_DEVICES=$devices"
    if {[llength $devices] > 0} {
        set dev [lindex $devices 0]
        current_hw_device $dev
        refresh_hw_device -update_hw_probes false $dev
        puts "EGO1_DEVICE_PART=[get_property PART $dev]"
        set_property PROGRAM.FILE $bitfile $dev
        program_hw_devices $dev
        refresh_hw_device -update_hw_probes false $dev
        puts "EGO1_PROGRAM_COMPLETE device=$dev file=$bitfile"
        set programmed_device $dev
        break
    }
    close_hw_target
}
if {$programmed_device eq ""} {
    puts "EGO1_PROGRAM_NOT_DONE: no XC7A35T detected. Check EGO1 power and the USB-JTAG cable/port."
    disconnect_hw_server
    close_hw
    exit 1
}
disconnect_hw_server
close_hw
quit
