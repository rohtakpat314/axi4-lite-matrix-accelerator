// systolic_arr.sv — 4x4 matrix multiply accumulator
//
// PORT CHANGE: matrices are passed as flat packed vectors [511:0] (16 x 32-bit,
// element n occupies bits [n*32 +: 32]) instead of unpacked array ports.
// Unpacked array ports with variable indexing (a[i*4+k]) are unreliable in
// Icarus Verilog and silently produce x. Packed vectors work in every tool.
// Internally we unpack into local arrays, so the compute logic is unchanged.

module systolic_arr (clk, rst_n, start, a_flat, b_flat, c_flat, done);

input  logic         clk;
input  logic         rst_n;
input  logic         start;
input  logic [511:0] a_flat;   // matrix A, element n at bits [n*32 +: 32]
input  logic [511:0] b_flat;   // matrix B
output logic [511:0] c_flat;   // result C
output logic         done;

// ── unpack flat ports into locally-indexable arrays ──────────────────────────
logic [31:0] a [0:15];
logic [31:0] b [0:15];
logic [31:0] c [0:15];

genvar gi;
generate
    for (gi = 0; gi < 16; gi = gi + 1) begin : unpack
        assign a[gi]                  = a_flat[gi*32 +: 32];
        assign b[gi]                  = b_flat[gi*32 +: 32];
        assign c_flat[gi*32 +: 32]    = c[gi];
    end
endgenerate

logic [1:0]  state;
logic [1:0]  k;
logic [65:0] acc  [0:3][0:3];
logic [63:0] prod [0:3][0:3];

// state encoding
localparam IDLE    = 2'd0;
localparam COMPUTE = 2'd1;
localparam LATCH   = 2'd2;

/*
 * 16 multipliers run combinationally every cycle using current k
 * prod[i][j] = A[i][k] * B[k][j], zero-extended to 64 bits so the
 * full 32x32 product is captured (without zero-extend, result truncates to 32 bits)
 */
always @(*) begin
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 4; j++)
            prod[i][j] = {{32{1'b0}}, a[i*4 + k]} *
                         {{32{1'b0}}, b[k*4 + j]};
end

/*
 * State machine: IDLE waits for start, COMPUTE accumulates 4 MAC steps (k=0..3),
 * LATCH writes accumulators to output and pulses done
 */
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
        k     <= 2'b0;
        done  <= 1'b0;
        for (int i = 0; i < 4; i++)
            for (int j = 0; j < 4; j++) begin
                acc[i][j]  <= 66'b0;
                c[i*4 + j] <= 32'b0;
            end
    end else begin
        done <= 1'b0;

        case (state)

            IDLE: begin
                if (start) begin
                    k     <= 2'b0;
                    state <= COMPUTE;
                    for (int i = 0; i < 4; i++)
                        for (int j = 0; j < 4; j++)
                            acc[i][j] <= 66'b0;
                end
            end

            // each cycle: accumulate the k-th partial products into acc
            // then advance k, or move to LATCH when k reaches 3
            COMPUTE: begin
                for (int i = 0; i < 4; i++)
                    for (int j = 0; j < 4; j++)
                        acc[i][j] <= acc[i][j] + {2'b0, prod[i][j]};
                if (k == 2'b11)
                    state <= LATCH;
                else
                    k <= k + 1'b1;
            end

            // acc holds all 4 partial sums — copy lower 32 bits to output
            LATCH: begin
                for (int i = 0; i < 4; i++)
                    for (int j = 0; j < 4; j++)
                        c[i*4 + j] <= acc[i][j][31:0];
                done  <= 1'b1;
                state <= IDLE;
            end

            default: state <= IDLE;

        endcase
    end
end

endmodule
