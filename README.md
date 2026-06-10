# AXI4-Lite 4×4 Matrix Multiply Accelerator

A hardware matrix-multiply accelerator with an **AXI4-Lite** register interface,
driven by an RV32IM host CPU. Demonstrates the full hardware-acceleration loop:
offload, compute, read back, and **measure** software vs. hardware performance.

---

## Overview

A 4×4 integer matrix multiply (`C = A·B`) is offloaded from the CPU to a
**systolic-array** accelerator over a memory-mapped AXI4-Lite interface. The
project measures both the **raw compute speedup** and the **end-to-end system
speedup**, and surfaces the data-movement bottleneck that separates them.

| | |
|---|---|
| **Interface** | AXI4-Lite slave |
| **Compute engine** | 4×4 systolic array (16 PEs) |
| **Data type** | 32-bit integer |
| **Host** | RV32IM single-cycle CPU |
| **Target** | Intel Cyclone V `5CGXFC7C7F23C8` |

---

## Register map

Base address `0x1000_0000`, 12-bit AXI address space.

| Offset | Name | Access | Description |
|---|---|---|---|
| `0x000–0x03C` | Matrix A | W | 16 × 32-bit words |
| `0x040–0x07C` | Matrix B | W | 16 × 32-bit words |
| `0x080` | Control | R/W | bit0 = START (1-cycle pulse, auto-clears) |
| `0x084` | Status | R | bit1 = DONE (sticky), bit0 = BUSY |
| `0x088–0x0C4` | Result C | R | 16 × 32-bit words |

Write path: `AWREADY = WREADY = 1` (no backpressure). Read path: combinational,
zero-latency, so the single-cycle host gets data in the same cycle.

---

## Performance

| Metric | Value |
|---|---|
| Software matmul (compute) | 1050 cycles |
| Accelerator compute | **6 cycles** |
| Accelerator end-to-end | 102 cycles |
| **Kernel speedup** | **~175×** (1050 → 6) |
| **End-to-end speedup** | **~10.9×** (1110 → 102) |

### Why kernel ≠ end-to-end (the key insight)

The multiply itself is 6 cycles, but moving **48 words** (16 A + 16 B + 16 C)
across **single-beat** AXI4-Lite costs ~94 cycles — one CPU load/store per word:

| Phase | ~cycles |
|---|---|
| Write A (16 words) | 16 |
| Write B (16 words) | 16 |
| START | 1 |
| **Compute** | **6** |
| Poll DONE | few |
| Read C + store to memory | 32 |

This is a textbook **Amdahl's Law** result: a 175× faster kernel yields only
10.9× at the system level because the design is **I/O-bound**. The fix is burst /
DMA data movement (AXI4-full) — see *Future work*.

---

## Synthesis (Quartus Prime, Cyclone V, core-only via virtual pins)

| Metric | Value |
|---|---|
| Fmax (sign-off, slow 0C) | **63.8 MHz** |
| ALMs | 1,411 / 56,480 (2%) |
| Registers | 2,772 |
| DSP blocks | 32 / 156 (21%) |
| Block RAM | 0 |

The 32 DSP blocks correspond to the 16 PEs (each a 32-bit multiply, ~2 DSP
slices on Cyclone V).

### Power (PowerPlay, vectorless — Low confidence)

| Component | Power |
|---|---|
| Core dynamic | 23.0 mW @ 100 MHz |
| Core static (device leakage) | 349.6 mW |
| Total thermal | 377.4 mW |

> Note: total is dominated by leakage of the (large) device — the design uses
> only 2% of the fabric. The meaningful figure is **core dynamic ≈ 23 mW**.

---

## Verification

| Testbench | Scope |
|---|---|
| `tb/tb_accel.sv` | standalone accelerator (AXI transactions → result) |
| `tb/tb_system_bench.sv` | full CPU + accelerator, cycle-counting + self-check |

Both verify all 16 result elements against golden values.

### Build & run

```bash
cd mat-accel

# Generate the accelerator-driver program
python tb/assemble_accel.py        # -> program_accel.hex

# Full-system end-to-end benchmark
iverilog -g2012 -o sim_sys.vvp hdl/top_system.sv hdl/cpu_core.sv \
    hdl/mat_accel_slave.sv hdl/systolic_arr.sv \
    ../riscvcpu/hdl/instruction_mem.sv ../riscvcpu/hdl/data_mem.sv \
    ../riscvcpu/hdl/reg_file.sv ../riscvcpu/hdl/alu.sv ../riscvcpu/hdl/pc.sv \
    ../riscvcpu/hdl/control_unit.sv ../riscvcpu/hdl/imm_gen.sv \
    tb/tb_system_bench.sv
vvp sim_sys.vvp +HEX=program_accel.hex
```

Expected: `result: PASS (C = A*B correct, all 16 elements)`.

---

## Engineering notes & design decisions

- **Systolic array.** Chosen as the canonical spatial dataflow for matmul (same
  family as TPU MXUs); 16 PEs compute the 4×4 product in 6 cycles.

- **AXI4-Lite (not full AXI).** Picked for a clean, standard, register-mapped
  control interface that's simple to verify. Its single-beat nature is exactly
  what makes the system I/O-bound — an intentional, measurable trade-off.

- **Combinational read path.** `RVALID = ARVALID` gives the single-cycle host
  zero-latency reads, avoiding host stalls on result readback.

- **Icarus packed-vector workaround.** The systolic array's matrix ports use
  flat `[511:0]` packed vectors (unpacked internally) because Icarus mishandles
  variable-indexed unpacked array module ports. This was the *actual* root cause
  of an early `result = x` failure (initially misattributed to `lui`).

---

## Future work

- **Burst / DMA data path (AXI4-full).** Move 16 words per transaction instead
  of one — projected to lift end-to-end from 10.9× toward 40–80×. This is the
  highest-impact upgrade and a clean before/after story.
- **Parameterize N** (4×4 → N×N) for scalable matrix sizes.
- **Fixed-point / FP datatypes** beyond 32-bit integer.
- **VCD-driven power** for a High-confidence dynamic-power figure.
