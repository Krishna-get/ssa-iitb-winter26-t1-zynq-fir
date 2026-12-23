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
| Simulation suite | All 5 vector sets pass (incl. 3+ corner cases) | Zeros, impulse, max saturation, alternating max/min, and 100 random blocks PASS; 0 errors | Done (Week 2) |
| Register map | RTL, driver, and doc agree on all offsets/resets | Frozen register map verified with 12-bit AXI addressing and 4 KB aperture at `0x43C0_0000` | Done (Week 1) |
| Correctness on board | 1000 / 1000 random blocks bit-exact | Pending ZC702 board run | Week 3–4 |
| Timing (100 MHz) | Post-impl setup and hold WNS >= 0 ns | Setup WNS `+2.918 ns`; Hold WHS `+0.045 ns`; TNS/THS `0.000 ns`; 0 failing endpoints | Done (Week 3) |
| Driver API | Unmodified C driver runs in sim and on board | Unmodified driver simulation tests PASS; physical board verification pending | In Progress |
| Speed-up measurement | 100 repeats; compute speed-up >= 3x | Pending board performance measurement | Week 4 |
| Speed-up explanation | Honest end-to-end speed-up + AXI transaction count | Pending board performance measurement | Week 4 |
| Resources and power | LUTs, FFs, BRAM, DSPs, and power reported | 1197 LUTs, 1519 FFs, 3 RAMB18, 16 DSP48E1; Vivado estimated power `1.711 W` | Done (Week 3) |
| Reproducibility | Clean clone rebuilds platform via Tcl script | Clean repository-based Vivado rebuild completed: synthesis + implementation PASS, WNS +1.663 ns, WHS +0.051 ns | Done (Week 3) |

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
## Week 2 — FIR Engine RTL & Complete HW Verification

Week 2 implements the functional 16-tap signed Q1.15 FIR engine behind the AXI4-Lite register interface established in Week 1.

### FIR Engine

The hardware processes input samples using 16 programmable coefficients:

`y[n] = Σ h[k] × x[n-k]`, for `k = 0..15`

The implementation includes:

- Signed 16-bit Q1.15 coefficients and samples
- 36-bit signed accumulation
- Q1.15 conversion using `(acc + 16384) >>> 15`
- Saturation to the signed 16-bit range `[-32768, 32767]`
- Programmable block length up to 256 samples
- `START`, `BUSY`, and `DONE` control
- Cycle-count status
- AXI4-Lite access to coefficient, input, and output memories

### Basic Functional Verification

A deterministic functional test was first used to verify the complete path from AXI register writes through FIR computation to output readback.

The test completed with:

```text
CTRL    = 0x00000200
PASS: BUSY=0 DONE=1

DOUT[0] = 0x00002000
PASS: DOUT[0] = 0.25

DOUT[1] = 0x00001000
PASS: DOUT[1] = 0.125

STATUS  = 0x00000002
```

![Week 2 Basic FIR Functional Test](docs/images/week2/week2_basic_fir_test.png)

### Required Five-Vector Verification

The FIR accelerator was then verified using the five vector sets required for the Week-2 hardware deliverable:

| Test | Result |
| :--- | :---: |
| Zeros | PASS |
| Impulse | PASS |
| Maximum saturation | PASS |
| Alternating maximum/minimum | PASS |
| 100 random blocks | PASS |

The 100-random-block test processes 256 input samples per block and compares every hardware output against the self-checking Q1.15 reference calculation.

Final result:

```text
TEST 1: ZEROS                 PASS
TEST 2: IMPULSE               PASS
TEST 3: MAX SATURATION        PASS
TEST 4: ALTERNATING MAX/MIN   PASS

Random blocks completed: 100 / 100
TEST 5: 100 RANDOM BLOCKS     PASS

TOTAL ERRORS: 0
WEEK-2 FIR VERIFICATION: PASS
```

![Week 2 Five Vector Verification](docs/images/week2/week2_five_vector_verification.png)

### Week 2 HW Deliverables

The Week-2 hardware sources are stored separately in `rtl/week2/`:

- `fir_accel.v`
- `fir_accel_slave_lite_v1_0_S00_AXI.v`
- `week2_fir_basic_tb.sv`
- `week2_fir_vectors_tb.sv`

The Week-2 Member-A hardware deliverable therefore includes the FIR engine RTL, AXI4-Lite slave, and passing simulation verification across all five required vector sets.
### Week 2 SW Deliverables

The Week-2 Member-B software deliverables are stored in `sw/` and verified in `results/week2_sw_driver_test.txt`:

- `sw/fir_ref.h` & `sw/fir_ref.c` — Bit-exact Q1.15 16-tap FIR C reference model (verified against Python golden model in `results/week1_golden_verify.txt`)
- `sw/fir_driver.h` — Unmodified header-only C driver (`fir_init`, `fir_configure`, `fir_load`, `fir_start`, `fir_wait_done`, `fir_read`, `fir_get_cycles`) supporting both host simulation (`-DFIR_SIM_MODE`) and Zynq Vitis bare-metal (`Xil_Out32`/`Xil_In32`)
- `sw/test_driver.c` — Standalone simulation testbench driving the unmodified `fir_driver.h` across all five required vector sets

