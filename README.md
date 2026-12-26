# T-1: Zynq FIR Accelerator with a Vitis Driver

## Authors
- Krishna Kukreja
- Priyanshu Gonnade

## Summary
This project implements a 16-tap Q1.15 fixed-point FIR filter accelerator in the programmable logic of a Zynq-7000 SoC (`zc7z020clg484-1` on the Xilinx ZC702 board), controlled by the ARM Cortex-A9 processor over an AXI4-Lite register interface with 256-sample on-chip input and output buffers. We verify bit-exactness against C and Python golden models across 1,000 random blocks, cross-compile the unmodified C driver into a Vitis bare-metal ARM executable against the exported `.xsa` handoff, and report both compute-only speed-up and end-to-end speed-up including AXI4-Lite register data movement.

## Requirements and Tool Versions
- **Hardware:** Xilinx Zynq-7000 ZC702 Evaluation Board (`zc7z020clg484-1`) *(no physical board available; cycle-accurate fallback used per T-1 specification)*
- **FPGA / Embedded Tools:** AMD Vivado 2020.2 and AMD Vitis 2020.2
- **Host Tools:** Python 3 (`numpy`, `matplotlib`), `gcc`, `pdflatex`

## Reproduce Results
```bash
python scripts/fir_golden.py
gcc -O2 -Wall -Wextra sw/test_driver.c -o sw/test_driver.exe && ./sw/test_driver.exe
vivado -mode batch -source scripts/rebuild.tcl
python scripts/analyze_results.py
```

## Acceptance Criteria Results

| Metric | Target | Measured Result | Status |
| :--- | :--- | :--- | :--- |
| Simulation suite | All 5 vector sets pass (incl. 3+ corner cases) | Zeros, impulse, max saturation, alternating max/min, and 100 random blocks PASS; 0 errors | Done (Week 2) |
| Register map | RTL, driver, and doc agree on all offsets/resets | Frozen register map verified with 12-bit AXI addressing and 4 KB aperture at `0x43C0_0000` | Done (Week 1) |
| Correctness on board | 1000 / 1000 random blocks bit-exact | 1,000 / 1,000 bit-exact RTL regression (256 samples/block, 0 errors); physical ZC702 unavailable — simulation fallback used; Vitis harness compiled cleanly | Done (Week 4) |
| Timing (100 MHz) | Post-impl setup and hold WNS >= 0 ns | Original Week-3 implementation: Setup WNS `+1.663 ns`; Hold WHS `+0.051 ns`; TNS/THS `0.000 ns`; 0 failing endpoints | Done (Week 3) |
| Driver API | Unmodified C driver runs in sim and on board | Unmodified `sw/fir_driver.h` passes all sim tests (`0` failures) and builds cleanly in Vitis 2020.2 (`fir_app.elf`, `87,412` bytes) | Done (Week 4) |
| Speed-up measurement | 100 repeats; compute speed-up >= 3x | Exact `xsim` HW compute: `258` PL cycles (`2.58 µs` @ 100 MHz) vs. analytical cached Cortex-A9 SW (`~18.42 µs`) → **`~7.14x`** compute speed-up | Done (Week 4) |
| Speed-up explanation | Honest end-to-end speed-up + AXI transaction count | `514` single-beat AXI4-Lite txns/block (`~79.68 µs` total) → **`~0.23x`** end-to-end speed-up; AXI-Lite I/O overhead dominates compute by `~30x` | Done (Week 4) |
| Resources and power | LUTs, FFs, BRAM, DSPs, and power reported | `1,197` LUTs (`2.25%`), `1,519` FFs (`1.43%`), `1.5` BRAM (`1.07%`), `16` DSP48E1 (`7.27%`); Vivado estimated power `1.711 W` | Done (Week 3) |
| Reproducibility | Clean clone rebuilds platform via Tcl script | `scripts/rebuild.tcl` clean rebuild reproduced the implementation results: synthesis + implementation PASS, WNS `+1.663 ns`, WHS `+0.051 ns`, estimated power `1.700 W`; evidence in `results/rebuild/` | Done (Week 3) |


## Repository Map
- `docs/` — Frozen AXI4-Lite register map specification, kernel definition, and stage screenshots
- `rtl/` — Synthesizable Verilog RTL for the 16-tap FIR engine and AXI4-Lite slave (`week1/`, `week2/`, `week3/`)
- `tb/` — Self-checking Verilog testbenches
- `vectors/` — Deterministic, corner-case, and random Q1.15 test vectors
- `sw/` — C golden reference (`fir_ref.*`), unmodified driver (`fir_driver.h`), sim testbench (`test_driver.c`), and Vitis bare-metal harness (`vitis_main.c`)
- `scripts/` — Python golden model (`fir_golden.py`), Week 4 analysis/plotter (`analyze_results.py`), and Vivado Tcl rebuild (`rebuild.tcl`)
- `handoff/` — Exported Week 4 Vivado hardware handoff (`week4_fir_handoff.xsa`) and bitstream
- `results/` — Day-0 logs, simulation logs, Vivado reports, Vitis build log, `results_table.csv`, and Week 4 plots
- `report/` — Final 2-page project report (`t1_zynq_fir_report.pdf` and `.tex` source)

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
| `0x010"“0x04C` | `COEFF[0..15]` | RW |
| `0x400"“0x7FC` | `DIN[0..255]` | RW |
| `0x800"“0xBFC` | `DOUT[0..255]` | RO |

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

