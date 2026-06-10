"""
assemble_accel.py — generates program_accel.hex

This is the ACCELERATOR-DRIVER counterpart to assemble.py (which builds the
pure-software matmul). Here the CPU does NOT compute the matmul itself; it
offloads to the AXI4-Lite matrix accelerator mapped at 0x10000000:

    0x10000000 - 0x1000003C   matrix A   (16 words, write)
    0x10000040 - 0x1000007C   matrix B   (16 words, write)
    0x10000080                START      (write bit0)
    0x10000084                STATUS     (read: bit1=DONE, bit0=BUSY)
    0x10000088 - 0x100000C4   result C   (16 words, read)

Flow:
    1. Write A = identity and B = [1..16] into the accelerator register banks.
    2. Pulse START.
    3. Poll STATUS until DONE.
    4. Read C back and store it into normal data memory at 0x080 (so the same
       self-check used for the software version can verify it).
    5. Halt.

The point is to measure END-TO-END cycles (load + compute + readback) so it can
be compared apples-to-apples against the software matmul's total cycle count.

Output is written next to this script's expected run dir so $readmemh can find it.
"""

# ── instruction encoders (RV32IM subset) ─────────────────────────────────────
def addi(rd, rs1, imm):
    imm &= 0xFFF
    return (imm << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x13

def slli(rd, rs1, shamt):
    return (0 << 25) | (shamt << 20) | (rs1 << 15) | (1 << 12) | (rd << 7) | 0x13

def andi(rd, rs1, imm):
    imm &= 0xFFF
    return (imm << 20) | (rs1 << 15) | (7 << 12) | (rd << 7) | 0x13

def lui(rd, imm20):
    imm20 &= 0xFFFFF
    return (imm20 << 12) | (rd << 7) | 0x37

def lw(rd, rs1, imm):
    imm &= 0xFFF
    return (imm << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | 0x03

def sw(rs2, rs1, imm):
    imm &= 0xFFF
    imm_11_5 = (imm >> 5) & 0x7F
    imm_4_0  = imm & 0x1F
    return (imm_11_5 << 25) | (rs2 << 20) | (rs1 << 15) | (2 << 12) | (imm_4_0 << 7) | 0x23

def beq(rs1, rs2, offset):
    o = offset & 0x1FFF
    b12   = (o >> 12) & 1
    b10_5 = (o >>  5) & 0x3F
    b4_1  = (o >>  1) & 0xF
    b11   = (o >> 11) & 1
    return (b12 << 31) | (b10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (0 << 12) | (b4_1 << 8) | (b11 << 7) | 0x63

# register aliases
x0=0; x3=3; x10=10; x11=11; x20=20

# accelerator register offsets (relative to base in x20 = 0x10000000)
A_OFF     = 0x00
B_OFF     = 0x40
START_OFF = 0x80
STAT_OFF  = 0x84
C_OFF     = 0x88

prog = []

# ── set up base pointers ─────────────────────────────────────────────────────
# Accelerator base 0x10000000 via LUI. (An earlier note here claimed `lui` was
# broken and used addi+slli instead; that was a misdiagnosis of the Icarus
# unpacked-array bug. LUI is verified correct by riscvcpu/hdl/tb_lui.sv.)
prog += [lui(x20, 0x10000)]      # x20 = 0x10000000 (accelerator base)
prog += [addi(x3, x0, 128)]      # x3  = 0x080       (data_mem C destination)

# ── write A = identity into accelerator ──────────────────────────────────────
A = [1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1]
prog += [addi(x10, x0, 1)]       # x10 = 1 (reused for the diagonal ones)
for i, v in enumerate(A):
    src = x10 if v == 1 else x0
    prog += [sw(src, x20, A_OFF + i*4)]

# ── write B = [1..16] into accelerator ───────────────────────────────────────
for i in range(16):
    prog += [addi(x10, x0, i + 1)]
    prog += [sw(x10, x20, B_OFF + i*4)]

# ── BEGIN TIMED OFFLOAD (START -> readback) ──────────────────────────────────
start_idx = len(prog)

# pulse START
prog += [addi(x10, x0, 1)]
prog += [sw(x10, x20, START_OFF)]

# poll STATUS until DONE (bit 1) is set
poll_pc = len(prog) * 4
prog += [lw(x11, x20, STAT_OFF)]     # x11 = status
prog += [andi(x11, x11, 0x2)]        # isolate DONE bit
beq_pc = len(prog) * 4
prog += [beq(x11, x0, poll_pc - beq_pc)]  # if DONE==0 -> keep polling

# read C back and store into data_mem C region (0x080..0x0BC)
for i in range(16):
    prog += [lw(x10, x20, C_OFF + i*4)]
    prog += [sw(x10, x3,  i*4)]

end_idx = len(prog)
# ── END TIMED OFFLOAD ────────────────────────────────────────────────────────

done_pc = len(prog) * 4
prog += [beq(x0, x0, 0)]             # halt (branch to self)

# ─── output hex ──────────────────────────────────────────────────────────────
out_path = "program_accel.hex"       # written to CWD; run vvp from the same dir
with open(out_path, "w") as f:
    for instr in prog:
        f.write(f"{instr:08X}\n")

print(f"wrote {len(prog)} instructions to {out_path}")
print(f"offload (START) begins at instruction {start_idx} (PC=0x{start_idx*4:03X})")
print(f"poll loop at PC = 0x{poll_pc:03X}")
print(f"readback ends   at instruction {end_idx} (PC=0x{end_idx*4:03X})")
print(f"halt at PC = 0x{done_pc:03X}")
print("C is written to data_mem words 32..47 (byte 0x080..0x0BC)")