Reproduce the Week-2 SW driver tests:
~~~bash
gcc -O2 -Wall -Wextra sw/test_driver.c -o sw/test_driver.exe
./sw/test_driver.exe
~~~

Result (`results/week2_sw_driver_test.txt`): `ALL TESTS PASSED (failures=0)` across `fir_init`, zeros, impulse, max saturation, alternating max/min, and 100 random blocks (`258` cycles per `256`-sample block).

## Week 3 — Pipelined FIR Integration, Implementation & Timing Closure

Week 3 integrates the pipelined FIR accelerator with the Zynq-7000 Processing System and verifies the complete implemented hardware design at 100 MHz.

### Pipelined FIR Accelerator

The Week-3 FIR implementation uses a pipelined 16-tap Q1.15 datapath. The design contains 16 parallel multipliers followed by a registered adder tree, rounding, and signed 16-bit saturation.

The accelerator remains accessible through the AXI4-Lite register interface established in the previous stages.

### Zynq System Integration

The custom FIR accelerator was integrated with the Zynq-7000 Processing System through AXI SmartConnect.

The complete implemented system consists of:

- Zynq-7000 Processing System
- AXI SmartConnect
- Custom pipelined FIR accelerator
- Processor-system reset logic
- 100 MHz PL clock

![Week 3 Zynq FIR Block Design](docs/images/week3/week3_block_design.png)

### AXI Address Mapping

The FIR accelerator occupies a 4 KB AXI4-Lite address region:

- Base address: `0x43C0_0000`
- Address range: `4 KB`
- High address: `0x43C0_0FFF`

![Week 3 AXI Address Map](docs/images/week3/week3_address_map.png)

### FPGA Implementation

The complete `design_1_wrapper` was synthesized, placed, and routed for the XC7Z020 device.

The final routed design completed successfully with no unrouted or partially routed nets.

![Week 3 Implemented Device](docs/images/week3/week3_implemented_device.png)

### Resource Utilization

Post-implementation resource utilization includes:

| Resource | Used | Available | Utilization |
| :--- | ---: | ---: | ---: |
| Slice LUTs | 1197 | 53200 | 2.25% |
| Slice Registers | 1519 | 106400 | 1.43% |
| RAMB18 | 3 | 280 | 1.07% |
| DSP48E1 | 16 | 220 | 7.27% |

The 16 DSP48E1 blocks correspond to the 16 parallel FIR multipliers.

![Week 3 Resource Utilization](docs/images/week3/week3_utilization.png)

The complete Vivado utilization report is stored in `results/week3/week3_utilization.rpt`.

### 100 MHz Timing Closure

Post-route static timing analysis was performed with the PL clock operating at 100 MHz.

Final timing results:

| Metric | Result | Status |
| :--- | ---: | :---: |
| Setup WNS | +2.918 ns | PASS |
| Setup TNS | 0.000 ns | PASS |
| Hold WHS | +0.045 ns | PASS |
| Hold THS | 0.000 ns | PASS |
| Setup failing endpoints | 0 | PASS |
| Hold failing endpoints | 0 | PASS |

All user-specified timing constraints are met.

![Week 3 Timing Summary](docs/images/week3/week3_timing_summary.png)

The complete Vivado timing report is stored in `results/week3/week3_timing_summary.rpt`.

### Power Estimate

Vivado post-implementation power analysis reports:

- Total on-chip power: `1.711 W`
- Power estimate confidence: `Medium`

This value is a Vivado implementation estimate and is not a physical board power measurement.

![Week 3 Power Report](docs/images/week3/week3_power.png)

The complete Vivado power report is stored in `results/week3/week3_power.rpt`.

### Week 3 HW Deliverables

The Week-3 pipelined RTL is stored in `rtl/week3/`:

- `fir_accel.v`
- `fir_accel_slave_lite_v1_0_S00_AXI.v`

Raw Vivado implementation evidence is stored in `results/week3/`, while screenshots of the block design, address map, utilization, timing, power, and implemented device are stored in `docs/images/week3/`.

Week 3 therefore establishes successful Zynq integration, pipelined FIR implementation, FPGA resource utilization, power estimation, and timing closure at 100 MHz.


## Licence
- **Code, RTL, scripts, and testbenches:** Apache License 2.0 (see `LICENSE`; every source file includes `SPDX-License-Identifier: Apache-2.0`).
- **Report, specification, and figures:** Creative Commons Attribution 4.0 International (CC BY 4.0).

## Demo
- Live demonstration on ZC702 (or recording link to be added prior to submission).


## AI Use Statement

AI tools were used as an assistant for understanding technical concepts, debugging tool-flow issues, and discussing possible implementation approaches. AI-generated suggestions are not treated as authoritative project results. Code, specifications, test vectors, register-map decisions, and reported results are reviewed and verified by the team against the project requirements, tool outputs, simulations, and relevant documentation before submission.
