# T-1 Kernel Definition, AXI4-Lite Register Map & Initial FIR Sketch

## 1. Kernel Definition
- **Algorithm:** 16-tap causal Finite Impulse Response (FIR) filter operating on blocks of $N$ samples ($1 \le N \le 256$):
  $$y[n] = \sum_{k=0}^{15} h[k] \cdot x[n - k], \quad n = 0, 1, \dots, N-1$$
- **Boundary Condition:** Internal 16-sample delay line clears to zero ($x[m] = 0$ for $m < 0$) on every `START` pulse.
- **Number Format:** Signed Q1.15 fixed-point (`int16_t`, range $[-32768, 32767]$ representing $[-1.0, 1 - 2^{-15}]$), stored in bits `[15:0]` of 32-bit AXI registers (sign-extended to 32 bits on reads).
- **Accumulator & Quantization:**
  1. Exact 16-tap sum in a **36-bit signed accumulator** (`acc`), preventing overflow even when all 16 taps and samples equal `-32768` ($16 \times 2^{30} = 2^{34} < 2^{35}-1$).
  2. Round-half-up back to Q1.15: `scaled = (acc + 16384) >>> 15`.
  3. Symmetric saturation to 16-bit signed range: `y[n] = clamp(scaled, -32768, 32767)`.

## 2. Frozen AXI4-Lite Register Map (Interface Freeze)
- **Bus Interface:** AMBA 4 AXI4-Lite Slave (`32-bit` data, `12-bit` byte offset, `4 KB` aperture, base address `0x43C0_0000`)
- **Clock & Reset:** `s_axi_aclk` (`100 MHz`), `s_axi_aresetn` (active-low synchronous reset)

### Address Map Overview
| Byte Offset | Register | Access | Reset Value | Description |
| :--- | :--- | :--- | :--- | :--- |
| `0x000` | `CTRL` | RW / W1P / W1C / RO | `0x0000_0000` | Control & status flags (`START`, `SOFT_RESET`, `BUSY`, `DONE`) |
| `0x004` | `LEN` | RW | `0x0000_0100` | Block sample count $N$ (`1..256`; `0` or `>256` clamps to `256`) |
| `0x008` | `STATUS` | RO | `0x0000_0000` | `CYCLE_COUNT[31:0]`: `100 MHz` PL clock cycles spent in last run |
| `0x00C` | `ID_VER` | RO | `0x5431_0100` | Core identifier (`"T1"` v1.0) |
| `0x010-0x04C` | `COEFF[0..15]` | RW | `0x0000_0000` | 16 signed Q1.15 tap weights $h[k]$ at `0x010 + 4*k` (`[15:0]`) |
| `0x400`-`0x7FC` | `DIN[0..255]` | RW | `0x0000_0000` | 256 signed Q1.15 input samples $x[n]$ at `0x400 + 4*n` (`[15:0]`) |
| `0x800`-`0xBFC` | `DOUT[0..255]` | RO | `0x0000_0000` | 256 signed Q1.15 output samples $y[n]$ at `0x800 + 4*n` (`[15:0]`) |

### Detailed Register Bit Fields

#### `CTRL` (`0x000`)
| Bits | Name | Access | Reset | Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `[0]` | `START` | W1P | `0` | Write `1` to clear delay line and execute `LEN` samples. Self-clearing; ignored while `BUSY=1`. |
| `[1]` | `SOFT_RESET` | W1P | `0` | Write `1` to abort an active run and reset FSM, `BUSY`, `DONE`, and `CYCLE_COUNT`. Self-clearing. |
| `[7:2]` | `RESERVED` | RO | `0` | Always reads as `0`. |
| `[8]` | `BUSY` | RO | `0` | `1` while FIR pipeline is running (`state == RUN`); `0` when idle. |
| `[9]` | `DONE` | RO / W1C | `0` | Asserts `1` when block finishes; cleared by writing `1` to bit `[9]`, asserting `START`, or `SOFT_RESET`. |
| `[31:10]` | `RESERVED` | RO | `0` | Always reads as `0`. |

#### `LEN` (`0x004`)
| Bits | Name | Access | Reset | Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `[8:0]` | `SAMPLE_COUNT` | RW | `0x100` (`256`) | Number of samples $N$ (`1..256`) to process. Writing `0` or `>256` clamps to `256`. Writes ignored while `BUSY=1`. |
| `[31:9]` | `RESERVED` | RO | `0` | Always reads as `0`. |

#### `STATUS` (`0x008`)
| Bits | Name | Access | Reset | Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `[31:0]` | `CYCLE_COUNT` | RO | `0x0000_0000` | Total `100 MHz` clock cycles elapsed during the last block execution (`N + 2` cycles). Cleared on `START` or `SOFT_RESET`. |

#### `ID_VER` (`0x00C`)
| Bits | Name | Access | Reset | Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `[7:0]` | `MINOR_VER` | RO | `0x00` | Minor revision (`0`). |
| `[15:8]` | `MAJOR_VER` | RO | `0x01` | Major revision (`1`). |
| `[31:16]` | `CORE_TAG` | RO | `0x5431` | ASCII `"T1"` identifier. |

