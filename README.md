# T-1: Zynq FIR Accelerator with a Vitis Driver

## Authors
- Krishna Kukreja
- Priyanshu Gonnade

## Summary

This project implements a 16-tap Q1.15 fixed-point FIR filter accelerator in the programmable logic of a Zynq-7000 SoC (`xc7z020clg484-1` on the Xilinx ZC702 board), controlled by the ARM Cortex-A9 processor over an AXI4-Lite register interface with 256-sample on-chip input and output buffers.

The design is verified against C/Python golden models and self-checking RTL simulations. The unmodified C driver is also cross-compiled into a Vitis bare-metal ARM executable using the exported `.xsa` hardware handoff. Because a physical ZC702 board was unavailable, board-dependent correctness and performance measurements are explicitly marked as pending, while simulation and analytical results are reported separately.

## Requirements and Tool Versions

- **Hardware target:** Xilinx Zynq-7000 ZC702 Evaluation Board (`xc7z020clg484-1`)
- **Board availability:** Physical ZC702 unavailable; simulation/model-based fallback used where applicable
- **FPGA / Embedded Tools:** AMD Vivado and AMD Vitis
- **Host Tools:** Python 3 (`numpy`, `matplotlib`), `gcc`, `pdflatex`

## Reproduce Results

```bash
python scripts/fir_golden.py
gcc -O2 -Wall -Wextra sw/test_driver.c -o sw/test_driver.exe && ./sw/test_driver.exe
vivado -mode batch -source scripts/rebuild.tcl
python scripts/analyze_results.py
```

## Acceptance Criteria Results

| Metric | Target | Current Result | Status |
| :--- | :--- | :--- | :--- |
| Simulation suite | All 5 vector sets pass (incl. 3+ corner cases) | Zeros, impulse, max saturation, alternating max/min, and 100 random blocks PASS; 0 errors | Done (Week 2) |
| Register map | RTL, driver, and documentation agree on all offsets/resets | Frozen register map verified with 12-bit AXI addressing and 4 KB aperture at `0x43C0_0000` | Done (Week 1) |
| Correctness on board | 1000 / 1000 random blocks bit-exact | Simulation fallback: 1,000 / 1,000 bit-exact RTL regression (256 samples/block, 0 errors); AXI VIP integration verified; physical ZC702 validation pending | Simulation Done / Board Pending |
| Timing (100 MHz) | Post-implementation setup and hold WNS/WHS >= 0 ns | Setup WNS `+1.663 ns`; Hold WHS `+0.051 ns`; TNS/THS `0.000 ns`; 0 failing endpoints | Done (Week 3) |
| Driver API | Unmodified C driver runs in simulation and on board | Unmodified `sw/fir_driver.h` passes host simulation against the C hardware mock (`0` failures) and builds cleanly in Vitis (`fir_app.elf`, `87,412` bytes); physical-board execution pending | Simulation/Build Done / Board Pending |
| Speed-up measurement | 100 repeats; compute speed-up >= 3x | Exact xsim HW compute = `258` PL cycles (`2.58 µs` @ 100 MHz); analytical Cortex-A9 SW estimate = `~18.42 µs`; estimated compute-only speed-up = `~7.14x`; physical Global Timer measurement pending | Analytical Estimate / Board Measurement Pending |
| Speed-up explanation | Honest end-to-end speed-up + AXI transaction count | Analytical model uses `514` single-beat AXI4-Lite transactions/block; modeled end-to-end time `~79.68 µs`; estimated end-to-end speed-up `~0.23x` | Analytical Estimate / Board Measurement Pending |
| Resources and power | LUTs, FFs, BRAM, DSPs, and power reported | `1,197` LUTs (`2.25%`), `1,519` FFs (`1.43%`), `1.5` BRAM (`1.07%`), `16` DSP48E1 (`7.27%`); Vivado GUI estimated power `1.711 W` | Done (Week 3) |
| Reproducibility | Clean clone rebuilds platform via Tcl script | `scripts/rebuild.tcl` clean rebuild completed synthesis + implementation and reproduced timing: WNS `+1.663 ns`, WHS `+0.051 ns`; evidence in `results/rebuild/` | Done (Week 3) |

## Repository Map

