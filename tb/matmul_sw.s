# matmul_sw.s — 4x4 software matrix multiply for RV32IM
#
# Computes C = A * B using a naive triple-nested loop.
# Load this as program.hex into instruction_mem to run on the CPU.
#
# Memory layout (data_mem byte addresses):
#   A : 0x000 - 0x03C  (16 words)
#   B : 0x040 - 0x07C  (16 words)
#   C : 0x080 - 0x0BC  (16 words, written here)
#
# Register map:
#   x1  = base_A  (0x000)
#   x2  = base_B  (0x040 = 64)
#   x3  = base_C  (0x080 = 128)
#   x4  = i
#   x5  = j
#   x6  = k
#   x7  = accumulator for C[i][j]
#   x8  = A[i][k]
#   x9  = B[k][j]
#   x10 = product / scratch
#   x11 = address scratch
#   x12 = constant 4

# ── set up base pointers ─────────────────────────────────────────────────────
    addi x1, x0, 0       # base_A = 0x000
    addi x2, x0, 64      # base_B = 0x040
    addi x3, x0, 128     # base_C = 0x080

# ── store matrix A = identity ────────────────────────────────────────────────
    addi x10, x0, 1

    sw   x10, 0(x1)       # A[0][0] = 1
    sw   x0,  4(x1)       # A[0][1] = 0
    sw   x0,  8(x1)       # A[0][2] = 0
    sw   x0,  12(x1)      # A[0][3] = 0

    sw   x0,  16(x1)      # A[1][0] = 0
    sw   x10, 20(x1)      # A[1][1] = 1
    sw   x0,  24(x1)      # A[1][2] = 0
    sw   x0,  28(x1)      # A[1][3] = 0

    sw   x0,  32(x1)      # A[2][0] = 0
    sw   x0,  36(x1)      # A[2][1] = 0
    sw   x10, 40(x1)      # A[2][2] = 1
    sw   x0,  44(x1)      # A[2][3] = 0

    sw   x0,  48(x1)      # A[3][0] = 0
    sw   x0,  52(x1)      # A[3][1] = 0
    sw   x0,  56(x1)      # A[3][2] = 0
    sw   x10, 60(x1)      # A[3][3] = 1

# ── store matrix B = [1..16] row-major ──────────────────────────────────────
    addi x10, x0, 1;  sw x10,  0(x2)
    addi x10, x0, 2;  sw x10,  4(x2)
    addi x10, x0, 3;  sw x10,  8(x2)
    addi x10, x0, 4;  sw x10, 12(x2)
    addi x10, x0, 5;  sw x10, 16(x2)
    addi x10, x0, 6;  sw x10, 20(x2)
    addi x10, x0, 7;  sw x10, 24(x2)
    addi x10, x0, 8;  sw x10, 28(x2)
    addi x10, x0, 9;  sw x10, 32(x2)
    addi x10, x0, 10; sw x10, 36(x2)
    addi x10, x0, 11; sw x10, 40(x2)
    addi x10, x0, 12; sw x10, 44(x2)
    addi x10, x0, 13; sw x10, 48(x2)
    addi x10, x0, 14; sw x10, 52(x2)
    addi x10, x0, 15; sw x10, 56(x2)
    addi x10, x0, 16; sw x10, 60(x2)

# ════════════════════════════════════════════════════════════════════════════
# BEGIN TIMED SECTION  ← note the cycle count here in simulation
# ════════════════════════════════════════════════════════════════════════════

    addi x4,  x0, 0      # i = 0
    addi x12, x0, 4      # constant 4 (loop bound)

loop_i:
    addi x5, x0, 0       # j = 0

loop_j:
    addi x7, x0, 0       # acc = 0
    addi x6, x0, 0       # k = 0

loop_k:
    # load A[i][k]: byte address = (i*4 + k) * 4
    slli x11, x4, 2      # i*4
    add  x11, x11, x6    # i*4 + k
    slli x11, x11, 2     # byte offset
    add  x11, x1, x11    # &A[i][k]
    lw   x8,  0(x11)     # A[i][k]

    # load B[k][j]: byte address = (k*4 + j) * 4
    slli x11, x6, 2      # k*4
    add  x11, x11, x5    # k*4 + j
    slli x11, x11, 2     # byte offset
    add  x11, x2, x11    # &B[k][j]
    lw   x9,  0(x11)     # B[k][j]

    mul  x10, x8, x9     # product = A[i][k] * B[k][j]
    add  x7,  x7, x10    # acc += product

    addi x6, x6, 1       # k++
    blt  x6, x12, loop_k # k < 4 → repeat

    # store C[i][j] = acc: byte address = (i*4 + j) * 4
    slli x11, x4, 2      # i*4
    add  x11, x11, x5    # i*4 + j
    slli x11, x11, 2     # byte offset
    add  x11, x3, x11    # &C[i][j]
    sw   x7,  0(x11)     # C[i][j] = acc

    addi x5, x5, 1       # j++
    blt  x5, x12, loop_j # j < 4 → repeat

    addi x4, x4, 1       # i++
    blt  x4, x12, loop_i # i < 4 → repeat

# ════════════════════════════════════════════════════════════════════════════
# END TIMED SECTION  ← note the cycle count here in simulation
# ════════════════════════════════════════════════════════════════════════════

done:
    beq x0, x0, done     # halt (infinite loop)
