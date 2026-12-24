# SPDX-License-Identifier: Apache-2.0
#
# T-1 Zynq FIR Accelerator - Week 3 Timing Constraints
#
# Target PL clock: 100 MHz (10.000 ns period)
#
# The FIR accelerator clock is driven by the Zynq PS FCLK_CLK0.
# Vivado automatically derives clk_fpga_0 from the Processing System
# block-design constraints.
#
# Verified post-implementation clock:
#   Clock  : clk_fpga_0
#   Period : 10.000 ns
#   Source : processing_system7_0/FCLK_CLK0
#
# No additional top-level PL I/O timing constraints are required for the
# FIR AXI4-Lite peripheral because its interface is internal to the
# Zynq PS/PL block design.
#
# Timing signoff is performed using:
#
#   report_timing_summary -delay_type min_max -report_unconstrained
#   check_timing
#
# Week-3 post-route verification confirms:
#   Setup WNS > 0
#   Hold WHS  > 0
#   No unconstrained internal endpoints
#
# NOTE:
# Do not add a second create_clock constraint here.
# clk_fpga_0 is generated/derived by the Zynq Processing System IP.