- `docs/` — Frozen AXI4-Lite register-map specification, project documentation, and screenshots
- `rtl/` — Synthesizable Verilog RTL (`week1/`, `week2/`, `week3/`)
- `tb/` — Self-checking Verilog/SystemVerilog testbenches
- `vectors/` — Deterministic, corner-case, and random Q1.15 test vectors
- `sw/` — C golden reference, unmodified FIR driver, host test, and Vitis bare-metal harness
- `constraints/` — Week-3 implementation/timing constraints
- `scripts/` — Python golden model, analysis scripts, and Vivado clean-rebuild Tcl script
- `handoff/` — Exported Vivado hardware handoff (`.xsa`) and bitstream
- `results/` — Simulation logs, Vivado reports, Vitis build log, result tables, and plots
- `report/` — Final project report and source

---

## Week 0 — Toolchain & Zynq Bring-up

Before starting the FIR accelerator, a basic Zynq-7000 hardware/software bring-up was completed to verify the Vivado and Vitis development flow.

### Vivado Hardware Design

A Zynq-7000 Processing System was connected to an AXI GPIO peripheral through AXI SmartConnect. An AXI Verification IP (AXI VIP) master was also connected for PL-side verification without requiring a physical ZC702 board.

The AXI GPIO register space was mapped at:

`0x4120_0000`

![Week 0 Zynq AXI GPIO Block Design](docs/images/block%20diagram%20_verification.png)

The design was validated, synthesized, implemented, and the bitstream was generated successfully.

### Vitis / Software Check

A standalone bare-metal application was built for `ps7_cortexa9_0` and executed using Zynq QEMU to verify Cortex-A9 software execution and UART output.

```text
Hello World
ZC702 AXI GPIO Reg0 = 0x00000000
Successfully ran Hello World application
```

![Week 0 Vitis QEMU Result](docs/images/register_verification.jpeg)

### AXI GPIO Verification

The PL-side AXI GPIO interface was independently verified using AXI Verification IP in Vivado simulation.

```text
AXI GPIO Reg0 = 0x00000000
AXI Response  = XIL_AXI_RESP_OKAY
```

![Week 0 AXI VIP Simulation](docs/images/register_verification_simulation.png)

The `XIL_AXI_RESP_OKAY` response confirms that the AXI transaction completed successfully.

---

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

![Week 1 AXI VIP Register Verification](docs/images/week1/week1_register_map_verification.png)

This verifies the complete 12-bit AXI address path and the corrected coefficient region from `0x010` through `0x04C`.

### Week 1 RTL and Testbench

Synthesizable RTL:

- `rtl/week1/fir_accel.v`
- `rtl/week1/fir_accel_slave_lite_v1_0_S00_AXI.v`

AXI VIP testbench:

- `tb/week1/week1_fir_axi_tb.sv`

---

## Week 2 — FIR Engine RTL & Complete HW Verification

Week 2 implements the functional 16-tap signed Q1.15 FIR engine behind the AXI4-Lite interface established in Week 1.

### FIR Engine

The FIR operation is:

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

| Test | Result |
| :--- | :---: |
| Zeros | PASS |
| Impulse | PASS |
| Maximum saturation | PASS |
| Alternating maximum/minimum | PASS |
| 100 random blocks | PASS |

The random-block test processes 256 samples per block and compares every RTL output against the self-checking Q1.15 reference calculation.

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

Synthesizable RTL:

- `rtl/week2/fir_accel.v`
- `rtl/week2/fir_accel_slave_lite_v1_0_S00_AXI.v`

Self-checking testbenches:

- `tb/week2/week2_fir_basic_tb.sv`
- `tb/week2/week2_fir_vectors_tb.sv`

### Week 2 SW Deliverables

- `sw/fir_ref.h` and `sw/fir_ref.c` — Bit-exact Q1.15 16-tap FIR C reference model
- `sw/fir_driver.h` — Unmodified FIR driver supporting host simulation and Zynq Vitis access
- `sw/test_driver.c` — Host-side test program using a C hardware mock

Reproduce:

```bash
gcc -O2 -Wall -Wextra sw/test_driver.c -o sw/test_driver.exe
./sw/test_driver.exe
```

Result:

```text
ALL TESTS PASSED (failures=0)
```

The host-side driver test verifies the driver and golden model against a C mock of the hardware. RTL correctness is independently established by the xsim/SystemVerilog tests.

---

## Week 3 — Pipelined FIR Integration, Implementation & Timing Closure

Week 3 integrates the pipelined FIR accelerator with the Zynq-7000 Processing System and verifies the complete implemented hardware design at 100 MHz.

### Pipelined FIR Accelerator

