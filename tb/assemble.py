"""
assemble.py — minimal RV32IM assembler for matmul_sw.s
Outputs program.hex compatible with $readmemh in instruction_mem.sv
"""

def addi(rd, rs1, imm):
    imm = imm & 0xFFF
    return (imm << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x13

def slli(rd, rs1, shamt):
    return (0 << 25) | (shamt << 20) | (rs1 << 15) | (1 << 12) | (rd << 7) | 0x13

def add(rd, rs1, rs2):
    return (0 << 25) | (rs2 << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x33

def mul(rd, rs1, rs2):
    return (1 << 25) | (rs2 << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x33

def lw(rd, rs1, imm):
    imm = imm & 0xFFF
    return (imm << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | 0x03

def sw(rs2, rs1, imm):
    imm = imm & 0xFFF
    imm_11_5 = (imm >> 5) & 0x7F
    imm_4_0  = imm & 0x1F
    return (imm_11_5 << 25) | (rs2 << 20) | (rs1 << 15) | (2 << 12) | (imm_4_0 << 7) | 0x23

def blt(rs1, rs2, offset):
    # offset is signed byte offset from current PC
    o = offset & 0x1FFF
    b12     = (o >> 12) & 1
    b10_5   = (o >>  5) & 0x3F
    b4_1    = (o >>  1) & 0xF
    b11     = (o >> 11) & 1
    return (b12 << 31) | (b10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (4 << 12) | (b4_1 << 8) | (b11 << 7) | 0x63

def beq(rs1, rs2, offset):
    o = offset & 0x1FFF
    b12     = (o >> 12) & 1
    b10_5   = (o >>  5) & 0x3F
    b4_1    = (o >>  1) & 0xF
    b11     = (o >> 11) & 1
    return (b12 << 31) | (b10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (0 << 12) | (b4_1 << 8) | (b11 << 7) | 0x63

# register aliases
x0=0; x1=1; x2=2; x3=3; x4=4; x5=5; x6=6; x7=7
x8=8; x9=9; x10=10; x11=11; x12=12

# ─── program ────────────────────────────────────────────────────────────────
prog = []

# set up base pointers
prog += [addi(x1, x0, 0)]        # base_A = 0x000
prog += [addi(x2, x0, 64)]       # base_B = 0x040
prog += [addi(x3, x0, 128)]      # base_C = 0x080

# store A = identity matrix
prog += [addi(x10, x0, 1)]
prog += [sw(x10, x1,  0)]        # A[0][0] = 1
prog += [sw(x0,  x1,  4)]        # A[0][1] = 0
prog += [sw(x0,  x1,  8)]        # A[0][2] = 0
prog += [sw(x0,  x1, 12)]        # A[0][3] = 0
prog += [sw(x0,  x1, 16)]        # A[1][0] = 0
prog += [sw(x10, x1, 20)]        # A[1][1] = 1
prog += [sw(x0,  x1, 24)]        # A[1][2] = 0
prog += [sw(x0,  x1, 28)]        # A[1][3] = 0
prog += [sw(x0,  x1, 32)]        # A[2][0] = 0
prog += [sw(x0,  x1, 36)]        # A[2][1] = 0
prog += [sw(x10, x1, 40)]        # A[2][2] = 1
prog += [sw(x0,  x1, 44)]        # A[2][3] = 0
prog += [sw(x0,  x1, 48)]        # A[3][0] = 0
prog += [sw(x0,  x1, 52)]        # A[3][1] = 0
prog += [sw(x0,  x1, 56)]        # A[3][2] = 0
prog += [sw(x10, x1, 60)]        # A[3][3] = 1

# store B = [1..16]
for v in range(1, 17):
    prog += [addi(x10, x0, v)]
    prog += [sw(x10, x2, (v-1)*4)]

# ── BEGIN TIMED SECTION (PC = 0x0D0 = instruction 52) ────────────────────────
assert len(prog) == 52, f"expected 52 instr before timed section, got {len(prog)}"

prog += [addi(x4,  x0, 0)]       # i = 0
prog += [addi(x12, x0, 4)]       # constant 4

# labels (byte addresses)
loop_i_pc = len(prog) * 4        # 0x0D8
prog += [addi(x5, x0, 0)]        # j = 0

loop_j_pc = len(prog) * 4        # 0x0DC
prog += [addi(x7, x0, 0)]        # acc = 0
prog += [addi(x6, x0, 0)]        # k = 0

loop_k_pc = len(prog) * 4        # 0x0E4
prog += [slli(x11, x4,  2)]      # i*4
prog += [add( x11, x11, x6)]     # i*4 + k
prog += [slli(x11, x11, 2)]      # byte offset
prog += [add( x11, x1,  x11)]    # &A[i][k]
prog += [lw(  x8,  x11, 0)]      # A[i][k]
prog += [slli(x11, x6,  2)]      # k*4
prog += [add( x11, x11, x5)]     # k*4 + j
prog += [slli(x11, x11, 2)]      # byte offset
prog += [add( x11, x2,  x11)]    # &B[k][j]
prog += [lw(  x9,  x11, 0)]      # B[k][j]
prog += [mul( x10, x8,  x9)]     # product
prog += [add( x7,  x7,  x10)]    # acc += product
prog += [addi(x6,  x6,  1)]      # k++

blt_k_pc = len(prog) * 4
prog += [blt(x6, x12, loop_k_pc - blt_k_pc)]   # k < 4 → loop_k

prog += [slli(x11, x4,  2)]      # i*4
prog += [add( x11, x11, x5)]     # i*4 + j
prog += [slli(x11, x11, 2)]      # byte offset
prog += [add( x11, x3,  x11)]    # &C[i][j]
prog += [sw(  x7,  x11, 0)]      # C[i][j] = acc
prog += [addi(x5,  x5,  1)]      # j++

blt_j_pc = len(prog) * 4
prog += [blt(x5, x12, loop_j_pc - blt_j_pc)]   # j < 4 → loop_j

prog += [addi(x4, x4, 1)]        # i++

blt_i_pc = len(prog) * 4
prog += [blt(x4, x12, loop_i_pc - blt_i_pc)]   # i < 4 → loop_i

# ── END TIMED SECTION ────────────────────────────────────────────────────────

done_pc = len(prog) * 4
prog += [beq(x0, x0, 0)]         # halt (branch to self, offset=0)

# ─── output hex ─────────────────────────────────────────────────────────────
out_path = r"C:\RISCV32\riscvcpu\hdl\program.hex"
with open(out_path, "w") as f:
    for instr in prog:
        f.write(f"{instr:08X}\n")

print(f"wrote {len(prog)} instructions to {out_path}")
print(f"timed section starts at PC = 0x{52*4:03X}")
print(f"loop_i at PC = 0x{loop_i_pc:03X}")
print(f"loop_j at PC = 0x{loop_j_pc:03X}")
print(f"loop_k at PC = 0x{loop_k_pc:03X}")
print(f"done   at PC = 0x{done_pc:03X}")
print(f"C[15] is at data_mem word index 47  (byte addr 0x{128+60:03X})")