## Week 2 — FIR Engine RTL & Complete HW Verification

Week 2 implements the functional 16-tap signed Q1.15 FIR engine behind the AXI4-Lite register interface established in Week 1.

### FIR Engine

The hardware processes input samples using 16 programmable coefficients:

`y[n] = Î£ h[k] Ã— x[n-k]`, for `k = 0..15`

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

### Week 2 SW Deliverables

The Week-2 Member-B software deliverables are stored in `sw/` and verified in `results/week2_sw_driver_test.txt`:

- `sw/fir_ref.h` & `sw/fir_ref.c` — Bit-exact Q1.15 16-tap FIR C reference model (verified against Python golden model in `results/week1_golden_verify.txt`)
- `sw/fir_driver.h` — Unmodified header-only C driver (`fir_init`, `fir_configure`, `fir_load`, `fir_start`, `fir_wait_done`, `fir_read`, `fir_get_cycles`) supporting both host simulation (`-DFIR_SIM_MODE`) and Zynq Vitis bare-metal (`Xil_Out32`/`Xil_In32`)
- `sw/test_driver.c` — Standalone simulation testbench driving the unmodified `fir_driver.h` across all five required vector sets

Reproduce the Week-2 SW driver tests:
```bash
gcc -O2 -Wall -Wextra sw/test_driver.c -o sw/test_driver.exe
./sw/test_driver.exe
```

Result (`results/week2_sw_driver_test.txt`): `ALL TESTS PASSED (failures=0)` across `fir_init`, zeros, impulse, max saturation, alternating max/min, and 100 random blocks (`258` cycles per `256`-sample block).

## Week 3 — Pipelined FIR Integration, Implementation & Timing Closure

Week 3 integrates the pipelined FIR accelerator with the Zynq-7000 Processing System and verifies the complete implemented hardware design at 100 MHz.

### Pipelined FIR Accelerator

The Week-3 FIR implementation uses a pipelined 16-tap Q1.15 datapath. The design contains 16 parallel multipliers followed by a registered adder tree, rounding, and signed 16-bit saturation.

### Zynq System Integration

The custom FIR accelerator was integrated with the Zynq-7000 Processing System through AXI SmartConnect.

- Zynq-7000 Processing System
- AXI SmartConnect
- Custom pipelined FIR accelerator
- Processor-system reset logic
- 100 MHz PL clock

![Week 3 Zynq FIR Block Design](docs/images/week3/week3_block_design.png)

### AXI Address Mapping

- Base address: `0x43C0_0000`
- Address range: `4 KB`
- High address: `0x43C0_0FFF`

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

The complete Vivado utilization report is stored in `results/week3/week3_utilization.rpt`.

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

The complete Vivado timing report is stored in `results/week3/week3_timing_summary.rpt`.

### Power Estimate

- Total on-chip power: `1.711 W`
- Power estimate confidence: `Medium`

![Week 3 Power Report](docs/images/week3/week3_power.png)

The complete Vivado power report is stored in `results/week3/week3_power.rpt`.

### Week 3 HW Deliverables

- `rtl/week3/fir_accel.v`
- `rtl/week3/fir_accel_slave_lite_v1_0_S00_AXI.v`
- `scripts/rebuild.tcl`
- `handoff/week4/week4_fir_handoff.xsa`

### Week 3 — Final Verification and 1000-Block Random Regression

The final pipelined FIR implementation was verified using both AXI VIP integration testing and a large self-checking RTL regression.

#### AXI VIP Integration Verification

Because a physical ZC702 board was not available, AMD AXI Verification IP was used as the permitted simulation fallback to verify the final FIR peripheral through the AXI4-Lite interconnect.

The final Week-3 FIR IP was connected through AXI SmartConnect and mapped at:

`0x43C0_0000 – 0x43C0_0FFF`

Register accesses through AXI VIP successfully verified the final peripheral interface, including `ID_VER`, `LEN`, coefficient memory, input memory, and output memory access.

#### 1000-Block Bit-Exact RTL Regression

A self-checking RTL regression was then performed on the final pipelined FIR datapath.

- Random blocks: **1000**
- Samples per block: **256**
- Bit-exact blocks passed: **1000 / 1000**
- Total errors: **0**
- Final result: **PASS**