The Week-3 FIR implementation uses a pipelined 16-tap Q1.15 datapath containing 16 parallel multipliers followed by a registered adder tree, rounding, and signed 16-bit saturation.

### Zynq System Integration

The system contains:

- Zynq-7000 Processing System
- AXI SmartConnect
- Custom pipelined FIR accelerator
- Processor-system reset logic
- 100 MHz PL clock

![Week 3 Zynq FIR Block Design](docs/images/week3/week3_block_design.png)

### AXI Address Mapping

- **Base address:** `0x43C0_0000`
- **Address range:** 4 KB
- **High address:** `0x43C0_0FFF`

![Week 3 AXI Address Map](docs/images/week3/week3_address_map.png)

### FPGA Implementation

The complete `design_1_wrapper` was synthesized, placed, and routed for the XC7Z020 device with no unrouted or partially routed nets.

![Week 3 Implemented Device](docs/images/week3/week3_implemented_device.png)

### Resource Utilization

| Resource | Used | Available | Utilization |
| :--- | ---: | ---: | ---: |
| Slice LUTs | 1197 | 53200 | 2.25% |
| Slice Registers | 1519 | 106400 | 1.43% |
| RAMB18 | 3 | 280 | 1.07% |
| DSP48E1 | 16 | 220 | 7.27% |

![Week 3 Resource Utilization](docs/images/week3/week3_utilization.png)

Complete report:

`results/week3/week3_utilization.rpt`

### 100 MHz Timing Closure

| Metric | Result | Status |
| :--- | ---: | :---: |
| Setup WNS | +1.663 ns | PASS |
| Setup TNS | 0.000 ns | PASS |
| Hold WHS | +0.051 ns | PASS |
| Hold THS | 0.000 ns | PASS |
| Setup failing endpoints | 0 | PASS |
| Hold failing endpoints | 0 | PASS |

![Week 3 Timing Summary](docs/images/week3/week3_timing_summary.png)

Complete report:

`results/week3/week3_timing_summary.rpt`

### Power Estimate

- Vivado GUI estimated total on-chip power: **1.711 W**
- Power estimate confidence: **Medium**

![Week 3 Power Report](docs/images/week3/week3_power.png)

> The committed Vivado report/rebuild may show a slightly different vectorless power estimate depending on the report/run state. The GUI screenshot above is retained as the Week-3 reported power evidence.

### Week 3 HW Deliverables

- `rtl/week3/fir_accel.v`
- `rtl/week3/fir_accel_slave_lite_v1_0_S00_AXI.v`
- `constraints/week3_constraints.xdc`
- `scripts/rebuild.tcl`
- `handoff/week4/week4_fir_handoff.xsa`
- `handoff/week4/design_1_wrapper.bit`

### AXI VIP Integration Verification

Because a physical ZC702 board was unavailable, AMD AXI Verification IP was used as the simulation fallback for the final AXI4-Lite integration.

The final peripheral is mapped at:

`0x43C0_0000 – 0x43C0_0FFF`

AXI VIP verified register/interface access including `ID_VER`, `LEN`, coefficient memory, input memory, and output memory access.

### 1000-Block Bit-Exact RTL Regression

A self-checking regression was performed on the final pipelined FIR datapath.

- Random blocks: **1000**
- Samples per block: **256**
- Bit-exact blocks passed: **1000 / 1000**
- Total errors: **0**
- Result: **PASS**

![Week 3 1000-block Random Regression](docs/images/week3/week3_1000_random_pass.png)

Evidence:

- `tb/week3/week3_fir_1000_random_tb.sv`
- `results/week3/week3_1000_random_sim.log`

> This 1,000-block campaign is a direct RTL regression. It is not claimed as a physical-board or 1,000-block AXI VIP run.

### Reproducibility

`scripts/rebuild.tcl` performs a clean repository-based Vivado rebuild.

The clean rebuild completed synthesis and implementation successfully and reproduced the final timing result:

- Setup WNS: **+1.663 ns**
- Hold WHS: **+0.051 ns**
- TNS/THS: **0.000 ns**
- Timing constraints: **PASS**

Evidence is stored in:

`results/rebuild/`

---

## Week 4 — Vitis Bare-Metal Integration, Speed-Up Analysis & Final Report

Week 4 integrates the unmodified C driver with the exported Vivado hardware platform, prepares the board-side verification/benchmark harness, and analyzes the available simulation and analytical results.

### Vitis Bare-Metal Build

Using `handoff/week4/week4_fir_handoff.xsa`, the Vitis platform/BSP was created for `ps7_cortexa9_0`.

