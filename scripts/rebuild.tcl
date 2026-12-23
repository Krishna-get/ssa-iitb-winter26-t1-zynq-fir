# SPDX-License-Identifier: Apache-2.0
#
# T-1 Zynq FIR Accelerator
# Clean Vivado hardware rebuild script
#
# Rebuilds the Week-3 pipelined FIR + Zynq system from repository RTL.
#
# Expected repository layout:
#   scripts/rebuild.tcl
#   rtl/week3/fir_accel.v
#   rtl/week3/fir_accel_slave_lite_v1_0_S00_AXI.v
#
# Output:
#   build/vivado/
#   results/rebuild/
#
# Target:
#   xc7z020clg484-1
#   100 MHz PL clock
#   FIR AXI base = 0x43C00000
#   FIR range    = 4 KB

puts ""
puts "============================================================"
puts " T-1 ZYNQ FIR ACCELERATOR - CLEAN REBUILD"
puts "============================================================"

# ------------------------------------------------------------
# Paths
# ------------------------------------------------------------

set script_dir [file normalize [file dirname [info script]]]
set repo_root  [file normalize [file join $script_dir ".."]]

set rtl_dir    [file join $repo_root "rtl" "week3"]
set build_dir  [file join $repo_root "build" "vivado"]
set report_dir [file join $repo_root "results" "rebuild"]
set ip_dir     [file join $build_dir "ip_repo" "fir_accel_week3"]

set fir_top    [file join $rtl_dir "fir_accel.v"]
set fir_slave  [file join $rtl_dir "fir_accel_slave_lite_v1_0_S00_AXI.v"]

puts "Repository root : $repo_root"
puts "RTL directory   : $rtl_dir"
puts "Build directory : $build_dir"
puts "Report directory: $report_dir"

# ------------------------------------------------------------
# Check source files
# ------------------------------------------------------------

if {![file exists $fir_top]} {
    error "Missing RTL file: $fir_top"
}

if {![file exists $fir_slave]} {
    error "Missing RTL file: $fir_slave"
}

puts ""
puts "RTL source files found."

# ------------------------------------------------------------
# Clean previous rebuild
# ------------------------------------------------------------

if {[file exists $build_dir]} {
    puts "Removing previous rebuild directory..."
    file delete -force $build_dir
}

file mkdir $build_dir
file mkdir $report_dir
file mkdir $ip_dir

# ------------------------------------------------------------
# Create Vivado project
# ------------------------------------------------------------

puts ""
puts "STEP 1: Creating Vivado project..."

create_project t1_week3_rebuild $build_dir \
    -part xc7z020clg484-1 \
    -force

# ------------------------------------------------------------
# Add Week-3 RTL
# ------------------------------------------------------------

puts ""
puts "STEP 2: Adding Week-3 FIR RTL..."

add_files -norecurse [list \
    $fir_top \
    $fir_slave \
]

set_property top fir_accel [current_fileset]
update_compile_order -fileset sources_1

# ------------------------------------------------------------
# Package FIR accelerator as custom IP
# ------------------------------------------------------------

puts ""
puts "STEP 3: Packaging FIR accelerator IP..."

ipx::package_project \
    -root_dir $ip_dir \
    -vendor xilinx.com \
    -library user \
    -taxonomy /UserIP \
    -import_files \
    -set_current true

set_property name fir_accel [ipx::current_core]
set_property display_name {FIR Accelerator Week3 Pipelined} [ipx::current_core]
set_property description {16-tap Q1.15 pipelined FIR accelerator with AXI4-Lite interface} [ipx::current_core]
set_property core_revision 1 [ipx::current_core]

ipx::create_xgui_files [ipx::current_core]
ipx::update_checksums [ipx::current_core]
ipx::check_integrity [ipx::current_core]
ipx::save_core [ipx::current_core]

set_property ip_repo_paths $ip_dir [current_project]
update_ip_catalog

# ------------------------------------------------------------
# Create block design
# ------------------------------------------------------------

puts ""
puts "STEP 4: Creating Zynq block design..."

create_bd_design "design_1"

create_bd_cell \
    -type ip \
    -vlnv xilinx.com:ip:processing_system7:5.5 \
    processing_system7_0

apply_bd_automation \
    -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" Master "Disable" Slave "Disable"} \
    [get_bd_cells processing_system7_0]

# Set PL clock to 100 MHz
set_property CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
    [get_bd_cells processing_system7_0]

# Add FIR accelerator
create_bd_cell \
    -type ip \
    -vlnv xilinx.com:user:fir_accel:1.0 \
    fir_accel_0

# ------------------------------------------------------------
# Connect AXI
# ------------------------------------------------------------

puts ""
puts "STEP 5: Connecting Zynq PS to FIR accelerator..."

apply_bd_automation \
    -rule xilinx.com:bd_rule:axi4 \
    -config {
        Clk_master {Auto}
        Clk_slave {Auto}
        Clk_xbar {Auto}
        Master {/processing_system7_0/M_AXI_GP0}
        Slave {/fir_accel_0/s00_axi}
        ddr_seg {Auto}
        intc_ip {New AXI SmartConnect}
        master_apm {0}
    } \
    [get_bd_intf_pins fir_accel_0/s00_axi]

