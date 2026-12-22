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

## Week 1 — FIR Specification & AXI4-Lite Register Interface

Week 1 establishes the FIR accelerator specification and verifies the AXI4-Lite register interface before implementation of the FIR datapath.

### FIR Accelerator Interface

A custom AXI4-Lite FIR accelerator peripheral was created and packaged in Vivado.

- **AXI data width:** 32 bits
- **AXI address width:** 12 bits
- **Address aperture:** 4 KB
- **Base address:** `0x43C0_0000`
- **High address:** `0x43C0_0FFF`

The Zynq Processing System and AXI Verification IP access the FIR accelerator through AXI SmartConnect.

![Week 1 FIR Accelerator Block Design](docs/images/week1/week1_block_design.png)

### AXI4-Lite Register Map

The corrected and verified register map is:

| Offset | Register | Access |
| :--- | :--- | :--- |
| `0x000` | `CTRL` | RW |
| `0x004` | `LEN` | RW |
| `0x008` | `STATUS` | RO |
| `0x00C` | `ID_VER` | RO |
| `0x010–0x04C` | `COEFF[0..15]` | RW |
| `0x400–0x7FC` | `DIN[0..255]` | RW |
| `0x800–0xBFC` | `DOUT[0..255]` | RO |

The complete peripheral occupies a 4 KB address aperture beginning at `0x43C0_0000`.

![Week 1 AXI Address Map](docs/images/week1/week1_address_map.png)

### AXI VIP Verification

The register interface was verified using AXI Verification IP configured as an AXI4-Lite master.

The final simulation produced:

```text
ID_VER      = 0x54310100
PASS: ID_VER

LEN         = 0x00000080
PASS: LEN

COEFF[0]    = 0x00001234
PASS: COEFF[0] @ 0x010

COEFF[15]   = 0x00005678
PASS: COEFF[15] @ 0x04C

DIN[0]      = 0x00001111
PASS: DIN[0]

DOUT[0]     = 0x00000000
PASS: DOUT[0] reset value
```

This verifies the complete 12-bit AXI address path and confirms that the coefficient region is correctly mapped from `0x010` through `0x04C`.

![Week 1 AXI VIP Register Verification](docs/images/week1/week1_register_map_verification.png)

### Week 1 RTL

The verified Week-1 RTL and AXI VIP testbench are stored in `rtl/week1/`:

- `fir_accel.v`
- `fir_accel_slave_lite_v1_0_S00_AXI.v`
- `week1_fir_axi_tb.sv`

Week 1 therefore establishes the FIR specification, corrected AXI4-Lite register map, packaged custom peripheral, 4 KB address space, and simulation-verified register access.

The FIR computation datapath is implemented in the following stage.

## Licence
- **Code, RTL, scripts, and testbenches:** Apache License 2.0 (see `LICENSE`; every source file includes `SPDX-License-Identifier: Apache-2.0`).
- **Report, specification, and figures:** Creative Commons Attribution 4.0 International (CC BY 4.0).

## Demo
- Live demonstration on ZC702 (or recording link to be added prior to submission).


## AI Use Statement

AI tools were used as an assistant for understanding technical concepts, debugging tool-flow issues, and discussing possible implementation approaches. AI-generated suggestions are not treated as authoritative project results. Code, specifications, test vectors, register-map decisions, and reported results are reviewed and verified by the team against the project requirements, tool outputs, simulations, and relevant documentation before submission.
