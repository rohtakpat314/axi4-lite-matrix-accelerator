// Testbench for mat_accel_slave + systolic_arr
// Drives AXI4-Lite signals directly — no CPU needed
//
// Test: A = 4x4 identity matrix, B = [1..16] row-major
// Expected result: C = B  (because I * B = B)
//
// Sequence:
//   1. Write matrix A (16 words) to 0x000-0x03C
//   2. Write matrix B (16 words) to 0x040-0x07C
//   3. Write START=1            to 0x080
//   4. Poll STATUS              at 0x084 until bit[1] (DONE) = 1
//   5. Read result C (16 words) from 0x088-0x0C4
//   6. Check each word against expected, display PASS or FAIL

`timescale 1ns/1ps

module tb_accel;

// clock and reset
logic clk;
logic rst_n;

// AXI4-Lite write address channel
logic        s_awvalid;
logic        s_awready;
logic [11:0] s_awaddr;

// AXI4-Lite write data channel
logic        s_wvalid;
logic        s_wready;
logic [31:0] s_wdata;
logic [3:0]  s_wstrb;

// AXI4-Lite write response channel
logic        s_bvalid;
logic        s_bready;
logic [1:0]  s_bresp;

// AXI4-Lite read address channel
logic        s_arvalid;
logic        s_arready;
logic [11:0] s_araddr;

// AXI4-Lite read data channel
logic        s_rvalid;
logic        s_rready;
logic [31:0] s_rdata;
logic [1:0]  s_rresp;


// DUT
mat_accel_slave dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .s_awvalid (s_awvalid),
    .s_awready (s_awready),
    .s_awaddr  (s_awaddr),
    .s_wvalid  (s_wvalid),
    .s_wready  (s_wready),
    .s_wdata   (s_wdata),
    .s_wstrb   (s_wstrb),
    .s_bvalid  (s_bvalid),
    .s_bready  (s_bready),
    .s_bresp   (s_bresp),
    .s_arvalid (s_arvalid),
    .s_arready (s_arready),
    .s_araddr  (s_araddr),
    .s_rvalid  (s_rvalid),
    .s_rready  (s_rready),
    .s_rdata   (s_rdata),
    .s_rresp   (s_rresp)
);


// clock: 10ns period (100 MHz)
initial clk = 0;
always #5 clk = ~clk;


// test matrices
logic [31:0] mat_a [0:15];
logic [31:0] mat_b [0:15];
logic [31:0] expected [0:15];
logic [31:0] got;
integer pass_count, fail_count, i;


initial begin
    $dumpfile("tb_accel.vcd");
    $dumpvars(0, tb_accel);

    // ── reset ────────────────────────────────────────────────────────────────
    rst_n     = 0;
    s_awvalid = 0;  s_awaddr = 0;
    s_wvalid  = 0;  s_wdata  = 0;  s_wstrb = 4'hF;
    s_bready  = 1;
    s_arvalid = 0;  s_araddr = 0;
    s_rready  = 1;

    repeat(3) @(posedge clk);
    #1 rst_n = 1;
    @(posedge clk);

    // ── test vectors ─────────────────────────────────────────────────────────
    // A = identity matrix (row-major)
    mat_a[0]=1;  mat_a[1]=0;  mat_a[2]=0;  mat_a[3]=0;
    mat_a[4]=0;  mat_a[5]=1;  mat_a[6]=0;  mat_a[7]=0;
    mat_a[8]=0;  mat_a[9]=0;  mat_a[10]=1; mat_a[11]=0;
    mat_a[12]=0; mat_a[13]=0; mat_a[14]=0; mat_a[15]=1;

    // B = [1..16] row-major
    mat_b[0]=1;  mat_b[1]=2;  mat_b[2]=3;  mat_b[3]=4;
    mat_b[4]=5;  mat_b[5]=6;  mat_b[6]=7;  mat_b[7]=8;
    mat_b[8]=9;  mat_b[9]=10; mat_b[10]=11; mat_b[11]=12;
    mat_b[12]=13; mat_b[13]=14; mat_b[14]=15; mat_b[15]=16;

    // expected C = I * B = B
    for (i = 0; i < 16; i++) expected[i] = mat_b[i];

    // ── write matrix A to 0x000-0x03C ────────────────────────────────────────
    $display("writing matrix A...");
    for (i = 0; i < 16; i++) begin
        s_awvalid = 1;  s_awaddr = 12'h000 + (i * 4);
        s_wvalid  = 1;  s_wdata  = mat_a[i];
        @(posedge clk); #1;
    end
    s_awvalid = 0;  s_wvalid = 0;
    @(posedge clk);

    // ── write matrix B to 0x040-0x07C ────────────────────────────────────────
    $display("writing matrix B...");
    for (i = 0; i < 16; i++) begin
        s_awvalid = 1;  s_awaddr = 12'h040 + (i * 4);
        s_wvalid  = 1;  s_wdata  = mat_b[i];
        @(posedge clk); #1;
    end
    s_awvalid = 0;  s_wvalid = 0;
    @(posedge clk);

    // ── write START = 1 to 0x080 ─────────────────────────────────────────────
    $display("sending START...");
    s_awvalid = 1;  s_awaddr = 12'h080;
    s_wvalid  = 1;  s_wdata  = 32'd1;
    @(posedge clk); #1;
    s_awvalid = 0;  s_wvalid = 0;

    // ── poll STATUS at 0x084 until DONE (bit 1) = 1 ──────────────────────────
    $display("waiting for DONE...");
    s_arvalid = 1;
    s_araddr  = 12'h084;
    while (!s_rdata[1]) @(posedge clk);
    #1;
    s_arvalid = 0;
    $display("DONE asserted after computation");

    // ── read and verify result C from 0x088-0x0C4 ────────────────────────────
    $display("reading result C...");
    pass_count = 0;
    fail_count = 0;

    for (i = 0; i < 16; i++) begin
        s_arvalid = 1;
        s_araddr  = 12'h088 + (i * 4);
        #1;   // let combinational read settle
        got = s_rdata;
        @(posedge clk);
        s_arvalid = 0;

        if (got === expected[i]) begin
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL C[%0d]: got %0d, expected %0d", i, got, expected[i]);
            fail_count = fail_count + 1;
        end
    end

    // ── summary ───────────────────────────────────────────────────────────────
    $display("------------------------------");
    if (fail_count == 0)
        $display("ALL PASS — %0d/16 elements correct", pass_count);
    else
        $display("FAIL — %0d passed, %0d failed", pass_count, fail_count);
    $display("------------------------------");

    $finish;
end

// cycle counter for debug
integer cyc;
initial cyc = 0;
always @(posedge clk) begin
    #1;
    cyc = cyc + 1;
    $display("cyc %0d | status=%08h | rdata=%08h", cyc, dut.accel_done, s_rdata);
end

endmodule