The unmodified `sw/fir_driver.h` was compiled alongside `sw/vitis_main.c`.

```text
   text    data     bss     dec     hex filename
  57448    2556   27408   87412   15574 fir_app.elf
```

![Week 4 Vitis Platform and Build](docs/images/week-4/vitis_log_1.png)

Build log:

`results/week4_vitis_build.txt`

`sw/vitis_main.c` contains the board-side 1,000-block correctness test and 100-repeat Zynq Global Timer benchmark harness. Compilation is complete; physical-board execution remains pending.

### Speed-Up Analysis

Because a physical ZC702 board was unavailable, the current speed-up values are **analytical estimates**, not physical-board measurements.

The model combines:

- Exact xsim hardware compute: `258` PL cycles per 256-sample block at 100 MHz
- Analytical cached Cortex-A9 software model: `12,288` CPU cycles at 667 MHz (`~3` cycles/MAC)
- Explicit AXI4-Lite model: `514` single-beat transactions per block

| Metric | Value | Notes |
| :--- | ---: | :--- |
| HW Compute (`xsim` exact) | `2.58 µs` | `258` PL cycles @ 100 MHz |
| SW Reference (analytical estimate) | `18.42 µs` | `12,288` estimated CPU cycles |
| HW End-to-End (analytical model) | `79.68 µs` | Compute + modeled AXI4-Lite transactions |
| **Estimated Compute-Only Speed-up** | **`7.14x`** | Analytical SW estimate / exact simulated HW compute |
| **Estimated End-to-End Speed-up** | **`0.23x`** | AXI4-Lite transfer overhead dominates |

![Week 4 Utilization Summary](results/week4_utilization.png)

![Week 4 Latency Breakdown](results/week4_cycle_breakdown.png)

> The required physical-board C-reference timing using the Zynq Global Timer over 100 repeats (mean and standard deviation) remains pending physical ZC702 availability.

### Week 4 Deliverables

- `sw/vitis_main.c` — Board-side 1,000-block correctness and 100-repeat Global Timer benchmark harness
- `scripts/analyze_results.py` — Generates the result table and plots
- `results/week4_vitis_build.txt` — ARM cross-compilation log
- `report/t1_zynq_fir_report.pdf` — Final 2-page project report
- `report/t1_zynq_fir_report.tex` — Report source

---

## Licence

- **Code, RTL, scripts, and testbenches:** Apache License 2.0 (see `LICENSE`)
- **Report, specification, and figures:** Creative Commons Attribution 4.0 International (CC BY 4.0)

## Demo

Physical ZC702 demonstration/recording remains pending board availability.

## AI Use Statement

OpenAI ChatGPT was used as a development and documentation assistant during the project. The team remained responsible for the final implementation and verification, and AI-generated suggestions were checked against the project requirements and tool-generated evidence before being used.

### Week 0

AI assistance was used for Vivado/Vitis tool-flow guidance, AXI GPIO/AXI VIP setup, and debugging the initial Zynq bring-up. The final block design, address mapping, QEMU output, and AXI VIP results were checked using the actual tool outputs.

### Week 1

AI assistance was used while reviewing the AXI4-Lite register map, custom-IP integration, RTL/testbench organization, AXI VIP debugging, and documentation. Final register offsets, the 4 KB aperture, coefficient mapping, and AXI transactions were verified in Vivado and against the frozen register-map specification.

### Week 2

AI assistance was used during RTL/testbench debugging and discussion of Q1.15 accumulation width, rounding, saturation, and verification strategy. Final RTL behavior was checked using the required vector tests and C/Python golden-model results.

### Week 3

AI assistance was used for Vivado integration/debugging, timing-report interpretation, AXI VIP verification setup, the 1,000-block RTL regression workflow, repository organization, and documentation. Timing, utilization, power, AXI behavior, and the 1,000/1,000 bit-exact regression result were checked against Vivado/xsim outputs and committed evidence.

### Week 4

AI assistance was used for Vitis integration guidance, benchmark methodology, analytical speed-up calculations, and documentation/report wording. The driver and Vitis harness were compiled and checked by the team. Because no physical ZC702 board was available, software runtime and speed-up values are explicitly labelled as analytical estimates rather than measured board results.

AI-generated suggestions were not treated as authoritative project results. Final RTL behavior, register-map decisions, test results, timing/resource evidence, software compilation, numerical calculations, and documentation claims were reviewed against available project evidence before submission.