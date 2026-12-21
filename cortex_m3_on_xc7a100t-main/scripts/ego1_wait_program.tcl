# Wait for the EGO1 FPGA to become visible after the user turns on main power,
# then program it automatically. Uses the fresh hw_server at localhost:3122.
# Run: vivado -mode batch -nojournal -log build_logs\wait_program.log -source scripts\ego1_wait_program.tcl
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set bitfile    [file join $root_dir "flash" "EGO1_CortexM3_Bootloader_Flow8_40MHz.bit"]
set server_url "localhost:3122"

open_hw
connect_hw_server -url $server_url
set targets [get_hw_targets -quiet]
if {[llength $targets] == 0} {
    error "No FTDI target found on $server_url"
}
set target [lindex $targets 0]
puts "EGO1_WAIT_TARGET=$target"
set programmed 0

# Five minutes of grace after this message is sent: check twice per second.
for {set attempt 0} {$attempt < 600} {incr attempt} {
    if {![catch {refresh_hw_server} refresh_msg] && ![catch {open_hw_target $target} open_msg]} {
        refresh_hw_target -quiet $target
        set devices [get_hw_devices -quiet]
        if {[llength $devices] > 0} {
            puts "EGO1_DETECTED=[join $devices ,]"
            foreach dev $devices {
                set part [get_property PART $dev]
                puts "EGO1_DETECTED_PART=$part DEVICE=$dev"
                if {[string match "xc7a35t*" $part]} {
                    current_hw_device $dev
                    set_property PROGRAM.FILE $bitfile $dev
                    program_hw_devices $dev
                    refresh_hw_device -update_hw_probes false $dev
                    puts "EGO1_PROGRAM_COMPLETE device=$dev part=$part file=$bitfile"
                    set programmed 1
                    break
                }
            }
            if {$programmed} break
        }
        catch {close_hw_target}
    }
    if {$attempt > 0 && ($attempt % 10) == 0} {
        puts "EGO1_WAITING attempt=$attempt"
    }
    after 500
}

if {$programmed} {
    catch {close_hw_target}
    disconnect_hw_server
    close_hw
    puts "EGO1_WAIT_PROGRAM_SUCCESS"
    quit
} else {
    puts "EGO1_WAIT_TIMEOUT: XC7A35T not detected. Check that the power switch is moved to ON and D18/D24 light."
    disconnect_hw_server
    close_hw
    exit 1
}
