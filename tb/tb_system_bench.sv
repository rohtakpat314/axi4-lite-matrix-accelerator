// tb_system_bench.sv — end-to-end cycle benchmark for top_system (CPU + AXI accel)
//
// Runs whichever program instruction_mem loads (+HEX plusarg), counts cycles
// from reset release until the program reaches its halt loop (beq x0,x0,0),
// then self-checks the result matrix C in data memory.
//
// Use it to compare, apples-to-apples:
//   vvp sim_sys.vvp                        -> software matmul (program.hex)
//   vvp sim_sys.vvp +HEX=program_accel.hex -> accelerator offload
//
// Both programs leave C = A*B in data_mem words 32..47. With A = identity and
// B = [1..16], the expected result is C = [1..16].

`timescale 1ns/1ps

module tb_system_bench;

reg clk;
reg rst;
wire [31:0] result;

top_system dut (
    .clk    (clk),
    .rst    (rst),
    .result (result)
);

initial clk = 0;
always #5 clk = ~clk;

localparam [31:0] HALT_INSTR = 32'h00000063; // beq x0, x0, 0

integer cyc;
initial cyc = 0;
always @(posedge clk) begin
    #1;
    cyc = cyc + 1;
end

// expected C for A=identity, B=[1..16]  ->  C = B = [1..16]
integer i, errors;
reg [31:0] got, exp;
reg done;

initial begin
    rst  = 1;
    done = 0;
    repeat (2) @(posedge clk);
    #1 rst = 0;

    fork
        begin : wait_halt
            while (dut.u_cpu.instruction !== HALT_INSTR) @(posedge clk);
            @(posedge clk); #1;          // let the final store settle
            done = 1;
        end
        begin : timeout
            repeat (8000) @(posedge clk);
            if (!done) begin
                $display("");
                $display("[FAIL] TIMEOUT: never reached halt loop in 8000 cycles");
                $display("       last PC=%08h instr=%08h",
                         dut.u_cpu.pc_out, dut.u_cpu.instruction);
                $finish;
            end
        end
    join_any
    disable timeout;

    // ---- DEBUG DUMP: figure out where the offload breaks ----
    $display("");
    $display("--- DEBUG ---");
    $display("x20 (accel base ptr) = %08h", dut.u_cpu.u_regfile.reg_filex[20]);
    $display("x3  (C dest ptr)     = %08h", dut.u_cpu.u_regfile.reg_filex[3]);
    $display("accel_busy=%b accel_done=%b sys_state=%b sys_done=%b",
             dut.u_accel.accel_busy, dut.u_accel.accel_done,
             dut.u_accel.u_sys.state, dut.u_accel.u_sys.done);
    $display("matrix_a[0]=%08h matrix_a[5]=%08h matrix_a[15]=%08h",
             dut.u_accel.matrix_a[0], dut.u_accel.matrix_a[5], dut.u_accel.matrix_a[15]);
    $display("matrix_b[0]=%08h matrix_b[15]=%08h",
             dut.u_accel.matrix_b[0], dut.u_accel.matrix_b[15]);
    $display("result_c[0]=%08h result_c[15]=%08h",
             dut.u_accel.result_c[0], dut.u_accel.result_c[15]);
    $display("-------------");

    errors = 0;
    for (i = 0; i < 16; i = i + 1) begin
        got = dut.u_dmem.memory[32 + i];
        exp = i + 1;                       // [1..16]
        if (got !== exp) begin
            errors = errors + 1;
            $display("  MISMATCH C[%0d]: got %0d, expected %0d", i, got, exp);
        end
    end

    $display("");
    $display("=== TOP_SYSTEM END-TO-END BENCHMARK ===");
    $display("total cycles (reset release -> halt): %0d", cyc);
    if (errors == 0)
        $display("result: PASS  (C = A*B correct, all 16 elements)");
    else
        $display("result: FAIL  (%0d / 16 elements wrong)", errors);
    $display("=======================================");

    $finish;
end

endmodule
