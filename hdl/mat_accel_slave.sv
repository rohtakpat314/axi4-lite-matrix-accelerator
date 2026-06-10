// AXI4-Lite slave wrapper for the systolic array matrix multiplier
//
// Register Map (byte addresses, 12-bit AXI address space):
//   0x000 - 0x03C   Matrix A input  (16 x 32-bit words, write only)
//   0x040 - 0x07C   Matrix B input  (16 x 32-bit words, write only)
//   0x080           Control         (bit 0 = START, auto-clears next cycle)
//   0x084           Status          (bit 1 = DONE sticky, bit 0 = BUSY)
//   0x088 - 0x0C4   Result C output (16 x 32-bit words, read only)
//
// Write path: AWREADY = WREADY = 1 always (no backpressure)
// Read path:  combinational (zero-latency) so the single-cycle CPU gets
//             data in the same cycle it asserts ARVALID

module mat_accel_slave (
    clk, rst_n,
    s_awvalid, s_awready, s_awaddr,
    s_wvalid,  s_wready,  s_wdata, s_wstrb,
    s_bvalid,  s_bready,  s_bresp,
    s_arvalid, s_arready, s_araddr,
    s_rvalid,  s_rready,  s_rdata, s_rresp
);

input  logic        clk;
input  logic        rst_n;

// Write Address Channel
input  logic        s_awvalid;
output logic        s_awready;
input  logic [11:0] s_awaddr;

// Write Data Channel
input  logic        s_wvalid;
output logic        s_wready;
input  logic [31:0] s_wdata;
input  logic [3:0]  s_wstrb;

// Write Response Channel
output logic        s_bvalid;
input  logic        s_bready;
output logic [1:0]  s_bresp;

// Read Address Channel
input  logic        s_arvalid;
output logic        s_arready;
input  logic [11:0] s_araddr;

// Read Data Channel
output logic        s_rvalid;
input  logic        s_rready;
output logic [31:0] s_rdata;
output logic [1:0]  s_rresp;


// internal register banks
logic [31:0] matrix_a [0:15];
logic [31:0] matrix_b [0:15];
logic [31:0] result_c [0:15];

// control / status
logic accel_start;   // 1-cycle pulse sent to systolic array
logic accel_busy;    // high while array is computing
logic accel_done;    // sticky flag: high after compute, cleared on next start

// systolic array wires
logic [31:0]  sa_c   [0:15];
logic         sa_done;

// flat packed vectors for the systolic array ports (Icarus-safe; see systolic_arr.sv)
logic [511:0] a_flat;
logic [511:0] b_flat;
logic [511:0] c_flat;

genvar gi;
generate
    for (gi = 0; gi < 16; gi = gi + 1) begin : pack
        assign a_flat[gi*32 +: 32] = matrix_a[gi];
        assign b_flat[gi*32 +: 32] = matrix_b[gi];
        assign sa_c[gi]            = c_flat[gi*32 +: 32];
    end
endgenerate

// systolic array instance
systolic_arr u_sys (
    .clk    (clk),
    .rst_n  (rst_n),
    .start  (accel_start),
    .a_flat (a_flat),
    .b_flat (b_flat),
    .c_flat (c_flat),
    .done   (sa_done)
);


/*
 * Write path
 * Slave is always ready — no stalling the CPU on writes
 * awaddr[7:6] = 00 → matrix A word
 * awaddr[7:6] = 01 → matrix B word
 * awaddr[7:0] = 0x80 → START bit (auto-clears next cycle)
 */

assign s_awready = 1'b1;
assign s_wready  = 1'b1;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        accel_start <= 1'b0;
        for (int i = 0; i < 16; i++) begin
            matrix_a[i] <= 32'b0;
            matrix_b[i] <= 32'b0;
        end
    end else begin
        accel_start <= 1'b0;  // pulse only — cleared every cycle unless written

        if (s_awvalid && s_wvalid) begin
            if      (s_awaddr[7:6] == 2'b00)       matrix_a[s_awaddr[5:2]] <= s_wdata;
            else if (s_awaddr[7:6] == 2'b01)       matrix_b[s_awaddr[5:2]] <= s_wdata;
            else if (s_awaddr[7:0] == 8'h80)       accel_start             <= s_wdata[0];
        end
    end
end


/*
 * Write response
 * BVALID pulsed one cycle after a write is accepted
 * Single-cycle CPU never stalls waiting for BRESP, but AXI4-Lite requires
 * the handshake to be completed
 */

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        s_bvalid <= 1'b0;
        s_bresp  <= 2'b00;
    end else if (s_awvalid && s_wvalid && !s_bvalid) begin
        s_bvalid <= 1'b1;
        s_bresp  <= 2'b00;   // OKAY
    end else if (s_bvalid && s_bready) begin
        s_bvalid <= 1'b0;
    end
end


/*
 * Busy / done tracking and result capture
 * accel_busy: set on start, cleared when sa_done pulses
 * accel_done: sticky — set when sa_done pulses, cleared on next start
 * result_c:   snapshot of sa_c captured the cycle sa_done is high
 */

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        accel_busy <= 1'b0;
        accel_done <= 1'b0;
        for (int i = 0; i < 16; i++)
            result_c[i] <= 32'b0;
    end else begin
        if (accel_start) begin
            accel_busy <= 1'b1;
            accel_done <= 1'b0;
        end
        if (sa_done) begin
            accel_busy <= 1'b0;
            accel_done <= 1'b1;
            for (int i = 0; i < 16; i++)
                result_c[i] <= sa_c[i];
        end
    end
end


/*
 * Read path — combinational so single-cycle CPU sees data immediately
 * ARREADY = 1, RVALID = ARVALID (zero-latency handshake)
 *
 * araddr[7:6] == 00           → matrix_a[araddr[5:2]]       (0x000-0x03C)
 * araddr[7:6] == 01           → matrix_b[araddr[5:2]]       (0x040-0x07C)
 * araddr[7:0] == 0x80         → control (START bit)
 * araddr[7:0] == 0x84         → status  {DONE, BUSY}
 * araddr[7:2] in 0x22..0x31   → result_c[araddr[7:2]-0x22]  (0x088-0x0C4)
 */

always @(*) begin
    s_rdata = 32'b0;
    if      (s_araddr[7:6] == 2'b00)
        s_rdata = matrix_a[s_araddr[5:2]];
    else if (s_araddr[7:6] == 2'b01)
        s_rdata = matrix_b[s_araddr[5:2]];
    else if (s_araddr[7:0] == 8'h80)
        s_rdata = {31'b0, accel_start};
    else if (s_araddr[7:0] == 8'h84)
        s_rdata = {30'b0, accel_done, accel_busy};
    else if (s_araddr[7:2] >= 6'h22 && s_araddr[7:2] <= 6'h31)
        s_rdata = result_c[s_araddr[7:2] - 6'h22];
end

assign s_arready = 1'b1;
assign s_rvalid  = s_arvalid;
assign s_rresp   = 2'b00;   // always OKAY

endmodule
