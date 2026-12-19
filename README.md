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
## Week 0 — Toolchain & Zynq Bring-up

Before starting the FIR accelerator, we completed a basic Zynq-7000 hardware/software bring-up to verify the Vivado and Vitis development flow.

### Vivado Hardware Design

A Zynq-7000 Processing System was connected to an AXI GPIO peripheral through AXI SmartConnect. An AXI Verification IP (AXI VIP) master was also connected for PL-side verification without requiring a physical ZC702 board.

The AXI GPIO register space was mapped at `0x4120_0000`.

![Week 0 Zynq AXI GPIO Block Design](docs/images/block%20diagram%20_verification.png)

The design was validated, synthesized, implemented, and the bitstream was generated successfully.

### Vitis / Software Check

A standalone bare-metal application was built for `ps7_cortexa9_0` and executed using Zynq QEMU to verify Cortex-A9 software execution and UART output.

The application produced:

```text
Hello World
ZC702 AXI GPIO Reg0 = 0x00000000
Successfully ran Hello World application
```

![Week 0 Vitis QEMU Result](docs/images/register_verification.jpeg)

### AXI GPIO Verification

The PL-side AXI GPIO interface was independently verified using AXI Verification IP in Vivado simulation.

The AXI VIP master performed a read from `0x4120_0000` and returned:

```text
AXI GPIO Reg0 = 0x00000000
AXI Response  = XIL_AXI_RESP_OKAY
```

![Week 0 AXI VIP Simulation](docs/images/register_verification_simulation.png)

The `XIL_AXI_RESP_OKAY` response confirms that the AXI transaction completed successfully, with `0x00000000` observed from the GPIO register in simulation.
## Licence
- **Code, RTL, scripts, and testbenches:** Apache License 2.0 (see `LICENSE`; every source file includes `SPDX-License-Identifier: Apache-2.0`).
- **Report, specification, and figures:** Creative Commons Attribution 4.0 International (CC BY 4.0).

## Demo
- Live demonstration on ZC702 (or recording link to be added prior to submission).


## AI Use Statement

AI tools were used as an assistant for understanding technical concepts, debugging tool-flow issues, and discussing possible implementation approaches. AI-generated suggestions are not treated as authoritative project results. Code, specifications, test vectors, register-map decisions, and reported results are reviewed and verified by the team against the project requirements, tool outputs, simulations, and relevant documentation before submission.
