# T-1: Zynq FIR Accelerator with a Vitis Driver

## Authors
- Krishna Kukreja 
- Priyanshu Gonnade

## Summary
This project implements a 16-tap Q1.15 fixed-point FIR filter accelerator in the programmable logic of a Zynq-7000 SoC (`zc7z020clg484-1` on the Xilinx ZC702 board), controlled by the ARM Cortex-A9 processor over an AXI4-Lite register interface with 256-sample on-chip input and output buffers. We verify bit-exactness against C and Python golden models across 1,000 random blocks and report both compute-only speed-up and end-to-end speed-up including AXI4-Lite register data movement.

## Requirements and Tool Versions
- **Hardware:** Xilinx Zynq-7000 ZC702 Evaluation Board (`zc7z020clg484-1`)
- **FPGA / Embedded Tools:** AMD Vivado 2020.2 and AMD Vitis 2020.2
- **Host Tools:** Python 3 (`numpy`, `matplotlib`), `gcc`

## Reproduce Results
    python scripts/fir_golden.py
    vivado -mode batch -source scripts/rebuild.tcl

## Acceptance Criteria Results
| Metric | Target | Measured Result | Status |
| :--- | :--- | :--- | :--- |
| Simulation suite | All 5 vector sets pass (incl. 3+ corner cases) | Pending RTL & xsim | Week 2 |
| Register map | RTL, driver, and doc agree on all offsets/resets | Frozen in `docs/register_map.md` | Done (Week 1) |
| Correctness on board | 1000 / 1000 random blocks bit-exact | Pending board run | Week 3–4 |
| Timing (100 MHz) | Post-impl setup and hold WNS >= 0 ns | Pending synthesis | Week 2–3 |
| Driver API | Unmodified C driver runs in sim and on board | Pending driver | Week 2 |
| Speed-up measurement | 100 repeats; compute speed-up >= 3x | Pending board run | Week 4 |
| Speed-up explanation | Honest end-to-end speed-up + AXI transaction count | Pending board run | Week 4 |
| Resources and power | LUTs, FFs, BRAM, DSPs, and power reported | Pending synthesis | Week 3 |
| Reproducibility | Clean clone rebuilds platform via Tcl script | Pending Tcl script | Week 3 |

## Repository Map
- `docs/` — Frozen AXI4-Lite register map specification, kernel definition, and initial FIR sketch
- `rtl/` — Synthesizable Verilog RTL for the 16-tap FIR engine and AXI4-Lite slave
- `tb/` — Self-checking Verilog testbenches
- `vectors/` — Deterministic, corner-case, and random Q1.15 test vectors
- `sw/` — C golden reference, bare-metal Vitis driver, and timing harness
- `scripts/` — Python golden model, vector generator, plotter, and Vivado Tcl rebuild script
- `results/` — Day-0 logs, simulation logs, Vivado reports, timing CSVs, and plots
- `report/` — Final project report PDF (3 pages or fewer)

## Licence
- **Code, RTL, scripts, and testbenches:** Apache License 2.0 (see `LICENSE`; every source file includes `SPDX-License-Identifier: Apache-2.0`).
- **Report, specification, and figures:** Creative Commons Attribution 4.0 International (CC BY 4.0).

## Demo
- Live demonstration on ZC702 (or recording link to be added prior to submission).


## AI Use Statement

AI tools were used as an assistant for understanding technical concepts, debugging tool-flow issues, and discussing possible implementation approaches. AI-generated suggestions are not treated as authoritative project results. Code, specifications, test vectors, register-map decisions, and reported results are reviewed and verified by the team against the project requirements, tool outputs, simulations, and relevant documentation before submission.