#### `COEFF[0..15]` (`0x010 + 4*k`), `DIN[0..255]` (`0x400 + 4*n`), and `DOUT[0..255]` (`0x800 + 4*n`)
| Bits | Name | Access | Reset | Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `[15:0]` | `DATA_Q15` | RW (`COEFF`/`DIN`), RO (`DOUT`) | `0x0000` | Signed 16-bit Q1.15 sample or coefficient. Writes to `COEFF` and `DIN` are ignored while `BUSY=1`. |
| `[31:16]` | `SIGN_EXT` | RO | `0x0000` | Sign-extension of bit `[15]` (`{16{DATA_Q15[15]}}`) on read; ignored on write. |

### Bus & Access Rules
- **Byte Enables (`WSTRB`):** `WSTRB[0]` gates bits `[7:0]` and `WSTRB[1]` gates bits `[15:8]`; `WSTRB[3:2]` are ignored.
- **Busy Write Protection:** Writes to `LEN`, `COEFF[0..15]`, and `DIN[0..255]` while `BUSY=1` are dropped without altering registers, while still returning an `OKAY` (`2'b00`) AXI write response so the bus never stalls.
- **Unmapped Addresses:** Reads to undefined offsets within `0x000`-`0xFFF` return `0x0000_0000` with `OKAY` (`2'b00`); writes return `OKAY` (`2'b00`) with no side effects.

### Standard-Interface Compatibility Statement
- **Bus Protocol:** Compliant with ARM AMBA 4 AXI4-Lite (`VALID`/`READY` handshakes on `AW`, `W`, `B`, `AR`, and `R` channels; `OKAY` response `2'b00`).
- **Register Semantics:** Follows OpenTitan DIF conventions (separate control/status registers, write-one-to-pulse `W1P` triggers, write-one-to-clear `W1C` sticky completion flag, and read-only version ID).

## 3. Initial FIR Engine Microarchitecture Sketch
- **Control FSM:**
  - `IDLE (0)`: Waits for `CTRL.START = 1`. Holds `BUSY = 0`.
  - `RUN (1)`: Asserts `BUSY = 1`, clears `DONE = 0`, increments `CYCLE_COUNT` every clock, feeds `DIN[0..LEN-1]` followed by two flush cycles (`0`) through the 3-stage pipeline, writes `DOUT[0..LEN-1]`, and returns to `IDLE` with `DONE = 1` at `run_cnt == LEN + 1`.
- **Throughput & Latency:** 16 parallel DSP48E1 multipliers achieve **1 output sample per clock cycle** after a **2-cycle pipeline latency** (`N + 2` total PL cycles per block; `258` cycles = `2.58 us` at `100 MHz` for $N = 256$).
- **Estimated ZC702 (`xc7z020clg484-1`) Resources:** `16` DSP48E1 slices (`7.3%` of 220), ~`850` FFs, and ~`1,100` LUTs / distributed RAM cells (`< 3%` of fabric).

```text
               +-----------------------+
               |   AXI4-Lite Slave     |
               |  (32-bit @ 100 MHz)   |
               +---+-------+-------+---+
                   |       |       |
       +-----------+       |       +-----------+
       v                   v                   v
+-------------+     +-------------+     +-------------+
| CTRL / LEN  |     | COEFF[0..15]|     | DIN[0..255] |
| STATUS / ID |     |  (16 x 16b) |     | (256 x 16b) |
+------+------+     +------+------+     +------+------+
       |                   |                   |
       v                   |                   v
+-------------+            |            +-------------+
| Control FSM |---(ctrl)---|----------->| 16-Tap Shift|
| IDLE -> RUN |            |            | Reg x[n-k]  |
+-------------+            |            +------+------+
                           |                   |
                           +---------+---------+
                                     v
                        +-------------------------+
                        | Stage 1: 16x DSP48E1    |
                        | p[k] = h[k] * x[n-k]    |
                        +------------+------------+
                                     | (16 x 32b)
                                     v
                        +-------------------------+
                        | Stage 2: Pipelined Tree |
                        | 4x4 Sums -> 36b Acc     |
                        +------------+------------+
                                     | (36b signed)
                                     v
                        +-------------------------+
                        | Stage 3: Round & Clamp  |
                        | (acc+16384)>>>15 -> Q15 |
                        +------------+------------+
                                     | (16b Q1.15)
                                     v
                        +-------------------------+
                        |  DOUT[0..255] (256x16b) |
                        +------------+------------+
                                     |
                                     v
                           AXI4-Lite Readback
```

## 4. Interface Freeze Sign-Off
Both team members have reviewed and frozen the kernel definition, Q1.15 quantization rules, and AXI4-Lite register map above, confirming exact agreement across documentation, RTL, and the bare-metal C driver.

| Role | Name | Status | Date |
| :--- | :--- | :--- | :--- |
| Member A (Hardware / RTL) | Priyanshu Gonnade | Signed & Frozen | December 2026 |
| Member B (Software / Driver) | Krishna Kukreja | Signed & Frozen | December 2026 |