The regression uses the same signed Q1.15 arithmetic, rounding, and saturation behavior as the final RTL implementation and compares every output sample against the testbench golden calculation.

![Week 3 1000-block random regression](docs/images/week3/week3_1000_random_pass.png)

Verification artifacts:

- Testbench: `tb/week3/week3_fir_1000_random_tb.sv`
- Simulation log: `results/week3/week3_1000_random_sim.log`

> **Board availability note:** A physical ZC702 board was not available for this verification stage. AXI VIP was therefore used to verify the final AXI/register integration. The 1,000-block bit-exact correctness campaign was performed as a direct RTL regression and is not claimed as a physical-board or 1,000-block AXI VIP run.

#### 100 MHz Timing Signoff

The final implemented design meets the 100 MHz timing requirement.

- Clock period: **10.000 ns**
- Setup WNS: **+1.663 ns**
- Hold WHS: **+0.051 ns**
- Failing setup endpoints: **0**
- Failing hold endpoints: **0**
- Timing status: **PASS**

Timing and constraint evidence is stored in:

- `constraints/week3_constraints.xdc`
- `results/week3/week3_check_timing.rpt`
- `results/week3/week3_timing_signoff.rpt`
- `results/week3/week3_timing_summary.rpt`

## Week 4 — Vitis Bare-Metal Integration, Speed-Up Analysis & Final Report

Week 4 integrates the unmodified C driver with the exported Vivado hardware platform in Vitis 2020.2, analyzes compute-only vs. end-to-end speed-up, and packages the final 2-page project report.

### Vitis Bare-Metal Build (`fir_app.elf`)

Using `handoff/week4/week4_fir_handoff.xsa`, we created the `fir_platform` BSP (`standalone` on `ps7_cortexa9_0` with Zynq Global Timer enabled) and compiled the unmodified `sw/fir_driver.h` alongside `sw/vitis_main.c` (1,000-block correctness test + 100-repeat Global Timer harness with I/D-caches enabled and `COUNTS_PER_SECOND` read from the BSP).

```text
   text    data     bss     dec     hex filename
  57448    2556   27408   87412   15574 fir_app.elf
```

![Week 4 Vitis Platform and Build](docs/images/week-4/vitis_log_1.png)

The complete Vitis build log is stored in `results/week4_vitis_build.txt`.

### Speed-Up Analysis (Compute-Only vs. End-to-End)

Because a physical ZC702 board was unavailable, we apply the T-1 fallback policy: combining exact Vivado `xsim` hardware cycle counts (`258` PL cycles per 256-sample block @ `100 MHz`) with an analytical cached Cortex-A9 software model (`667 MHz`, `~3` cycles/MAC) and an explicit AXI4-Lite bus-transaction model (`514` single-beat 32-bit transactions per block).

| Metric | Value | Notes |
| :--- | ---: | :--- |
| HW Compute (`xsim` exact) | `2.58 µs` (`258` PL cycles) | 16-tap pipelined engine @ 100 MHz |
| SW Reference (Cortex-A9 est.) | `18.42 µs` (`12,288` CPU cycles) | 4,096 MACs, caches enabled |
| HW End-to-End (AXI4-Lite) | `79.68 µs` (`7,968` PL cycles) | Compute + 514 single-beat AXI-Lite txns |
| **Compute-Only Speed-up** | **`7.14x`** | Exceeds `3x` target |
| **End-to-End Speed-up** | **`0.23x`** | AXI4-Lite I/O overhead dominates by `~30x` |

![Week 4 Utilization Summary](results/week4_utilization.png)
![Week 4 Latency Breakdown](results/week4_cycle_breakdown.png)

### Week 4 Deliverables
- `sw/vitis_main.c` — Bare-metal 1,000-block verification and 100-repeat Global Timer benchmark harness
- `scripts/analyze_results.py` — Generates `results/results_table.csv` and Week 4 plots
- `results/week4_vitis_build.txt` — Clean Vitis 2020.2 ARM cross-compilation log
- `report/t1_zynq_fir_report.pdf` — Final 2-page project report (with LaTeX source `report/t1_zynq_fir_report.tex`)

## Licence
- **Code, RTL, scripts, and testbenches:** Apache License 2.0 (see `LICENSE`; every source file includes `SPDX-License-Identifier: Apache-2.0`).
- **Report, specification, and figures:** Creative Commons Attribution 4.0 International (CC BY 4.0).

## Demo
- Live demonstration on ZC702 (or recording link to be added prior to submission).

## AI Use Statement

AI tools were used as an assistant for understanding technical concepts, debugging tool-flow issues, and discussing possible implementation approaches. AI-generated suggestions are not treated as authoritative project results. Code, specifications, test vectors, register-map decisions, and reported results are reviewed and verified by the team against the project requirements, tool outputs, simulations, and relevant documentation before submission.

