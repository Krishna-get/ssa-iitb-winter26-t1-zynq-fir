# SPDX-License-Identifier: Apache-2.0
"""Generate Week 4 summary CSV and plots from Vivado reports and xsim cycle counts."""

import csv
import os
import matplotlib.pyplot as plt
import numpy as np

os.makedirs("results", exist_ok=True)

# 1. Exact Post-Implementation Hardware Metrics (XC7Z020 / ZC702 @ 100 MHz)
UTILIZATION = [
    ("Slice LUTs",      1197,   53200,  2.25),
    ("Slice Registers", 1519,  106400,  1.43),
    ("Block RAM Tile",   1.5,     140,  1.07),
    ("DSP48E1 Slices",    16,     220,  7.27),
]

# 2. Cycle & Latency Model (N = 256 samples, 16 taps = 4,096 MACs)
# HW Compute: exact from Vivado xsim & driver sim (258 PL cycles @ 100 MHz)
PL_FREQ_MHZ = 100.0
PS_FREQ_MHZ = 667.0
HW_COMPUTE_CYCLES = 258
HW_COMPUTE_US = HW_COMPUTE_CYCLES / PL_FREQ_MHZ  # 2.58 us

# Analytical SW Reference on Cortex-A9 (caches enabled, -O2): ~3 cycles/MAC
SW_EST_CYCLES = 4096 * 3  # 12,288 CPU cycles
SW_EST_US = SW_EST_CYCLES / PS_FREQ_MHZ  # ~18.42 us

# AXI4-Lite End-to-End Overhead: 256 DIN writes + 256 DOUT reads + 2 CTRL/STATUS = 514 txns
# Single-beat non-bursting AXI4-Lite across PS-PL bridge (~15 PL cycles / txn)
AXI_TXNS = 256 + 256 + 2
AXI_CYCLES_PER_TXN = 15
HW_E2E_CYCLES = HW_COMPUTE_CYCLES + (AXI_TXNS * AXI_CYCLES_PER_TXN)
HW_E2E_US = HW_E2E_CYCLES / PL_FREQ_MHZ  # ~79.68 us

SPEEDUP_COMPUTE = SW_EST_US / HW_COMPUTE_US
SPEEDUP_E2E = SW_EST_US / HW_E2E_US

# Write results/results_table.csv
csv_path = "results/results_table.csv"
with open(csv_path, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["Metric", "Value", "Units", "Notes"])
    w.writerow(["PL Clock Frequency", "100.0", "MHz", "Post-route STA"])
    w.writerow(["Setup WNS", "+2.918", "ns", "0 failing endpoints"])
    w.writerow(["Hold WHS", "+0.045", "ns", "0 failing endpoints"])
    w.writerow(["Total On-Chip Power", "1.711", "W", "Vivado estimate (Medium confidence)"])
    for name, used, avail, pct in UTILIZATION:
        w.writerow([name, f"{used} / {avail}", "%", f"{pct:.2f}%"])
    w.writerow(["HW Compute (xsim)", HW_COMPUTE_CYCLES, "PL cycles", f"{HW_COMPUTE_US:.2f} us @ 100 MHz"])
    w.writerow(["SW Reference (Analytical)", SW_EST_CYCLES, "CPU cycles", f"{SW_EST_US:.2f} us @ 667 MHz (est. 3 cyc/MAC)"])
    w.writerow(["HW End-to-End (Analytical)", HW_E2E_CYCLES, "PL cycles", f"{HW_E2E_US:.2f} us ({AXI_TXNS} AXI-Lite txns)"])
    w.writerow(["Compute-Only Speed-up", f"{SPEEDUP_COMPUTE:.2f}x", "ratio", "SW_est / HW_compute"])
    w.writerow(["End-to-End Speed-up", f"{SPEEDUP_E2E:.2f}x", "ratio", "SW_est / HW_e2e (AXI-Lite bound)"])

print(f"Wrote {csv_path}")

# Plot 1: FPGA Resource Utilization
fig, ax = plt.subplots(figsize=(6.5, 3.6))
names = [u[0] for u in UTILIZATION]
pcts = [u[3] for u in UTILIZATION]
bars = ax.barh(names, pcts, color=["#2b5c8f", "#3f7cac", "#5b9bd5", "#d95f02"])
ax.set_xlabel("XC7Z020 Utilization (%)")
ax.set_title("Post-Implementation Resource Utilization (100 MHz)")
ax.set_xlim(0, 10)
ax.grid(axis="x", linestyle="--", alpha=0.5)
for bar, (name, used, avail, pct) in zip(bars, UTILIZATION):
    ax.text(bar.get_width() + 0.15, bar.get_y() + bar.get_height() / 2,
            f"{pct:.2f}% ({used}/{avail})", va="center", fontsize=9)
plt.tight_layout()
plt.savefig("results/week4_utilization.png", dpi=300)
plt.close()

# Plot 2: Latency Breakdown (Compute vs. End-to-End)
fig, ax = plt.subplots(figsize=(6.5, 3.6))
labels = ["HW Compute\n(xsim exact)", "SW Reference\n(Cortex-A9 est.)", "HW End-to-End\n(514 AXI-Lite txns)"]
times = [HW_COMPUTE_US, SW_EST_US, HW_E2E_US]
colors = ["#2ca02c", "#1f77b4", "#d62728"]
bars = ax.bar(labels, times, color=colors, width=0.52)
ax.set_ylabel("Latency per 256-Sample Block (µs)")
ax.set_title("16-Tap FIR Latency: Compute-Only vs. AXI4-Lite End-to-End")
ax.grid(axis="y", linestyle="--", alpha=0.5)
for bar, t in zip(bars, times):
    ax.text(bar.get_x() + bar.get_width() / 2, bar.get_height() + 1.5,
            f"{t:.2f} µs", ha="center", va="bottom", fontsize=9, fontweight="bold")
ax.set_ylim(0, max(times) * 1.18)
plt.tight_layout()
plt.savefig("results/week4_cycle_breakdown.png", dpi=300)
plt.close()

print("Generated results/week4_utilization.png and results/week4_cycle_breakdown.png")