# SmartConnect only needs one master interface.
if {[llength [get_bd_cells -quiet axi_smc]] > 0} {
    set_property CONFIG.NUM_MI {1} [get_bd_cells axi_smc]
}

# ------------------------------------------------------------
# AXI address
# ------------------------------------------------------------

puts ""
puts "STEP 6: Setting FIR AXI address..."

set fir_seg [get_bd_addr_segs \
    processing_system7_0/Data/SEG_fir_accel_0_reg0]

set_property offset 0x43C00000 $fir_seg
set_property range  0x00001000 $fir_seg

validate_bd_design
save_bd_design

puts ""
puts "FIR Base Address = [get_property OFFSET $fir_seg]"
puts "FIR Range        = [get_property RANGE $fir_seg]"
puts "PL Clock         = [get_property CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ [get_bd_cells processing_system7_0]] MHz"

# ------------------------------------------------------------
# Generate wrapper
# ------------------------------------------------------------

puts ""
puts "STEP 7: Generating HDL wrapper..."

set bd_file [get_files design_1.bd]

generate_target all $bd_file

set wrapper_file [make_wrapper \
    -files $bd_file \
    -top]

add_files -norecurse $wrapper_file

set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1

# ------------------------------------------------------------
# Synthesis
# ------------------------------------------------------------

puts ""
puts "============================================================"
puts " STEP 8: SYNTHESIS"
puts "============================================================"

launch_runs synth_1 -jobs 4
wait_on_run synth_1

set synth_status [get_property STATUS [get_runs synth_1]]

puts "Synthesis status: $synth_status"

if {![string match "*Complete*" $synth_status]} {
    error "Synthesis failed: $synth_status"
}

# ------------------------------------------------------------
# Implementation
# ------------------------------------------------------------

puts ""
puts "============================================================"
puts " STEP 9: IMPLEMENTATION"
puts "============================================================"

launch_runs impl_1 -jobs 4
wait_on_run impl_1

set impl_status [get_property STATUS [get_runs impl_1]]

puts "Implementation status: $impl_status"

if {![string match "*Complete*" $impl_status]} {
    error "Implementation failed: $impl_status"
}

# ------------------------------------------------------------
# Open routed design
# ------------------------------------------------------------

open_run impl_1

# ------------------------------------------------------------
# Generate final reports
# ------------------------------------------------------------

puts ""
puts "STEP 10: Generating implementation reports..."

report_utilization \
    -file [file join $report_dir "week3_rebuild_utilization.rpt"]

report_timing_summary \
    -delay_type min_max \
    -report_unconstrained \
    -check_timing_verbose \
    -max_paths 10 \
    -file [file join $report_dir "week3_rebuild_timing_summary.rpt"]

report_power \
    -file [file join $report_dir "week3_rebuild_power.rpt"]

report_route_status \
    -file [file join $report_dir "week3_rebuild_route_status.rpt"]

# ------------------------------------------------------------
# Final verification
# ------------------------------------------------------------

puts ""
puts "============================================================"
puts " FINAL REBUILD VERIFICATION"
puts "============================================================"

puts "Top design            : [get_property TOP [current_fileset]]"
puts "Synthesis status      : $synth_status"
puts "Implementation status : $impl_status"

set setup_paths [get_timing_paths -delay_type max -max_paths 1]
set hold_paths  [get_timing_paths -delay_type min -max_paths 1]

if {[llength $setup_paths] > 0} {
    set WNS [get_property SLACK [lindex $setup_paths 0]]
} else {
    set WNS "N/A"
}

if {[llength $hold_paths] > 0} {
    set WHS [get_property SLACK [lindex $hold_paths 0]]
} else {
    set WHS "N/A"
}

set dsp_count \
    [llength [get_cells -hier -filter {REF_NAME == DSP48E1}]]

set bram18_count \
    [llength [get_cells -hier -filter {REF_NAME == RAMB18E1}]]

puts "Setup WNS             : $WNS ns"
puts "Hold WHS              : $WHS ns"
puts "DSP48E1 count         : $dsp_count"
puts "RAMB18E1 count        : $bram18_count"

puts ""
puts "Reports:"
puts "  [file join $report_dir week3_rebuild_utilization.rpt]"
puts "  [file join $report_dir week3_rebuild_timing_summary.rpt]"
puts "  [file join $report_dir week3_rebuild_power.rpt]"
puts "  [file join $report_dir week3_rebuild_route_status.rpt]"

puts ""
puts "============================================================"

if {$WNS ne "N/A" && $WHS ne "N/A" && $WNS >= 0 && $WHS >= 0} {
    puts " CLEAN REBUILD RESULT: PASS"
    puts " Timing constraints met."
} else {
    puts " CLEAN REBUILD RESULT: FAIL"
    error "Timing constraints were not met."
}

puts "============================================================"
puts ""

close_project
exit