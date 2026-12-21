# Portable helper: unlock ITCM IP, configure ITCM init, add the testbench,
# and run XSim behavioral simulation.
#
# Put this file together with tb_top_hdl.sv and itcm_init.hex in the <project>/sim folder.
# Run from an OS shell (NOT the Vivado Tcl console), at the project root:
#   vivado -mode batch -notrace -source sim/setup_and_run_sim.tcl
# Windows:
#   & "C:\Xilinx\Vivado\2018.3\bin\vivado.bat" -mode batch -notrace -source sim/setup_and_run_sim.tcl
# Optional: set CM3_SKIP_SIM=1 to only configure and skip simulation.

set sim_dir [file dirname [file normalize [info script]]]

proc find_project_root {start} {
  set candidates [list $start]
  set parent [file dirname $start]
  lappend candidates $parent
  foreach base [list $start $parent] {
    foreach child [glob -nocomplain -directory $base *] {
      if {[file isdirectory $child]} {
        lappend candidates $child
      }
    }
  }
  foreach d $candidates {
    if {[file exists [file join $d "vivado_prj" "vivado_prj.xpr"]] &&
        [file exists [file join $d "bd" "cm3_core" "cm3_core.bd"]]} {
      return $d
    }
  }
  return ""
}

set root [find_project_root $sim_dir]
if {$root eq ""} {
  error "Cannot locate project root from sim folder: $sim_dir
Expected to find a folder containing both vivado_prj/vivado_prj.xpr and bd/cm3_core/cm3_core.bd.
Check that sim/ is next to vivado_prj/ and bd/ (same level), or one level above them."
}

set xpr [file join $root "vivado_prj" "vivado_prj.xpr"]
set hex [file join $sim_dir "itcm_init.hex"]
set tb  [file join $sim_dir "tb_top_hdl.sv"]
set bd  [file join $root "bd" "cm3_core" "cm3_core.bd"]

puts "SIM_DIR      = $sim_dir"
puts "PROJECT_ROOT = $root"

foreach p [list $xpr $hex $tb $bd] {
  if {![file exists $p]} {
    error "Missing file: $p"
  }
}

set hex [string map {\\ /} [file normalize $hex]]
set tb  [string map {\\ /} [file normalize $tb]]

open_project $xpr

# ---------------------------------------------------------------------------
# Locate the CORTEXM3_AXI IP.
# A locked IP exposes all its CONFIG.* properties as read-only, so we must
# clear the locked state via upgrade_ip / reset_ip BEFORE setting ITCM params.
# ---------------------------------------------------------------------------
set ips [get_ips *CORTEXM3_AXI*]
if {[llength $ips] == 0} {
  error "CORTEXM3_AXI IP not found in project"
}

puts "===== IP STATUS BEFORE ====="
report_ip_status
set ip [lindex $ips 0]
puts "IP_NAME   = [get_property NAME $ip]"
puts "IS_LOCKED = [get_property IS_LOCKED $ip]"

# Standard fix for locked / out-of-date IPs.
puts "Running upgrade_ip ..."
if {[catch {upgrade_ip [get_ips *] -quiet} msg]} {
  puts "NOTE: upgrade_ip reported: $msg"
}

# Object handles may change after upgrade -- re-fetch.
set ips [get_ips *CORTEXM3_AXI*]
set ip  [lindex $ips 0]

# Fallback: reset the IP if still locked.
if {[get_property IS_LOCKED $ip]} {
  puts "Still locked after upgrade -- running reset_ip ..."
  if {[catch {reset_ip $ip} msg]} {
    puts "NOTE: reset_ip reported: $msg"
  }
  set ips [get_ips *CORTEXM3_AXI*]
  set ip  [lindex $ips 0]
}
puts "IS_LOCKED AFTER = [get_property IS_LOCKED $ip]"

# Diagnostic: show the real ITCM/INIT parameter names and values.
puts "===== ITCM/INIT PROPERTIES ====="
foreach p [list_property $ip] {
  if {[string match -nocase "*ITCM*" $p] || [string match -nocase "*INIT*" $p]} {
    puts "$p = [get_property $p $ip]"
  }
}

# Configure ITCM initialization.
set_property CONFIG.ITCM_INIT_RAM  {true} $ip
set_property CONFIG.ITCM_INIT_FILE $hex   $ip
puts "ITCM_INIT_RAM  = [get_property CONFIG.ITCM_INIT_RAM $ip]"
puts "ITCM_INIT_FILE = [get_property CONFIG.ITCM_INIT_FILE $ip]"

# Regenerate this IP's output products so the new ITCM image is picked up.
generate_target all $ip

# ---------------------------------------------------------------------------
# Regenerate the block design and export IP user files.
# ---------------------------------------------------------------------------
set bd_obj [get_files $bd]
if {[llength $bd_obj] == 0} {
  error "Block design not found in project: $bd"
}
generate_target all $bd_obj
export_ip_user_files -of_objects $bd_obj -no_script -sync -force -quiet

# ---------------------------------------------------------------------------
# Add the testbench to sim_1.
# ---------------------------------------------------------------------------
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

set_property top     tb_top_hdl      [get_filesets sim_1]
set_property top_lib xil_defaultlib  [get_filesets sim_1]
update_compile_order -fileset sim_1
puts "SIM_TOP = [get_property top [get_filesets sim_1]]"

# ---------------------------------------------------------------------------
# Optional: configure only, skip simulation.
# ---------------------------------------------------------------------------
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
