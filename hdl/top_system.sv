// top_system.sv — full system: RV32IM CPU + data memory + AXI4-Lite matrix accelerator
//
// Address map:
//   0x00000000 - 0x00000FFF   data_mem  (4 KB, existing CPU memory)
//   0x10000000 - 0x100000FF   mat_accel (accelerator register space)
//
// Address decode:
//   accel_sel = dmem_addr[31:8] == 24'h100000
//   When high  → route load/store to mat_accel_slave via AXI4-Lite
//   When low   → route load/store to data_mem as normal
//
// Reset note:
//   CPU uses rst   (active high, synchronous)
//   Accelerator uses rst_n (active low, async) — inverted here

module top_system (clk, rst, result);

input  logic        clk;
input  logic        rst;
output logic [31:0] result;   // alu_result passthrough for debug / LEDs


// ── CPU data memory interface wires ──────────────────────────────────────────

logic [31:0] dmem_addr;
logic [31:0] dmem_wdata;
logic        dmem_wen;
logic        dmem_ren;
logic [2:0]  dmem_funct3;
logic [31:0] dmem_rdata;


// ── Address decode ────────────────────────────────────────────────────────────
// Accelerator lives at 0x10000000..0x100000FF (256 bytes)

logic accel_sel;
assign accel_sel = (dmem_addr[31:8] == 24'h100000);

logic rst_n;
assign rst_n = ~rst;   // invert polarity for accelerator


// ── data_mem wires ────────────────────────────────────────────────────────────

logic [31:0] mem_rdata;


// ── AXI4-Lite wires (CPU → accelerator) ──────────────────────────────────────

logic        awvalid, awready;
logic [11:0] awaddr;
logic        wvalid, wready;
logic [31:0] wdata;
logic [3:0]  wstrb;
logic        bvalid, bready;
logic [1:0]  bresp;
logic        arvalid, arready;
logic [11:0] araddr;
logic        rvalid, rready;
logic [31:0] accel_rdata;
logic [1:0]  rresp;


// ── AXI4-Lite master bridge (CPU signals → AXI channels) ─────────────────────
// CPU write → AXI write address + write data channels (sent simultaneously)
// CPU read  → AXI read address channel; RREADY always 1 (CPU never stalls)
// BREADY always 1 (CPU ignores write response)

assign awvalid = dmem_wen & accel_sel;
assign awaddr  = {4'b0, dmem_addr[7:0]};
assign wvalid  = dmem_wen & accel_sel;
assign wdata   = dmem_wdata;
assign wstrb   = 4'b1111;
assign bready  = 1'b1;

assign arvalid = dmem_ren & accel_sel;
assign araddr  = {4'b0, dmem_addr[7:0]};
assign rready  = 1'b1;


// ── Read data mux ─────────────────────────────────────────────────────────────
// Select accelerator or data_mem based on which address space the CPU is in

assign dmem_rdata = accel_sel ? accel_rdata : mem_rdata;


// ── Module instantiations ─────────────────────────────────────────────────────

cpu_core u_cpu (
    .clk         (clk),
    .rst         (rst),
    .result      (result),
    .dmem_addr   (dmem_addr),
    .dmem_wdata  (dmem_wdata),
    .dmem_wen    (dmem_wen),
    .dmem_ren    (dmem_ren),
    .dmem_funct3 (dmem_funct3),
    .dmem_rdata  (dmem_rdata)
);

data_mem u_dmem (
    .clk        (clk),
    .mem_write  (dmem_wen & ~accel_sel),   // blocked when accelerator is selected
    .mem_read   (dmem_ren & ~accel_sel),
    .addr       (dmem_addr),
    .write_data (dmem_wdata),
    .funct3     (dmem_funct3),
    .read_data  (mem_rdata)
);

mat_accel_slave u_accel (
    .clk       (clk),
    .rst_n     (rst_n),
    // write address
    .s_awvalid (awvalid),
    .s_awready (awready),
    .s_awaddr  (awaddr),
    // write data
    .s_wvalid  (wvalid),
    .s_wready  (wready),
    .s_wdata   (wdata),
    .s_wstrb   (wstrb),
    // write response
    .s_bvalid  (bvalid),
    .s_bready  (bready),
    .s_bresp   (bresp),
    // read address
    .s_arvalid (arvalid),
    .s_arready (arready),
    .s_araddr  (araddr),
    // read data
    .s_rvalid  (rvalid),
    .s_rready  (rready),
    .s_rdata   (accel_rdata),
    .s_rresp   (rresp)
);

endmodule
