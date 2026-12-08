
# T-1: Zynq FIR Accelerator with a Vitis Driver

## Authors
- Krishna Kukreja 
- Priyanshu Gonnade

## Summary
This project implements a 16-tap Q1.15 fixed-point FIR filter accelerator in the programmable logic of a Zynq-7000 SoC (`pynq-z2` / `xc7z020clg400-1`), controlled by the ARM Cortex-A9 processor over an AXI4-Lite register interface with 256-sample on-chip input and output buffers. We verify bit-exactness against C and Python golden models across 1,000 random blocks and report both compute-only speed-up and end-to-end speed-up including AXI4-Lite register data movement.

## Requirements and Tool Versions
- **Hardware:** TUL PYNQ-Z2 (`xc7z020clg400-1`)
- **FPGA / Embedded Tools:** AMD Vivado 2020.2 and AMD Vitis 2020.2
- **Host Tools:** Python 3 (`numpy`, `matplotlib`), `gcc`

## Reproduce Results
```bash
vivado -mode batch -source scripts/rebuild.tcl